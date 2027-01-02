package service

import (
	"context"
	"os"
	"path/filepath"
	"sync"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/library"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func newLibraryTestAPI(t *testing.T) *AppAPI {
	t.Helper()
	dir := t.TempDir()
	st := store.NewManagerAt(dir, dir)
	gw, err := vfs.StartGateway(st)
	if err != nil {
		t.Fatal(err)
	}
	pcMu.Lock()
	oldMetaSvc := metaSvc
	metaOnce = sync.Once{}
	metaSvc = nil
	api := &AppAPI{store: st, gateway: gw, mpv: mpv.NewController(dir, st, nil)}
	t.Cleanup(func() {
		api.StopLocalLibraries()
		if metaSvc != nil && metaSvc.sc != nil {
			metaSvc.sc.Stop()
		}
		gw.Close()
		metaOnce = sync.Once{}
		metaSvc = oldMetaSvc
		if oldMetaSvc != nil {
			metaOnce.Do(func() {})
		}
		pcMu.Unlock()
	})
	return api
}

func TestLocalLibraryCRUDScanQueryAndPolicy(t *testing.T) {
	a := newLibraryTestAPI(t)
	rootA := t.TempDir()
	rootB := t.TempDir()

	// Movie A with local NFO + poster (STRM workflow).
	strmA := filepath.Join(rootA, "Dune.2021.strm")
	if err := os.WriteFile(strmA, []byte("https://example.com/dune.mkv"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(rootA, "Dune.2021.nfo"), []byte(`<movie><title>沙丘</title><year>2021</year><rating>8.3</rating><genre>科幻</genre></movie>`), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(rootA, "Dune.2021-poster.jpg"), []byte("img-a"), 0o644); err != nil {
		t.Fatal(err)
	}

	// Movie B in second root directory.
	mkvB := filepath.Join(rootB, "Interstellar.2014.mkv")
	if err := os.WriteFile(mkvB, []byte("video"), 0o644); err != nil {
		t.Fatal(err)
	}

	saved, err := a.LocalLibrarySave(store.LocalLibrary{
		Name:       "电影",
		Type:       store.LibraryTypeMovie,
		Folders:    []string{rootA, rootB},
		Pinned:     true,
		ShowOnHome: true,
		Scrape: store.LibraryScrapePolicy{
			Mode:    store.ScrapeModeLocalOnly,
			SaveNfo: store.SaveNfoOff,
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if saved.ID == "" {
		t.Fatalf("expected generated library ID")
	}

	// Verify per-library scrape & SaveNfo policy resolution.
	pol := a.scrapePolicyForKey("local|" + strmA)
	if pol.Mode != store.ScrapeModeLocalOnly || pol.ForceKind != "movie" {
		t.Fatalf("unexpected scrape policy: %+v", pol)
	}
	if got := a.librarySaveNfo(strmA); got != store.SaveNfoOff {
		t.Fatalf("librarySaveNfo = %q, want off", got)
	}

	// Synchronous scan + local NFO ingest (runs inside ScanSync via onDone).
	res, err := a.libraries().ScanSync(context.Background(), saved, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.All) != 2 {
		t.Fatalf("scanned %d items, want 2", len(res.All))
	}

	page, err := a.LocalLibraryQuery(saved.ID, library.Query{SortBy: "year", SortOrder: "desc"})
	if err != nil {
		t.Fatal(err)
	}
	if page.Total != 2 || len(page.Items) != 2 {
		t.Fatalf("page total=%d items=%d", page.Total, len(page.Items))
	}
	if page.Items[0].Title != "沙丘" || page.Items[0].PosterURL == "" || !page.Items[0].Matched {
		t.Fatalf("expected scraped NFO movie first: %+v", page.Items[0])
	}

	// Filter by unmatched should return only Interstellar.
	unmatched, err := a.LocalLibraryQuery(saved.ID, library.Query{Filter: "unmatched"})
	if err != nil {
		t.Fatal(err)
	}
	if unmatched.Total != 1 || unmatched.Items[0].Item == nil || unmatched.Items[0].Item.Path != mkvB {
		t.Fatalf("unexpected unmatched result: %+v", unmatched.Items)
	}

	// Browse directory view under rootA.
	listing, err := a.LocalLibraryBrowseDir(saved.ID, 0, "/")
	if err != nil {
		t.Fatal(err)
	}
	if len(listing.Entries) != 1 || listing.Entries[0].Name != "Dune.2021.strm" {
		t.Fatalf("unexpected root listing: %+v", listing.Entries)
	}

	// Delete library cleans state and index.
	if err := a.LocalLibraryDelete(saved.ID); err != nil {
		t.Fatal(err)
	}
	if len(a.GetState().Libraries) != 0 {
		t.Fatalf("expected libraries empty after delete")
	}
}

func TestShortcutToLibrary(t *testing.T) {
	a := newLibraryTestAPI(t)
	dir := t.TempDir()
	_ = a.store.Update(func(st *store.State) {
		st.Shortcuts = []store.FolderShortcut{{ID: "sc-vr", Name: "VR", SourceLabel: "本地", Path: dir}}
	})
	lib, err := a.ShortcutToLibrary("sc-vr", store.LibraryTypeVR, store.ScrapeModeLocalOnly)
	if err != nil {
		t.Fatal(err)
	}
	if lib.Name != "VR" || lib.Type != store.LibraryTypeVR || len(lib.Folders) != 1 || lib.Folders[0] != dir || lib.Scrape.SaveNfo != store.SaveNfoOff {
		t.Fatalf("unexpected converted library: %+v", lib)
	}
	// Ensure background scan completes cleanly before TempDir cleanup on Windows.
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}
}

func TestLocalLibraryNfoWritePolicy(t *testing.T) {
	a := newLibraryTestAPI(t)
	dirOff := t.TempDir()
	dirOn := t.TempDir()
	_ = a.store.Update(func(st *store.State) {
		st.Libraries = []store.LocalLibrary{
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID:      "lib-strm",
				Name:    "STRM",
				Type:    store.LibraryTypeMovie,
				Folders: []string{dirOff},
				Scrape:  store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
			}),
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID:      "lib-nas",
				Name:    "NAS",
				Type:    store.LibraryTypeMovie,
				Folders: []string{dirOn},
				Scrape:  store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalFirst, SaveNfo: store.SaveNfoOn},
			}),
		}
	})
	q := a.meta().nfo
	keyOff := "local|" + filepath.Join(dirOff, "A.strm")
	keyOn := "local|" + filepath.Join(dirOn, "B.mkv")
	if q.takes(keyOff) {
		t.Fatalf("expected saveNfo=off library to block NFO write-back")
	}
	if !q.takes(keyOn) || !q.forceOnForKey(keyOn) {
		t.Fatalf("expected saveNfo=on library to allow forced NFO write-back")
	}
}

func TestLocalLibraryHomeSearchAndSync(t *testing.T) {
	a := newLibraryTestAPI(t)
	dir := t.TempDir()
	strm := filepath.Join(dir, "Blade.Runner.2049.strm")
	if err := os.WriteFile(strm, []byte("https://example.com/br2049.mkv"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "Blade.Runner.2049.nfo"), []byte(`<movie><title>银翼杀手2049</title><year>2017</year></movie>`), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "Blade.Runner.2049-fanart.jpg"), []byte("bg"), 0o644); err != nil {
		t.Fatal(err)
	}

	lib, err := a.LocalLibrarySave(store.LocalLibrary{
		Name:       "科幻电影",
		Type:       store.LibraryTypeMovie,
		Folders:    []string{dir},
		Pinned:     true,
		ShowOnHome: true,
		Scrape:     store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}

	home := a.LocalLibraryHome(12)
	if len(home.Libraries) != 1 || home.Libraries[0].Total != 1 || home.Libraries[0].CoverURL == "" {
		t.Fatalf("unexpected LocalLibraryHome: %+v", home)
	}
	if len(home.Hero) != 1 || home.Hero[0].Title != "银翼杀手2049" {
		t.Fatalf("unexpected LocalLibraryHome hero: %+v", home.Hero)
	}

	resolved, err := a.SearchResolveFile("lib:"+lib.ID+":0", "/Blade.Runner.2049.strm")
	if err != nil || resolved.Library != "科幻电影" || resolved.Path != strm {
		t.Fatalf("SearchResolveFile failed: item=%+v err=%v", resolved, err)
	}

	// Verify account sync collect/apply and iOS device isolation.
	sc := newSyncCtx(a)
	items, ok := collectLibraries(sc)
	k := librarySyncKey(lib.ID)
	if !ok || len(items) != 1 || len(items[k].V) == 0 {
		t.Fatalf("collectLibraries: ok=%v items=%+v", ok, items)
	}
	if sk := sc.sidebarSyncKey(a.store.Snapshot(), "library:"+lib.ID); sk != "lib|"+k {
		t.Fatalf("sidebarSyncKey = %q", sk)
	}
	oldSyncDevice := SyncDeviceFiles
	SyncDeviceFiles = false
	defer func() { SyncDeviceFiles = oldSyncDevice }()
	if !sc.staysHere("libraries", k) {
		t.Fatalf("expected libraries section to stay local when SyncDeviceFiles is false")
	}
}

func TestProbeMediaFastReadsEmbySidecarJSON(t *testing.T) {
	a := newLibraryTestAPI(t)
	dir := filepath.Join(t.TempDir(), "SAMPLEFILM-900")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	strm1 := filepath.Join(dir, "SAMPLEFILM-900-CD1.strm")
	strm2 := filepath.Join(dir, "SAMPLEFILM-900-CD2.strm")
	strmNone := filepath.Join(dir, "NoSidecar.strm")
	for _, p := range []string{strm1, strm2, strmNone} {
		// Unreachable URL to prove ProbeMediaFast never hits network.
		if err := os.WriteFile(p, []byte("http://127.0.0.1:1/never-called.mp4"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	sidecar := `[{
		"MediaSourceInfo": {
			"Container": "mp4",
			"Size": 5368709120,
			"RunTimeTicks": 72000000000,
			"Bitrate": 6000000,
			"MediaStreams": [
				{
					"Type": "Video",
					"Index": 0,
					"Codec": "hevc",
					"Profile": "Main 10",
					"Width": 3840,
					"Height": 2160,
					"RealFrameRate": 29.97,
					"PixelFormat": "yuv420p10le",
					"ColorPrimaries": "bt2020",
					"ColorTransfer": "smpte2084",
					"ColorSpace": "bt2020nc",
					"VideoRange": "HDR10",
					"IsDefault": true
				},
				{
					"Type": "Audio",
					"Index": 1,
					"Codec": "aac",
					"Language": "jpn",
					"Channels": 2,
					"ChannelLayout": "stereo",
					"SampleRate": 48000,
					"IsDefault": true
				},
				{
					"Type": "Subtitle",
					"Index": 2,
					"Codec": "subrip",
					"Language": "chi",
					"Title": "简体中文"
				}
			]
		},
		"Chapters": [
			{"StartPositionTicks": 0, "Name": "Intro"},
			{"StartPositionTicks": 6000000000, "Name": "Chapter 2"}
		]
	}]`
	if err := os.WriteFile(filepath.Join(dir, "SAMPLEFILM-900-CD1-mediainfo.json"), []byte(sidecar), 0o644); err != nil {
		t.Fatal(err)
	}

	for _, p := range []string{strm1, strm2} {
		res, err := a.ProbeMediaFast("local", p)
		if err != nil {
			t.Fatalf("ProbeMediaFast(%s) error: %v", filepath.Base(p), err)
		}
		if res.DurationSec != 7200 || res.SizeBytes != 5368709120 || res.Chapters != 2 {
			t.Fatalf("unexpected sidecar probe for %s: %+v", filepath.Base(p), res)
		}
		if res.Video == nil || res.Video.Width != 3840 || res.Video.Height != 2160 || res.Video.HdrFormat != "HDR10" {
			t.Fatalf("unexpected video info for %s: %+v", filepath.Base(p), res.Video)
		}
		if len(res.Tracks) != 3 || res.Report == nil || len(res.Report.Chips) == 0 {
			t.Fatalf("expected 3 tracks and MediaInfo report for %s: tracks=%d report=%+v", filepath.Base(p), len(res.Tracks), res.Report)
		}
	}

	// STRM without sidecar returns empty ProbeResult immediately without touching network.
	empty, err := a.ProbeMediaFast("local", strmNone)
	if err != nil {
		t.Fatalf("ProbeMediaFast without sidecar should not error, got: %v", err)
	}
	if empty.DurationSec != 0 || len(empty.Tracks) != 0 {
		t.Fatalf("expected empty probe for strm without sidecar, got: %+v", empty)
	}
}

func TestMediaInfoPlaybackPersistenceAndCustomJSONRoot(t *testing.T) {
	a := newLibraryTestAPI(t)
	libRoot := t.TempDir()
	jsonRoot := t.TempDir()

	filmPath := filepath.Join(libRoot, "JAV", "MOVIE-971", "MOVIE-971.strm")
	if err := os.MkdirAll(filepath.Dir(filmPath), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filmPath, []byte("http://127.0.0.1:1/never-called.mp4"), 0o644); err != nil {
		t.Fatal(err)
	}

	_, err := a.LocalLibrarySave(store.LocalLibrary{
		Name:    "STRM Persist",
		Type:    store.LibraryTypeMovie,
		Folders: []string{libRoot},
		Scan: store.LibraryScanPolicy{
			MediaInfoMode: store.MediaInfoModePersist,
			MediaInfoDir:  jsonRoot,
		},
		Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}

	// Simulate normal mpv playback reporting streams & chapters (zero extra network probes).
	req := mpv.PlayRequest{
		Path:        "http://127.0.0.1:1/resolved-115-url.mp4",
		DisplayPath: filmPath,
		ServerID:    "local",
	}
	snap := mpv.LiveSnapshot{
		Running:     true,
		Playing:     true,
		Path:        req.Path,
		Duration:    5400,
		VideoWidth:  3840,
		VideoHeight: 2160,
		VideoCodec:  "hevc",
		FPS:         29.97,
		BitrateMbps: 12.5,
		HdrFormat:   "HDR10",
		Primaries:   "bt2020",
		Transfer:    "PQ",
		Tracks: []mpv.TrackInfo{
			{ID: 1, Type: "video", Codec: "hevc", Width: 3840, Height: 2160, FPS: 29.97, Default: true},
			{ID: 2, Type: "audio", Codec: "aac", Lang: "jpn", Channels: "stereo", ChannelCount: 2, SampleRate: 48000, Default: true},
			{ID: 3, Type: "sub", Codec: "subrip", Lang: "chi", External: true}, // external sub must not be persisted
		},
		Chapters: []mpv.ChapterItem{
			{Title: "Opening", Time: 0},
			{Title: "Part 2", Time: 1800},
		},
	}
	a.rememberPlaybackMediaInfo(req, snap)

	// Verify Emby/StrmAssistant-compatible JSON was written into mirrored jsonRoot (not libRoot).
	expectedSidecar := filepath.Join(jsonRoot, "JAV", "MOVIE-971", "MOVIE-971-mediainfo.json")
	if _, err := os.Stat(expectedSidecar); err != nil {
		t.Fatalf("expected mirrored sidecar JSON at %s: %v", expectedSidecar, err)
	}
	if _, err := os.Stat(filepath.Join(filepath.Dir(filmPath), "MOVIE-971-mediainfo.json")); err == nil {
		t.Fatalf("should not write beside video when MediaInfoDir is configured")
	}

	// Remove internal cache to verify restoring directly from the written Emby JSON sidecar works end-to-end.
	_ = os.RemoveAll(filepath.Join(a.store.DataDir, "mediainfo"))
	restored, err := a.ProbeMediaFast("local", filmPath)
	if err != nil {
		t.Fatalf("ProbeMediaFast restore error: %v", err)
	}
	if restored.DurationSec != 5400 || restored.Video == nil || restored.Video.Width != 3840 || restored.Video.HdrFormat != "HDR10" {
		t.Fatalf("unexpected restored probe: %+v", restored)
	}
	if len(restored.Tracks) != 2 || restored.Chapters != 2 {
		t.Fatalf("expected 2 internal tracks (external filtered) and 2 chapters, got tracks=%d chapters=%d", len(restored.Tracks), restored.Chapters)
	}

	// Verify mode=off ignores sidecar and cache.
	libs := a.store.Snapshot().Libraries
	libs[0].Scan.MediaInfoMode = store.MediaInfoModeOff
	if _, err := a.LocalLibrarySave(libs[0]); err != nil {
		t.Fatal(err)
	}
	offRes, err := a.ProbeMediaFast("local", filmPath)
	if err != nil {
		t.Fatalf("ProbeMediaFast off error: %v", err)
	}
	if offRes.DurationSec != 0 || len(offRes.Tracks) != 0 {
		t.Fatalf("expected mode=off to skip sidecar & cache, got: %+v", offRes)
	}
}

func TestIncrementalRescanSharedNFOEditRemovalAndCustomPreservation(t *testing.T) {
	a := newLibraryTestAPI(t)
	root := t.TempDir()
	filmDir := filepath.Join(root, "SAMPLEFILM-900")
	if err := os.MkdirAll(filmDir, 0o755); err != nil {
		t.Fatal(err)
	}
	cd1 := filepath.Join(filmDir, "SAMPLEFILM-900-CD1.strm")
	cd2 := filepath.Join(filmDir, "SAMPLEFILM-900-CD2.strm")
	nfo := filepath.Join(filmDir, "SAMPLEFILM-900-CD1.nfo")
	_ = os.WriteFile(cd1, []byte("https://example.invalid/1"), 0o644)
	_ = os.WriteFile(cd2, []byte("https://example.invalid/2"), 0o644)
	_ = os.WriteFile(nfo, []byte(`<movie><title>Old Title</title><year>2025</year><premiered>2025-01-01</premiered></movie>`), 0o644)

	lib, err := a.LocalLibrarySave(store.LocalLibrary{
		Name:    "MultiCD",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
		Scrape:  store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}

	// Mark CD2 with a manual custom edit — must survive NFO edit incremental rescan.
	if _, err := a.MetaSaveCustom("local|"+cd2, scrape.Custom{Title: "My Custom CD2", Year: 2025, Kind: "movie"}); err != nil {
		t.Fatal(err)
	}

	// Edit shared CD1.nfo in place and run an incremental scan (full=false).
	_ = os.WriteFile(nfo, []byte(`<movie><title>Updated Shared Title</title><year>2025</year><premiered>2025-02-02</premiered></movie>`), 0o644)
	res, err := a.libraries().ScanSync(context.Background(), lib, false)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.Changed) != 2 {
		t.Fatalf("expected both CD1 & CD2 marked changed on shared NFO edit, got %d", len(res.Changed))
	}
	m1, ok1 := a.meta().store.Get("local|" + cd1)
	m2, ok2 := a.meta().store.Get("local|" + cd2)
	if !ok1 || m1.Title != "Updated Shared Title" {
		t.Fatalf("CD1 should refresh to Updated Shared Title, got ok=%v meta=%+v", ok1, m1)
	}
	if !ok2 || !m2.Custom || m2.Title != "My Custom CD2" {
		t.Fatalf("CD2 custom edit should be preserved, got ok=%v meta=%+v", ok2, m2)
	}

	// Removing NFO should clear non-custom NFO cache on incremental scan while keeping custom CD2.
	if err := os.Remove(nfo); err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}
	if _, stillCached := a.meta().store.Get("local|" + cd1); stillCached {
		t.Fatalf("expected CD1 stale NFO cache dropped after NFO removal")
	}
	if m2After, ok := a.meta().store.Get("local|" + cd2); !ok || m2After.Title != "My Custom CD2" {
		t.Fatalf("expected CD2 custom edit preserved after NFO removal")
	}
}

func TestSameMultiDiscNextContinuousPlayback(t *testing.T) {
	if !sameMultiDiscNext(`D:\Movies\Epic\Epic-CD1.strm`, `D:\Movies\Epic\Epic-CD2.strm`) {
		t.Fatalf("expected CD1 -> CD2 to auto-continue")
	}
	if !sameMultiDiscNext(`D:\Movies\Epic\Epic-CD9.strm`, `D:\Movies\Epic\Epic-CD10.strm`) {
		t.Fatalf("expected CD9 -> CD10 to auto-continue")
	}
	if sameMultiDiscNext(`D:\Movies\Ver\Film - 4K.strm`, `D:\Movies\Ver\Film - 1080p.strm`) {
		t.Fatalf("different resolutions must NOT auto-continue as multi-disc")
	}
	if sameMultiDiscNext(`D:\Movies\Seq\Dune 1.mkv`, `D:\Movies\Seq\Dune 2.mkv`) {
		t.Fatalf("numbered sequel titles must NOT auto-continue as multi-disc")
	}
	if sameMultiDiscNext(`D:\Movies\A\Film-CD1.strm`, `D:\Movies\B\Film-CD2.strm`) {
		t.Fatalf("different directories must NOT auto-continue as multi-disc")
	}
}

func TestVRUnmatchedMultiCDTitleNoFakeYearAndColdStartArtWarm(t *testing.T) {
	a := newLibraryTestAPI(t)
	root := t.TempDir()

	// VR folder with poster.jpg + landscape.jpg and NO .nfo (catalog code 2009 must NOT become Year=2009).
	d2009 := filepath.Join(root, "VR", "DEMO-2009")
	_ = os.MkdirAll(d2009, 0o755)
	_ = os.WriteFile(filepath.Join(d2009, "DEMO-2009-CD1.strm"), []byte("https://example.invalid/2009-1.mp4"), 0o644)
	_ = os.WriteFile(filepath.Join(d2009, "DEMO-2009-CD2.strm"), []byte("https://example.invalid/2009-2.mp4"), 0o644)
	_ = os.WriteFile(filepath.Join(d2009, "poster.jpg"), []byte("\xff\xd8\xff\xe0poster"), 0o644)
	_ = os.WriteFile(filepath.Join(d2009, "landscape.jpg"), []byte("\xff\xd8\xff\xe0land"), 0o644)

	// VR folder with landscape.jpg ONLY and NO poster.jpg / NO .nfo (catalog code 1944 must NOT become Year=1944).
	d1944 := filepath.Join(root, "VR", "DEMO-1944")
	_ = os.MkdirAll(d1944, 0o755)
	_ = os.WriteFile(filepath.Join(d1944, "DEMO-1944-CD1.strm"), []byte("https://example.invalid/1944-1.mp4"), 0o644)
	_ = os.WriteFile(filepath.Join(d1944, "DEMO-1944-CD2.strm"), []byte("https://example.invalid/1944-2.mp4"), 0o644)
	_ = os.WriteFile(filepath.Join(d1944, "DEMO-1944-CD3.strm"), []byte("https://example.invalid/1944-3.mp4"), 0o644)
	_ = os.WriteFile(filepath.Join(d1944, "landscape.jpg"), []byte("\xff\xd8\xff\xe0land1944"), 0o644)

	lib, err := a.LocalLibrarySave(store.LocalLibrary{
		Name:    "Movies",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
		Scrape:  store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}

	checkCards := func(stage string) {
		t.Helper()
		page, err := a.LocalLibraryQuery(lib.ID, library.Query{Filter: "unmatched", SortBy: "title", SortOrder: "asc"})
		if err != nil {
			t.Fatal(err)
		}
		if page.Total != 2 || len(page.Items) != 2 {
			t.Fatalf("%s: expected 2 aggregated VR cards (5 files), got total=%d items=%d", stage, page.Total, len(page.Items))
		}
		byTitle := map[string]library.Card{}
		for _, c := range page.Items {
			byTitle[c.Title] = c
		}
		c2009, ok := byTitle["DEMO-2009"]
		if !ok {
			t.Fatalf("%s: expected clean title DEMO-2009 (not DEMO-2009-CD1), got keys=%v", stage, page.Items)
		}
		if c2009.PartCount != 2 || c2009.Year != 0 || c2009.PosterURL == "" || c2009.BackdropURL == "" {
			t.Fatalf("%s: unexpected DEMO-2009 card: parts=%d year=%d poster=%q backdrop=%q", stage, c2009.PartCount, c2009.Year, c2009.PosterURL, c2009.BackdropURL)
		}
		c1944, ok := byTitle["DEMO-1944"]
		if !ok {
			t.Fatalf("%s: expected clean title DEMO-1944, got keys=%v", stage, page.Items)
		}
		if c1944.PartCount != 3 || c1944.Year != 0 || c1944.BackdropURL == "" {
			t.Fatalf("%s: unexpected DEMO-1944 card: parts=%d year=%d poster=%q backdrop=%q", stage, c1944.PartCount, c1944.Year, c1944.PosterURL, c1944.BackdropURL)
		}
	}

	checkCards("after-scan")

	// Simulate an app restart: stop any in-flight art warmer, clear in-memory
	// Partial map, then query without rescanning.
	a.stopLocalArtWarm()
	a.meta().sc.ClearPartial()

	if _, err := a.LocalLibraryQuery(lib.ID, library.Query{Filter: "unmatched"}); err != nil {
		t.Fatal(err)
	}
	// Wait for the background warmLocalArt pass to complete.
	a.libWarmWG.Wait()
	checkCards("after-cold-restart-warm")
}
