package library

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"slices"
	"sort"
	"strconv"
	"sync"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func setOldMtime(t *testing.T, p string, ts time.Time) {
	t.Helper()
	if err := os.Chtimes(p, ts, ts); err != nil {
		t.Fatalf("chtimes %s: %v", p, err)
	}
}

func normalizeEntriesForCompare(entries []Entry) []Entry {
	out := make([]Entry, len(entries))
	copy(out, entries)
	sort.Slice(out, func(i, j int) bool { return out[i].Path < out[j].Path })
	return out
}

func assertEntriesEqual(t *testing.T, label string, got, want []Entry) {
	t.Helper()
	a := normalizeEntriesForCompare(got)
	b := normalizeEntriesForCompare(want)
	if len(a) != len(b) {
		t.Fatalf("%s: entry count mismatch got=%d want=%d", label, len(a), len(b))
	}
	for i := range a {
		if !reflect.DeepEqual(a[i], b[i]) {
			t.Fatalf("%s: entry[%d] mismatch\n got: %+v\nwant: %+v", label, i, a[i], b[i])
		}
	}
}

/* ==================== Task 2: Directory-Level Incremental Scanning ==================== */

func TestIncrementalDirEmptyThenAddAndGrandchildUnchangedParent(t *testing.T) {
	root := t.TempDir()
	emptyDir := filepath.Join(root, "EmptyDir")
	parentDir := filepath.Join(root, "Shows", "MyShow")
	grandDir := filepath.Join(parentDir, "Season 01")
	for _, d := range []string{emptyDir, grandDir} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	ep1 := filepath.Join(grandDir, "MyShow S01E01.mkv")
	if err := os.WriteFile(ep1, []byte("ep1"), 0o644); err != nil {
		t.Fatal(err)
	}

	// Pin deterministic old timestamps (>10s ago with non-zero nanoseconds).
	oldTS := time.Now().Add(-1 * time.Hour).Truncate(time.Second).Add(123_456_789 * time.Nanosecond)
	for _, p := range []string{ep1, grandDir, parentDir, filepath.Join(root, "Shows"), emptyDir, root} {
		setOldMtime(t, p, oldTS)
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-inc",
		Name:    "TV",
		Type:    store.LibraryTypeTV,
		Folders: []string{root},
	})

	// Initial scan builds DirSnapshotVersion=1.
	idx1, res1, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: false}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(res1.All) != 1 || idx1.Roots[pathKey(root)].DirSnapVersion != DirSnapshotVersion {
		t.Fatalf("unexpected initial scan: count=%d snapVer=%d", len(res1.All), idx1.Roots[pathKey(root)].DirSnapVersion)
	}

	// 1) Add file to previously empty dir AND add episode to grandchild dir while
	// preserving parentDir & Shows & root mtimes unchanged!
	addedEmpty := filepath.Join(emptyDir, "NewFilm.2025.mkv")
	ep2 := filepath.Join(grandDir, "MyShow S01E02.mkv")
	if err := os.WriteFile(addedEmpty, []byte("film"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(ep2, []byte("ep2"), 0o644); err != nil {
		t.Fatal(err)
	}
	// Restore parentDir, Shows, and root mtime to oldTS so ONLY emptyDir & grandDir changed.
	setOldMtime(t, parentDir, oldTS)
	setOldMtime(t, filepath.Join(root, "Shows"), oldTS)
	setOldMtime(t, root, oldTS)

	idx2, res2, err := ScanLibraryWithOptions(context.Background(), lib, idx1, ScanOptions{Full: false}, nil)
	if err != nil {
		t.Fatal(err)
	}
	_, fullRes, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "empty-add+grandchild-change", res2.All, fullRes.All)
	if len(res2.Added) != 2 {
		t.Fatalf("expected 2 added entries, got %d", len(res2.Added))
	}
	if res2.Stats.ReusedDirs == 0 {
		t.Fatalf("expected unchanged ancestor dirs to be reused, stats=%+v", res2.Stats)
	}

	// 2) Delete ep2 while keeping parentDir mtime unchanged.
	if err := os.Remove(ep2); err != nil {
		t.Fatal(err)
	}
	setOldMtime(t, parentDir, oldTS)
	setOldMtime(t, root, oldTS)
	_, res3, err := ScanLibraryWithOptions(context.Background(), lib, idx2, ScanOptions{Full: false}, nil)
	if err != nil {
		t.Fatal(err)
	}
	_, fullRes3, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "grandchild-delete", res3.All, fullRes3.All)
	if len(res3.Removed) != 1 || res3.Removed[0] != ep2 {
		t.Fatalf("expected %s removed, got %v", ep2, res3.Removed)
	}
}

func TestIncrementalInPlaceNFOArtworkAndParentPropagation(t *testing.T) {
	root := t.TempDir()
	// Show with parent tvshow.nfo + poster.jpg and Season 01 episodes.
	showDir := filepath.Join(root, "AnimeShow")
	seasonDir := filepath.Join(showDir, "Season 01")
	discDir := filepath.Join(root, "MultiDiscFilm")
	for _, d := range []string{seasonDir, discDir} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	tvNfo := filepath.Join(showDir, "tvshow.nfo")
	showPoster := filepath.Join(showDir, "poster.jpg")
	ep1 := filepath.Join(seasonDir, "AnimeShow S01E01.mkv")
	cd1 := filepath.Join(discDir, "CODE-100-CD1.strm")
	cd2 := filepath.Join(discDir, "CODE-100-CD2.strm")
	cd1Nfo := filepath.Join(discDir, "CODE-100-CD1.nfo")
	cdPoster := filepath.Join(discDir, "poster.jpg")

	_ = os.WriteFile(tvNfo, []byte(`<tvshow><title>V1</title></tvshow>`), 0o644)
	_ = os.WriteFile(showPoster, []byte("poster-v1"), 0o644)
	_ = os.WriteFile(ep1, []byte("video-ep1"), 0o644)
	_ = os.WriteFile(cd1, []byte("https://example.invalid/1"), 0o644)
	_ = os.WriteFile(cd2, []byte("https://example.invalid/2"), 0o644)
	_ = os.WriteFile(cd1Nfo, []byte(`<movie><title>Disc V1</title></movie>`), 0o644)
	_ = os.WriteFile(cdPoster, []byte("cd-poster-v1"), 0o644)

	oldTS := time.Now().Add(-2 * time.Hour).Truncate(time.Second).Add(222_333_444 * time.Nanosecond)
	for _, p := range []string{tvNfo, showPoster, ep1, cd1, cd2, cd1Nfo, cdPoster, seasonDir, showDir, discDir, root} {
		setOldMtime(t, p, oldTS)
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-mixed",
		Name:    "Mixed",
		Type:    store.LibraryTypeMixed,
		Folders: []string{root},
	})
	idx1, _, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}

	// Edit tvshow.nfo and shared CD1.nfo IN PLACE (dirs keep exact same oldTS!).
	newTS := time.Now().Add(-10 * time.Minute).Truncate(time.Second).Add(555_666_777 * time.Nanosecond)
	_ = os.WriteFile(tvNfo, []byte(`<tvshow><title>V2-LongerTitle</title></tvshow>`), 0o644)
	_ = os.WriteFile(cd1Nfo, []byte(`<movie><title>Disc V2-Updated</title></movie>`), 0o644)
	_ = os.WriteFile(cdPoster, []byte("cd-poster-v2-bytes"), 0o644)
	setOldMtime(t, tvNfo, newTS)
	setOldMtime(t, cd1Nfo, newTS)
	setOldMtime(t, cdPoster, newTS)
	// Keep directory mtimes pinned to oldTS to prove in-place edits are detected WITHOUT ReadDir!
	for _, d := range []string{seasonDir, showDir, discDir, root} {
		setOldMtime(t, d, oldTS)
	}

	idx2, res2, err := ScanLibraryWithOptions(context.Background(), lib, idx1, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if res2.Stats.ReadDirs != 0 || res2.Stats.ReusedDirs != 4 {
		t.Fatalf("expected all 4 dirs reused on in-place edits, stats=%+v", res2.Stats)
	}
	// All 3 files (ep1 via parent tvshow.nfo, cd1 & cd2 via shared CD1.nfo & poster.jpg) must be marked Changed!
	changedSet := map[string]bool{}
	for _, e := range res2.Changed {
		changedSet[e.Path] = true
	}
	for _, want := range []string{ep1, cd1, cd2} {
		if !changedSet[want] {
			t.Fatalf("expected %s in res.Changed after in-place NFO/art edit, got %v", want, changedSet)
		}
	}

	// Remove parent tvshow.nfo -> showDir mtime changes, and child seasonDir must propagate loss of tvshow.nfo!
	if err := os.Remove(tvNfo); err != nil {
		t.Fatal(err)
	}
	setOldMtime(t, seasonDir, oldTS) // child seasonDir mtime does NOT change when parent tvshow.nfo is removed!
	idx3, res3, err := ScanLibraryWithOptions(context.Background(), lib, idx2, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	_, full3, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "parent-tvshow-removed", res3.All, full3.All)
	_ = idx3
}

func TestIncrementalConfigChangeConservativeFallbacksAndEquivalence(t *testing.T) {
	rootA := t.TempDir()
	rootB := filepath.Join(rootA, "Sub") // overlapping root to verify dedup
	bdmvDir := filepath.Join(rootA, "ConcertBD", "BDMV")
	extraDir := filepath.Join(rootA, "Trailers")
	_ = os.MkdirAll(rootB, 0o755)
	_ = os.MkdirAll(bdmvDir, 0o755)
	_ = os.MkdirAll(extraDir, 0o755)
	_ = os.WriteFile(filepath.Join(rootA, "FilmA.mkv"), []byte("a"), 0o644)
	_ = os.WriteFile(filepath.Join(rootB, "FilmB.mkv"), []byte("b"), 0o644)
	_ = os.WriteFile(filepath.Join(extraDir, "FilmA-trailer.mp4"), []byte("tr"), 0o644)
	_ = os.WriteFile(filepath.Join(bdmvDir, "index.bdmv"), []byte("bd"), 0o644)

	oldTS := time.Now().Add(-1 * time.Hour).Truncate(time.Second).Add(333_000_000 * time.Nanosecond)
	for _, p := range []string{rootA, rootB, bdmvDir, filepath.Dir(bdmvDir), extraDir} {
		setOldMtime(t, p, oldTS)
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-cfg",
		Name:    "Cfg",
		Type:    store.LibraryTypeMovie,
		Folders: []string{rootA, rootB},
	})
	idx1, res1, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	// Overlapping rootB must be deduplicated against rootA.
	seenPaths := map[string]int{}
	for _, e := range res1.All {
		seenPaths[pathKey(e.Path)]++
		if seenPaths[pathKey(e.Path)] > 1 {
			t.Fatalf("duplicate path across overlapping roots: %s", e.Path)
		}
	}

	// Config change (IncludeExtra = true) invalidates ConfigSig -> forces re-enum matching full scan.
	libExtra := lib
	libExtra.Scan.IncludeExtra = true
	idx2, res2, err := ScanLibraryWithOptions(context.Background(), libExtra, idx1, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	_, full2, err := ScanLibraryWithOptions(context.Background(), libExtra, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "config-include-extra", res2.All, full2.All)
	if res2.Stats.ReusedDirs != 0 {
		t.Fatalf("config change should not reuse old dirs, stats=%+v", res2.Stats)
	}

	// Forced full scan must never reuse dirs.
	_, fullForced, err := ScanLibraryWithOptions(context.Background(), libExtra, idx2, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if fullForced.Stats.ReusedDirs != 0 || fullForced.Stats.ReadDirs == 0 {
		t.Fatalf("full scan must re-enumerate all dirs, stats=%+v", fullForced.Stats)
	}

	// Legacy v3 index (DirSnapVersion == 0) upgrades cleanly without error.
	legacyIdx := &Index{
		Version:   IndexVersion,
		LibraryID: libExtra.ID,
		ScannedAt: idx2.ScannedAt,
		Roots:     map[string]RootSnapshot{},
	}
	for k, rs := range idx2.Roots {
		rs.DirSnapVersion = 0
		rs.Dirs = nil
		legacyIdx.Roots[k] = rs
	}
	upgradedIdx, upgradedRes, err := ScanLibraryWithOptions(context.Background(), libExtra, legacyIdx, ScanOptions{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "legacy-v3-upgrade", upgradedRes.All, full2.All)
	if upgradedIdx.Roots[pathKey(rootA)].DirSnapVersion != DirSnapshotVersion {
		t.Fatalf("expected upgraded DirSnapVersion=%d", DirSnapshotVersion)
	}

	// Coarse 1s timestamp within safety window triggers conservative fallback.
	coarseNow := time.Now().Truncate(time.Second)
	setOldMtime(t, rootA, coarseNow)
	_, coarseRes, err := ScanLibraryWithOptions(context.Background(), libExtra, upgradedIdx, ScanOptions{
		Now: func() int64 { return coarseNow.Add(500 * time.Millisecond).UnixNano() },
	}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if coarseRes.Stats.FullFallbackDirs == 0 {
		t.Fatalf("expected coarse recent mtime to trigger conservative fallback, stats=%+v", coarseRes.Stats)
	}

	// UNC path detection sanity check.
	if !isUNCPath(`\\nas\movies`) || !isUNCPath(`//nas/movies`) || isUNCPath(rootA) {
		t.Fatalf("unexpected isUNCPath classification")
	}
}

func buildSyntheticDiskTree(tb testing.TB, dirCount int) (string, store.LocalLibrary) {
	tb.Helper()
	root := tb.TempDir()
	oldTS := time.Now().Add(-2 * time.Hour).Truncate(time.Second).Add(111_222_333 * time.Nanosecond)
	for i := 0; i < dirCount; i++ {
		sub := filepath.Join(root, fmt.Sprintf("Cat-%02d", i/20), fmt.Sprintf("Work-%04d", i))
		if err := os.MkdirAll(sub, 0o755); err != nil {
			tb.Fatal(err)
		}
		vid := filepath.Join(sub, fmt.Sprintf("Work-%04d.strm", i))
		nfo := filepath.Join(sub, fmt.Sprintf("Work-%04d.nfo", i))
		poster := filepath.Join(sub, "poster.jpg")
		_ = os.WriteFile(vid, []byte("https://example.invalid/v.mp4"), 0o644)
		_ = os.WriteFile(nfo, []byte(`<movie><title>W</title><year>2024</year></movie>`), 0o644)
		_ = os.WriteFile(poster, []byte("jpg"), 0o644)
		_ = os.Chtimes(vid, oldTS, oldTS)
		_ = os.Chtimes(nfo, oldTS, oldTS)
		_ = os.Chtimes(poster, oldTS, oldTS)
		_ = os.Chtimes(sub, oldTS, oldTS)
	}
	// Pin category dirs and root mtime too.
	for c := 0; c <= (dirCount-1)/20; c++ {
		_ = os.Chtimes(filepath.Join(root, fmt.Sprintf("Cat-%02d", c)), oldTS, oldTS)
	}
	_ = os.Chtimes(root, oldTS, oldTS)
	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-bench-disk",
		Name:    "BenchDisk",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
	})
	return root, lib
}

func TestIncrementalSyntheticTreeSkipRateAndComparison(t *testing.T) {
	root, lib := buildSyntheticDiskTree(t, 220)

	tFull0 := time.Now()
	idxFull, fullRes, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	fullDur := time.Since(tFull0)
	if err != nil {
		t.Fatal(err)
	}
	if len(fullRes.All) != 220 {
		t.Fatalf("expected 220 files, got %d", len(fullRes.All))
	}

	// Unchanged incremental scan: must skip >= 90% of ReadDir calls.
	tInc0 := time.Now()
	idxInc, incRes, err := ScanLibraryWithOptions(context.Background(), lib, idxFull, ScanOptions{Full: false}, nil)
	incDur := time.Since(tInc0)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "synthetic-unchanged-inc-vs-full", incRes.All, fullRes.All)

	totalDirs := incRes.Stats.ReadDirs + incRes.Stats.ReusedDirs
	skipRate := float64(incRes.Stats.ReusedDirs) / float64(max(1, totalDirs)) * 100
	t.Logf("[metric] 220-work tree (%d dirs): FULL readDirs=%d reused=%d stats=%d dur=%s | INC(unchanged) readDirs=%d reused=%d stats=%d dur=%s skip=%.1f%%",
		totalDirs, fullRes.Stats.ReadDirs, fullRes.Stats.ReusedDirs, fullRes.Stats.StatCalls, fullDur,
		incRes.Stats.ReadDirs, incRes.Stats.ReusedDirs, incRes.Stats.StatCalls, incDur, skipRate)
	if skipRate < 90.0 {
		t.Fatalf("ReadDir skip rate %.1f%% < 90%% target (read=%d reused=%d)", skipRate, incRes.Stats.ReadDirs, incRes.Stats.ReusedDirs)
	}

	// Single leaf dir modification: only the touched leaf dir re-reads.
	targetLeaf := filepath.Join(root, "Cat-05", "Work-0105")
	_ = os.WriteFile(filepath.Join(targetLeaf, "Work-0105-Bonus.strm"), []byte("https://example.invalid/b"), 0o644)
	tMod0 := time.Now()
	_, modRes, err := ScanLibraryWithOptions(context.Background(), lib, idxInc, ScanOptions{Full: false}, nil)
	modDur := time.Since(tMod0)
	if err != nil {
		t.Fatal(err)
	}
	_, fullAfter, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		t.Fatal(err)
	}
	assertEntriesEqual(t, "synthetic-1leaf-mod-inc-vs-full", modRes.All, fullAfter.All)
	modSkip := float64(modRes.Stats.ReusedDirs) / float64(max(1, modRes.Stats.ReadDirs+modRes.Stats.ReusedDirs)) * 100
	t.Logf("[metric] 220-work tree (1 leaf modified): INC readDirs=%d reused=%d stats=%d dur=%s skip=%.1f%%",
		modRes.Stats.ReadDirs, modRes.Stats.ReusedDirs, modRes.Stats.StatCalls, modDur, modSkip)
	if modSkip < 90.0 {
		t.Fatalf("1-leaf-mod ReadDir skip rate %.1f%% < 90%%", modSkip)
	}
}

func BenchmarkIncrementalVsFullScan(b *testing.B) {
	_, lib := buildSyntheticDiskTree(b, 220)
	idx, _, err := ScanLibraryWithOptions(context.Background(), lib, nil, ScanOptions{Full: true}, nil)
	if err != nil {
		b.Fatal(err)
	}
	b.Run("Full220Dirs", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			_, _, err := ScanLibraryWithOptions(context.Background(), lib, idx, ScanOptions{Full: true}, nil)
			if err != nil {
				b.Fatal(err)
			}
		}
	})
	b.Run("IncrementalUnchanged220Dirs", func(b *testing.B) {
		b.ReportAllocs()
		for i := 0; i < b.N; i++ {
			_, _, err := ScanLibraryWithOptions(context.Background(), lib, idx, ScanOptions{Full: false}, nil)
			if err != nil {
				b.Fatal(err)
			}
		}
	})
}

/* ==================== Task 3: Read-Only QueryCache & Pagination ==================== */

func buildSyntheticQueryFixture(fileCount int) (store.LocalLibrary, *Index, map[string]MetaSnapshot, QueryContext) {
	root := "/synthetic/root"
	entries := make([]Entry, 0, fileCount)
	metas := make(map[string]MetaSnapshot, fileCount)
	watched := map[string]bool{}
	favs := map[string]bool{}
	progress := map[string]float64{}
	playedAt := map[string]int64{}

	genresPool := []string{"Action", "Drama", "Sci-Fi", "Anime", "Thriller", "Comedy"}
	actorsPool := []string{"Alice Tanaka", "Bob Sato", "Carol Lin", "Dave Chen", "Eve Mori", "Frank Wu"}

	// Include multi-CD movies (100 stacked 2-CD pairs = 200 files) + anime show
	// (12 main + 2 specials + 2 bonus = 16 files) + standalone movies for the rest.
	idx := 0
	// 1) Anime show with main, special (Season 0), and bonus extras.
	showDir := "/Anime/SteinsTest"
	for ep := 1; ep <= 12 && idx < fileCount; ep++ {
		p := fmt.Sprintf("%s%s/Season 01/SteinsTest S01E%02d.mkv", root, showDir, ep)
		id := fmt.Sprintf("f-%06d", idx)
		entries = append(entries, Entry{
			ID: id, Root: root, RelDir: showDir + "/Season 01", Path: p,
			Name: fmt.Sprintf("SteinsTest S01E%02d.mkv", ep), ModTime: int64(1_700_000_000_000 + idx*1000),
			ShowDir: showDir, ShowName: "SteinsTest", Season: 1, SeasonSet: true, Episode: ep, Category: "main",
		})
		metas["local|"+p] = MetaSnapshot{
			Found: true, Source: "bangumi", ID: 9001, Kind: "tv", Title: "SteinsTest", Year: 2011,
			ReleaseDate: "2011-04-06", Rating: 9.1, Genres: []string{"Sci-Fi", "Anime"},
			Actors: []string{"Alice Tanaka", "Bob Sato"}, PosterURL: "http://gw/p/9001", BackdropURL: "http://gw/b/9001",
			Season: 1, Episode: ep, WorkKey: "bangumi|9001",
		}
		if ep <= 4 {
			watched[id] = true
		}
		idx++
	}
	for sp := 1; sp <= 2 && idx < fileCount; sp++ {
		p := fmt.Sprintf("%s%s/Specials/SteinsTest S00E%02d OVA.mkv", root, showDir, sp)
		id := fmt.Sprintf("f-%06d", idx)
		entries = append(entries, Entry{
			ID: id, Root: root, RelDir: showDir + "/Specials", Path: p,
			Name: fmt.Sprintf("SteinsTest S00E%02d OVA.mkv", sp), ModTime: int64(1_700_000_000_000 + idx*1000),
			ShowDir: showDir, ShowName: "SteinsTest", Season: 0, SeasonSet: true, Episode: sp, Category: "special",
		})
		metas["local|"+p] = MetaSnapshot{
			Found: true, Source: "bangumi", ID: 9001, Kind: "tv", Title: "SteinsTest", Year: 2011,
			Season: 0, SeasonZero: true, Episode: sp, WorkKey: "bangumi|9001",
		}
		idx++
	}
	for b := 1; b <= 2 && idx < fileCount; b++ {
		p := fmt.Sprintf("%s%s/Season 01/SteinsTest NCOP%02d.mkv", root, showDir, b)
		id := fmt.Sprintf("f-%06d", idx)
		entries = append(entries, Entry{
			ID: id, Root: root, RelDir: showDir + "/Season 01", Path: p,
			Name: fmt.Sprintf("SteinsTest NCOP%02d.mkv", b), ModTime: int64(1_700_000_000_000 + idx*1000),
			ShowDir: showDir, ShowName: "SteinsTest", Category: "bonus",
		})
		metas["local|"+p] = MetaSnapshot{
			Found: true, Source: "bangumi", ID: 9001, Kind: "tv", Title: "SteinsTest", WorkKey: "bangumi|9001",
		}
		idx++
	}

	// 2) Multi-CD movies (20 pairs = 40 files).
	for d := 0; d < 20 && idx+1 < fileCount; d++ {
		rel := fmt.Sprintf("/Discs/DISC-%04d", d)
		for cd := 1; cd <= 2; cd++ {
			name := fmt.Sprintf("DISC-%04d-CD%d.strm", d, cd)
			p := root + rel + "/" + name
			id := fmt.Sprintf("f-%06d", idx)
			entries = append(entries, Entry{
				ID: id, Root: root, RelDir: rel, Path: p, Name: name,
				ModTime: int64(1_700_000_000_000 + idx*1000), IsStrm: true,
				PartLabel: fmt.Sprintf("CD%d", cd), PartOrder: cd,
			})
			metas["local|"+p] = MetaSnapshot{
				Found: true, Source: "nfo", ID: 50000 + d, Kind: "movie",
				Title:       fmt.Sprintf("MultiDisc %04d", d),
				Year:        2020 + (d % 6),
				ReleaseDate: fmt.Sprintf("%04d-%02d-%02d", 2020+(d%6), (d%12)+1, (d%28)+1),
				Rating:      7.0 + float64(d%30)*0.1,
				Genres:      []string{genresPool[d%len(genresPool)]},
				Actors:      []string{actorsPool[d%len(actorsPool)]},
				PosterURL:   fmt.Sprintf("http://gw/p/d%d", d),
				BackdropURL: fmt.Sprintf("http://gw/b/d%d", d),
			}
			if d == 0 && cd == 1 {
				watched[id] = true // CD1 watched -> ResumePart must point to CD2 (index 1)
			}
			idx++
		}
	}

	// 3) Standalone movies for the remaining fileCount.
	for idx < fileCount {
		rel := fmt.Sprintf("/Movies/B%02d", idx%50)
		name := fmt.Sprintf("Movie-%05d.strm", idx)
		p := root + rel + "/" + name
		id := fmt.Sprintf("f-%06d", idx)
		year := 1995 + (idx % 31)
		entries = append(entries, Entry{
			ID: id, Root: root, RelDir: rel, Path: p, Name: name,
			ModTime: int64(1_700_000_000_000 + idx*1000), IsStrm: true,
		})
		metas["local|"+p] = MetaSnapshot{
			Found: true, Source: "nfo", ID: 100000 + idx, Kind: "movie",
			Title:       fmt.Sprintf("Synthetic Film %05d", idx),
			Year:        year,
			ReleaseDate: fmt.Sprintf("%04d-%02d-%02d", year, (idx%12)+1, (idx%28)+1),
			Rating:      5.0 + float64(idx%50)*0.1,
			Genres:      []string{genresPool[idx%len(genresPool)], genresPool[(idx+2)%len(genresPool)]},
			Actors:      []string{actorsPool[idx%len(actorsPool)], actorsPool[(idx+1)%len(actorsPool)]},
			PosterURL:   fmt.Sprintf("http://gw/p/%d", idx),
			BackdropURL: fmt.Sprintf("http://gw/b/%d", idx),
		}
		if idx%7 == 0 {
			watched[id] = true
		}
		if idx%11 == 0 {
			favs[id] = true
		}
		if idx%13 == 0 && !watched[id] {
			progress[id] = 0.45
			playedAt[id] = int64(1_710_000_000_000 + idx)
		}
		idx++
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:         "lib-perf",
		Name:       "Synthetic",
		Type:       store.LibraryTypeMixed,
		Folders:    []string{root},
		ShowOnHome: true,
	})
	index := &Index{
		Version:   IndexVersion,
		LibraryID: lib.ID,
		ScannedAt: 1_720_000_000_000,
		Roots: map[string]RootSnapshot{
			pathKey(root): {Root: root, ScannedAt: 1_720_000_000_000, Entries: entries},
		},
	}
	ctx := QueryContext{
		Watched:          watched,
		Favorites:        favs,
		Progress:         progress,
		PlayedAt:         playedAt,
		ShowScrapedTitle: true,
		MetaOf:           func(key string) MetaSnapshot { return metas[key] },
	}
	return lib, index, metas, ctx
}

func TestQueryCacheSynthetic2300And10000TenPages(t *testing.T) {
	for _, n := range []int{2300, 10000} {
		t.Run(fmt.Sprintf("%dFiles", n), func(t *testing.T) {
			lib, idx, _, qctx := buildSyntheticQueryFixture(n)
			cache := NewQueryCache()
			key := SnapshotKey{
				AccountDir:       "/acct/A/libraries",
				LibraryID:        lib.ID,
				IndexGen:         1,
				ConfigSig:        LibraryConfigSig(lib),
				StateRev:         1,
				MetaRev:          1,
				PartialRev:       0,
				GatewayBase:      "http://127.0.0.1:9999",
				ShowScrapedTitle: true,
			}

			// Verify 10 consecutive pages under release desc sort.
			const pageSize = 120
			seenKeys := map[string]bool{}
			var coldDur time.Duration
			var warmTotal time.Duration
			var totalExpected int

			for p := 0; p < 10; p++ {
				q := Query{SortBy: "release", SortOrder: "desc", Seed: int64(p + 100), Start: p * pageSize, Limit: pageSize}
				t0 := time.Now()
				got := cache.Query(key, lib, idx, q, func() QueryContext { return qctx })
				dt := time.Since(t0)
				if p == 0 {
					coldDur = dt
					totalExpected = got.Total
				} else {
					warmTotal += dt
				}
				if p == 0 || p == 9 {
					// Cross-check exact equality against uncached QueryIndex.
					want := QueryIndex(lib, idx, q, qctx)
					if !reflect.DeepEqual(got, want) {
						t.Fatalf("page %d mismatch vs uncached QueryIndex", p)
					}
				}
				if got.Total != totalExpected {
					t.Fatalf("page %d total changed: %d vs %d", p, got.Total, totalExpected)
				}
				for _, c := range got.Items {
					if seenKeys[c.Key] {
						t.Fatalf("duplicate card across pages: %s", c.Key)
					}
					seenKeys[c.Key] = true
				}
			}

			st := cache.Stats()
			if st.SnapshotBuilds != 1 || st.SortBuilds != 1 || st.SnapshotHits != 9 || st.SortHits != 9 || st.PageSlices != 10 {
				t.Fatalf("unexpected cache stats across 10 pages (including non-random seed changes): %+v", st)
			}
			if len(seenKeys) != 10*pageSize {
				t.Fatalf("expected %d unique cards across 10 pages, got %d", 10*pageSize, len(seenKeys))
			}

			// Verify multi-CD & anime show semantics inside the cached snapshot.
			detail, ok := cache.ShowDetail(key, lib, idx, "work:bangumi|9001", func() QueryContext { return qctx })
			if !ok || len(detail.Episodes) != 14 || len(detail.Extras) != 2 {
				t.Fatalf("unexpected ShowDetail from cached snapshot: ok=%v eps=%d extras=%d", ok, len(detail.Episodes), len(detail.Extras))
			}
			// ShowDetail MUST reuse the existing snapshot without rebuilding!
			if cache.Stats().SnapshotBuilds != 1 {
				t.Fatalf("ShowDetail unexpectedly rebuilt snapshot: %+v", cache.Stats())
			}

			// Check multi-CD card DISC-0000 has 2 parts and ResumePart==1 (CD2).
			discPage := cache.Query(key, lib, idx, Query{Search: "MultiDisc 0000", Limit: 10}, func() QueryContext { return qctx })
			if discPage.Total != 1 || discPage.Items[0].PartCount != 2 || discPage.Items[0].ResumePart != 1 {
				t.Fatalf("unexpected multi-CD card: %+v", discPage.Items)
			}

			// Verify random sort stability across pages with same seed + no duplicates/omissions.
			randSeen := map[string]bool{}
			for p := 0; p < 5; p++ {
				rp := cache.Query(key, lib, idx, Query{SortBy: "random", Seed: 42, Start: p * 100, Limit: 100}, func() QueryContext { return qctx })
				for _, c := range rp.Items {
					if randSeen[c.Key] {
						t.Fatalf("duplicate card in random pagination: %s", c.Key)
					}
					randSeen[c.Key] = true
				}
			}
			if len(randSeen) != 500 {
				t.Fatalf("expected 500 unique cards across 5 random pages, got %d", len(randSeen))
			}

			// Verify actor filter across pages.
			actorPage := cache.Query(key, lib, idx, Query{Actor: "Alice Tanaka", SortBy: "name", SortOrder: "asc", Limit: 50}, func() QueryContext { return qctx })
			if actorPage.Total == 0 || len(actorPage.Items) == 0 {
				t.Fatalf("expected actor filter results")
			}
			for _, c := range actorPage.Items {
				if !slices.Contains(c.Actors, "Alice Tanaka") {
					t.Fatalf("card %s missing actor Alice Tanaka", c.Key)
				}
			}

			// Measure allocation ratio for warm page vs cold query.
			warmAllocs := testing.AllocsPerRun(20, func() {
				_ = cache.Query(key, lib, idx, Query{SortBy: "release", SortOrder: "desc", Start: 240, Limit: pageSize}, func() QueryContext { return qctx })
			})
			t.Logf("[metric] %d files (10 pages x %d): coldPage=%s avgWarmPage=%s warmAllocs=%.0f stats=%+v",
				n, pageSize, coldDur, warmTotal/9, warmAllocs, st)
		})
	}
}

func TestQueryCacheAccountIsolationDefensiveCloneAndSingleflight(t *testing.T) {
	libA, idxA, _, ctxA := buildSyntheticQueryFixture(200)
	libB, idxB, metasB, ctxB := buildSyntheticQueryFixture(120)
	// Same LibraryID on two different accounts!
	libB.ID = libA.ID
	for k, m := range metasB {
		m.Title = "AccountB-" + m.Title
		metasB[k] = m
	}

	cache := NewQueryCache()
	keyA := SnapshotKey{AccountDir: "/acct/A/libraries", LibraryID: libA.ID, IndexGen: 1, ConfigSig: LibraryConfigSig(libA), StateRev: 1, MetaRev: 1, GatewayBase: "http://gw", ShowScrapedTitle: true}
	keyB := SnapshotKey{AccountDir: "/acct/B/libraries", LibraryID: libB.ID, IndexGen: 1, ConfigSig: LibraryConfigSig(libB), StateRev: 1, MetaRev: 1, GatewayBase: "http://gw", ShowScrapedTitle: true}

	pA := cache.Query(keyA, libA, idxA, Query{Limit: 10}, func() QueryContext { return ctxA })
	pB := cache.Query(keyB, libB, idxB, Query{Limit: 10}, func() QueryContext { return ctxB })
	if pA.TotalFiles == pB.TotalFiles || pA.Items[0].Title == pB.Items[0].Title {
		t.Fatalf("account isolation failed: A=(%d,%q) B=(%d,%q)", pA.TotalFiles, pA.Items[0].Title, pB.TotalFiles, pB.Items[0].Title)
	}

	// Defensive clone: mutating returned cards/facets/show must NOT corrupt cache.
	origTitle := pA.Items[0].Title
	pA.Items[0].Title = "MUTATED"
	if len(pA.Items[0].Genres) > 0 {
		pA.Items[0].Genres[0] = "MUTATED"
	}
	if pA.Items[0].Item != nil {
		pA.Items[0].Item.Title = "MUTATED"
	}
	if len(pA.Facets.Genres) > 0 {
		pA.Facets.Genres[0] = "MUTATED"
	}
	pA2 := cache.Query(keyA, libA, idxA, Query{Limit: 10}, func() QueryContext { return ctxA })
	if pA2.Items[0].Title != origTitle || (len(pA2.Items[0].Genres) > 0 && pA2.Items[0].Genres[0] == "MUTATED") || (len(pA2.Facets.Genres) > 0 && pA2.Facets.Genres[0] == "MUTATED") {
		t.Fatalf("cache was corrupted by caller mutation: %+v", pA2.Items[0])
	}

	// Singleflight coalescing under concurrent cold requests.
	freshCache := NewQueryCache()
	var wg sync.WaitGroup
	start := make(chan struct{})
	const callers = 8
	for i := 0; i < callers; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			_ = freshCache.Query(keyA, libA, idxA, Query{SortBy: "name", Start: i * 10, Limit: 10}, func() QueryContext {
				time.Sleep(15 * time.Millisecond)
				return ctxA
			})
		}(i)
	}
	close(start)
	wg.Wait()
	sf := freshCache.Stats()
	if sf.SnapshotBuilds != 1 || sf.SortBuilds != 1 || sf.Coalesced == 0 {
		t.Fatalf("expected singleflight coalescing (1 build, 1 sort, coalesced>0), got %+v", sf)
	}
}

func BenchmarkQueryTenPages(b *testing.B) {
	for _, n := range []int{2300, 10000} {
		lib, idx, _, qctx := buildSyntheticQueryFixture(n)
		key := SnapshotKey{
			AccountDir: "/acct/bench/libraries", LibraryID: lib.ID, IndexGen: 1,
			ConfigSig: LibraryConfigSig(lib), StateRev: 1, MetaRev: 1,
			GatewayBase: "http://127.0.0.1:9999", ShowScrapedTitle: true,
		}
		prefix := strconv.Itoa(n) + "Files"

		b.Run(prefix+"/Uncached10Pages", func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				for p := 0; p < 10; p++ {
					_ = QueryIndex(lib, idx, Query{SortBy: "release", SortOrder: "desc", Start: p * 120, Limit: 120}, qctx)
				}
			}
		})

		b.Run(prefix+"/Cached10PagesColdToWarm", func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				c := NewQueryCache()
				for p := 0; p < 10; p++ {
					_ = c.Query(key, lib, idx, Query{SortBy: "release", SortOrder: "desc", Start: p * 120, Limit: 120}, func() QueryContext { return qctx })
				}
			}
		})

		b.Run(prefix+"/CachedWarmSinglePage", func(b *testing.B) {
			c := NewQueryCache()
			_ = c.Query(key, lib, idx, Query{SortBy: "release", SortOrder: "desc", Start: 0, Limit: 120}, func() QueryContext { return qctx })
			b.ResetTimer()
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				_ = c.Query(key, lib, idx, Query{SortBy: "release", SortOrder: "desc", Start: ((i % 9) + 1) * 120, Limit: 120}, func() QueryContext { return qctx })
			}
		})
	}
	_ = runtime.GOOS
}
