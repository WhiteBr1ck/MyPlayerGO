package library

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func mustWriteFile(t *testing.T, p string, data string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(data), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestScanDeepDirectoriesAndSTRM(t *testing.T) {
	root := t.TempDir()
	// 6 levels deep (previously truncated by depth > 4)
	deepStrm := filepath.Join(root, "TV", "国产剧", "2025", "三体", "Season 1", "三体.S01E01.strm")
	mustWriteFile(t, deepStrm, "https://example.com/stream/1.mkv")
	mustWriteFile(t, filepath.Join(filepath.Dir(deepStrm), "三体.S01E01.nfo"), "<episodedetails><title>E1</title></episodedetails>")
	mustWriteFile(t, filepath.Join(filepath.Dir(deepStrm), "三体.S01E01-poster.jpg"), "img")

	// Excluded directory should be ignored
	mustWriteFile(t, filepath.Join(root, "Extras", "trailer.mkv"), "vid")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-tv",
		Name:    "电视剧",
		Type:    store.LibraryTypeTV,
		Folders: []string{root},
		Scan:    store.LibraryScanPolicy{ExcludeDirs: []string{"Extras"}},
	})

	idx, res, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(res.All) != 1 {
		t.Fatalf("expected 1 deep strm item, got %d: %+v", len(res.All), res.All)
	}
	e := res.All[0]
	if !e.IsStrm || !e.HasNfo || !e.HasPoster || e.ModTime <= 0 {
		t.Fatalf("unexpected entry flags: %+v", e)
	}
	if e.ShowName != "三体" || e.Season != 1 || e.Episode != 1 {
		t.Fatalf("unexpected show grouping: %+v", e)
	}
	if idx == nil || len(idx.Roots) != 1 {
		t.Fatalf("unexpected index: %+v", idx)
	}
}

func TestOfflineRootPreservesCachedEntries(t *testing.T) {
	rootOnline := t.TempDir()
	rootRemovable := t.TempDir()
	mustWriteFile(t, filepath.Join(rootOnline, "MovieA (2024).mkv"), "a")
	mustWriteFile(t, filepath.Join(rootRemovable, "MovieB (2023).strm"), "https://example.com/b.mkv")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-mov",
		Name:    "电影",
		Type:    store.LibraryTypeMovie,
		Folders: []string{rootOnline, rootRemovable},
	})

	idx1, res1, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(res1.All) != 2 {
		t.Fatalf("first scan = %d, want 2", len(res1.All))
	}

	// Simulate drive disconnect by removing rootRemovable.
	if err := os.RemoveAll(rootRemovable); err != nil {
		t.Fatal(err)
	}
	idx2, res2, err := ScanLibrary(context.Background(), lib, idx1, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(res2.All) != 2 {
		t.Fatalf("offline root should keep cached items, got %d", len(res2.All))
	}
	if len(res2.Status.OfflineRoots) != 1 || res2.Status.OfflineRoots[0] != rootRemovable {
		t.Fatalf("offline roots = %v, want [%s]", res2.Status.OfflineRoots, rootRemovable)
	}
	if len(idx2.OfflineRoots()) != 1 {
		t.Fatalf("idx2.OfflineRoots() = %v", idx2.OfflineRoots())
	}
}

func TestCrossDirectoryShowMergingAndQueryFilters(t *testing.T) {
	rootA := t.TempDir()
	rootB := t.TempDir()
	ep1 := filepath.Join(rootA, "进击的巨人", "Season 1", "S01E01.mkv")
	ep2 := filepath.Join(rootB, "进击的巨人", "Season 2", "S02E01.strm")
	mustWriteFile(t, ep1, "a")
	mustWriteFile(t, ep2, "https://example.com/s2e1.mkv")
	_ = os.Chtimes(ep1, time.Now().Add(-2*time.Hour), time.Now().Add(-2*time.Hour))
	_ = os.Chtimes(ep2, time.Now(), time.Now())

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-anime",
		Name:    "动画",
		Type:    store.LibraryTypeAnime,
		Folders: []string{rootA, rootB},
	})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}

	ctx := QueryContext{
		Watched:          map[string]bool{store.MediaID(ep1): true},
		Favorites:        map[string]bool{},
		ShowScrapedTitle: true,
		MetaOf: func(key string) MetaSnapshot {
			return MetaSnapshot{
				Found:   true,
				Source:  "tmdb",
				ID:      1429,
				Kind:    "tv",
				Title:   "进击的巨人",
				Year:    2013,
				Rating:  8.7,
				Genres:  []string{"动画", "动作"},
				WorkKey: "tmdb|1429",
			}
		},
	}

	page := QueryIndex(lib, idx, Query{SortBy: "rating", SortOrder: "desc"}, ctx)
	if page.Total != 1 || len(page.Items) != 1 {
		t.Fatalf("expected 1 merged show across 2 roots, got total=%d items=%+v", page.Total, page.Items)
	}
	card := page.Items[0]
	if card.Kind != "show" || card.EpisodeCount != 2 || card.SeasonCount != 2 || card.WatchedCount != 1 || len(card.RootFolders) != 2 {
		t.Fatalf("unexpected merged show card: %+v", card)
	}
	if len(page.Facets.Genres) != 2 || len(page.Facets.Years) != 1 || page.Facets.Years[0] != 2013 {
		t.Fatalf("unexpected facets: %+v", page.Facets)
	}

	detail, ok := BuildShowDetail(lib, idx, card.Key, ctx)
	if !ok || len(detail.Episodes) != 2 {
		t.Fatalf("BuildShowDetail failed: ok=%v detail=%+v", ok, detail)
	}
	if detail.Episodes[0].Season != 1 || detail.Episodes[1].Season != 2 {
		t.Fatalf("unexpected episode ordering: %+v", detail.Episodes)
	}

	// Filter by rootB should still find the merged show.
	byFolder := QueryIndex(lib, idx, Query{Folder: rootB}, ctx)
	if byFolder.Total != 1 {
		t.Fatalf("filter by rootB = %d, want 1", byFolder.Total)
	}
}

func TestVRLibraryNeverCollapsesIntoShows(t *testing.T) {
	root := t.TempDir()
	mustWriteFile(t, filepath.Join(root, "StudioA", "VR-001.S01E01.mp4"), "1")
	mustWriteFile(t, filepath.Join(root, "StudioA", "VR-001.S01E02.mp4"), "2")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-vr",
		Name:    "VR",
		Type:    store.LibraryTypeVR,
		Folders: []string{root},
	})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	page := QueryIndex(lib, idx, Query{}, QueryContext{})
	if page.Total != 2 {
		t.Fatalf("VR library should keep items flat, got %d", page.Total)
	}
	for _, c := range page.Items {
		if c.Kind != "movie" {
			t.Fatalf("VR card should be flat movie item, got %s", c.Kind)
		}
	}
}

func TestScanSkipsTrailersAndExtrasByDefault(t *testing.T) {
	root := t.TempDir()
	mustWriteFile(t, filepath.Join(root, "MOVIE-971", "MOVIE-971.strm"), "https://example.com/main.mp4")
	mustWriteFile(t, filepath.Join(root, "MOVIE-971", "MOVIE-971.nfo"), "<movie><title>MOVIE-971</title></movie>")
	mustWriteFile(t, filepath.Join(root, "MOVIE-971", "poster.jpg"), "img")
	mustWriteFile(t, filepath.Join(root, "MOVIE-971", "trailers", "MOVIE-971-Trailer.strm"), "https://example.com/trailer.mp4")
	mustWriteFile(t, filepath.Join(root, "MOVIE-971", "MOVIE-971-sample.mp4"), "sample")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-catalog",
		Name:    "Movies",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
	})
	idx, res, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	page := QueryIndex(lib, idx, Query{}, QueryContext{})
	if page.Total != 1 || len(page.Items) != 1 || filepath.Base(page.Items[0].Item.Path) != "MOVIE-971.strm" {
		t.Fatalf("expected only main movie (trailers/samples hidden), got total=%d items=%+v all=%+v", page.Total, page.Items, res.All)
	}

	// Enabling IncludeExtra includes trailers & samples as flagged extras.
	lib.Scan.IncludeExtra = true
	idx2, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	page2 := QueryIndex(lib, idx2, Query{}, QueryContext{})
	if page2.Total != 3 {
		t.Fatalf("with IncludeExtra expected 3 items, got %d", page2.Total)
	}
}

func TestMultiPartScannerAndReleaseDateSort(t *testing.T) {
	root := t.TempDir()
	// Stacked 3-part movie with NFO only on CD1 + folder poster.jpg.
	mustWriteFile(t, filepath.Join(root, "SAMPLEFILM-900", "SAMPLEFILM-900-CD1.strm"), "https://example.com/1")
	mustWriteFile(t, filepath.Join(root, "SAMPLEFILM-900", "SAMPLEFILM-900-CD2.strm"), "https://example.com/2")
	mustWriteFile(t, filepath.Join(root, "SAMPLEFILM-900", "SAMPLEFILM-900-CD3.strm"), "https://example.com/3")
	mustWriteFile(t, filepath.Join(root, "SAMPLEFILM-900", "SAMPLEFILM-900-CD1.nfo"), "<movie><title>SAMPLEFILM-900</title></movie>")
	mustWriteFile(t, filepath.Join(root, "SAMPLEFILM-900", "poster.jpg"), "img")

	// Additional movies to test release-date sorting.
	pNew := filepath.Join(root, "FilmNew", "FilmNew.strm")
	pMid := filepath.Join(root, "FilmMid", "FilmMid.strm")
	pYearOnly := filepath.Join(root, "FilmYearOnly", "FilmYearOnly.strm")
	mustWriteFile(t, pNew, "https://example.com/new")
	mustWriteFile(t, pMid, "https://example.com/mid")
	mustWriteFile(t, pYearOnly, "https://example.com/year")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-parts",
		Name:    "Movies",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
	})
	idx, res, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}

	partsFound := map[string]Entry{}
	for _, e := range res.All {
		if e.PartLabel != "" {
			partsFound[e.PartLabel] = e
		}
	}
	if len(partsFound) != 3 {
		t.Fatalf("expected 3 multi-part entries with PartLabel, got %+v", partsFound)
	}
	for _, label := range []string{"CD1", "CD2", "CD3"} {
		e, ok := partsFound[label]
		if !ok || !e.HasNfo || !e.HasPoster {
			t.Fatalf("part %s should inherit HasNfo & HasPoster: %+v", label, e)
		}
	}

	metas := map[string]MetaSnapshot{
		"local|" + pNew:      {Found: true, Source: "nfo", Title: "Newest", Year: 2025, ReleaseDate: "2025-02-20", Tags: []string{"独家标签"}},
		"local|" + pMid:      {Found: true, Source: "nfo", Title: "Middle", Year: 2025, ReleaseDate: "2025-01-05"},
		"local|" + pYearOnly: {Found: true, Source: "nfo", Title: "YearOnly", Year: 2024},
	}
	ctx := QueryContext{
		ShowScrapedTitle: true,
		MetaOf:           func(k string) MetaSnapshot { return metas[k] },
	}

	page := QueryIndex(lib, idx, Query{SortBy: "release", SortOrder: "desc"}, ctx)
	if len(page.Items) < 3 {
		t.Fatalf("expected at least 3 items, got %d", len(page.Items))
	}
	if page.Items[0].Title != "Newest" || page.Items[1].Title != "Middle" || page.Items[2].Title != "YearOnly" {
		t.Fatalf("unexpected release sort order: %q, %q, %q", page.Items[0].Title, page.Items[1].Title, page.Items[2].Title)
	}
	if page.Items[0].ReleaseDate != "2025-02-20" {
		t.Fatalf("card missing ReleaseDate: %+v", page.Items[0])
	}

	// Search by tag should match "Newest".
	byTag := QueryIndex(lib, idx, Query{Search: "独家标签"}, ctx)
	if byTag.Total != 1 || byTag.Items[0].Title != "Newest" {
		t.Fatalf("expected tag search to find Newest, got %+v", byTag.Items)
	}
}

func TestMultiCDMovieAggregationResumeAndEdgeCases(t *testing.T) {
	root := t.TempDir()
	// 1) CD1..CD10 numeric ordering (must not sort CD10 before CD2).
	var epicPaths []string
	for i := 1; i <= 10; i++ {
		name := "Epic-CD" + string(rune('0'+i)) + ".strm"
		if i == 10 {
			name = "Epic-CD10.strm"
		}
		p := filepath.Join(root, "Epic", name)
		mustWriteFile(t, p, "https://example.com/"+name)
		epicPaths = append(epicPaths, p)
	}
	// 2) Missing disc (CD1, CD3, CD4).
	for _, n := range []string{"Gap-CD4.strm", "Gap-CD1.strm", "Gap-CD3.strm"} {
		mustWriteFile(t, filepath.Join(root, "Gap", n), "https://example.com/"+n)
	}
	// 3) Multiple resolutions/versions must stay separate (not merged as discs).
	mustWriteFile(t, filepath.Join(root, "MultiVer", "Film - 4K.strm"), "https://example.com/4k")
	mustWriteFile(t, filepath.Join(root, "MultiVer", "Film - 1080p.strm"), "https://example.com/1080")
	// 4) Ordinary numbered movie titles must stay separate.
	mustWriteFile(t, filepath.Join(root, "Seq", "Dune 1.mkv"), "1")
	mustWriteFile(t, filepath.Join(root, "Seq", "Dune 2.mkv"), "2")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-cd",
		Name:    "Movies",
		Type:    store.LibraryTypeMovie,
		Folders: []string{root},
	})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}

	// Expected cards: Epic (1), Gap (1), Film 4K (1), Film 1080p (1), Dune 1 (1), Dune 2 (1) = 6 cards.
	pageAll := QueryIndex(lib, idx, Query{SortBy: "name", SortOrder: "asc"}, QueryContext{})
	if pageAll.Total != 6 || pageAll.TotalFiles != 17 {
		t.Fatalf("total=%d totalFiles=%d, want 6 cards from 17 files", pageAll.Total, pageAll.TotalFiles)
	}

	// Cross-pagination check: paging 1 card at a time yields 6 distinct keys, never splitting a multi-CD movie.
	seenKeys := map[string]bool{}
	var epicCard, gapCard Card
	for start := 0; start < pageAll.Total; start++ {
		pg := QueryIndex(lib, idx, Query{SortBy: "name", SortOrder: "asc", Start: start, Limit: 1}, QueryContext{})
		if len(pg.Items) != 1 {
			t.Fatalf("page start=%d len=%d", start, len(pg.Items))
		}
		c := pg.Items[0]
		if seenKeys[c.Key] {
			t.Fatalf("duplicate key across pages: %s", c.Key)
		}
		seenKeys[c.Key] = true
		if c.Title == "Epic" {
			epicCard = c
		}
		if c.Title == "Gap" {
			gapCard = c
		}
	}
	if len(epicCard.Parts) != 10 || epicCard.Parts[0].Label != "CD1" || epicCard.Parts[1].Label != "CD2" || epicCard.Parts[9].Label != "CD10" {
		t.Fatalf("Epic CD1..CD10 order broken: %+v", epicCard.Parts)
	}
	if len(gapCard.Parts) != 3 || gapCard.Parts[0].Label != "CD1" || gapCard.Parts[1].Label != "CD3" || gapCard.Parts[2].Label != "CD4" {
		t.Fatalf("Gap missing-disc order broken: %+v", gapCard.Parts)
	}

	// Cross-disc resume & whole-movie watched semantics:
	// Case A: CD1 watched -> ResumePart advances to CD2 (index 1), card still NOT watched.
	ctxA := QueryContext{
		Watched: map[string]bool{store.MediaID(epicPaths[0]): true},
	}
	pgA := QueryIndex(lib, idx, Query{Search: "Epic"}, ctxA)
	if pgA.Total != 1 || pgA.Items[0].Watched || pgA.Items[0].ResumePart != 1 || pgA.Items[0].WatchedCount != 1 {
		t.Fatalf("Case A unexpected: %+v", pgA.Items)
	}
	// Case B: CD2 & CD3 both in progress -> most recently played (CD3, index 2) wins.
	ctxB := QueryContext{
		Watched:  map[string]bool{store.MediaID(epicPaths[0]): true},
		Progress: map[string]float64{store.MediaID(epicPaths[1]): 0.5, store.MediaID(epicPaths[2]): 0.25},
		PlayedAt: map[string]int64{store.MediaID(epicPaths[1]): 1000, store.MediaID(epicPaths[2]): 2000},
	}
	pgB := QueryIndex(lib, idx, Query{Search: "Epic"}, ctxB)
	if pgB.Items[0].Watched || pgB.Items[0].ResumePart != 2 {
		t.Fatalf("Case B expected ResumePart=2 (CD3), got %+v", pgB.Items[0])
	}
	// Case C: Only when ALL 10 discs are watched does whole-movie Watched become true.
	allWatched := map[string]bool{}
	for _, p := range epicPaths {
		allWatched[store.MediaID(p)] = true
	}
	pgC := QueryIndex(lib, idx, Query{Search: "Epic"}, QueryContext{Watched: allWatched})
	if !pgC.Items[0].Watched || pgC.Items[0].WatchedCount != 10 {
		t.Fatalf("Case C expected all watched, got %+v", pgC.Items[0])
	}
}

func TestAnimeSpecialsBonusExtrasAndEpisodeConflicts(t *testing.T) {
	root := t.TempDir()
	ep1 := filepath.Join(root, "Takagi", "Season 1", "Takagi.S01E01.mkv")
	ep12 := filepath.Join(root, "Takagi", "Season 1", "Takagi.S01E12.mkv")
	spec := filepath.Join(root, "Takagi", "Specials", "Takagi.S00E01.mkv")
	ova := filepath.Join(root, "Takagi", "Season 1", "[VCB-Studio] Takagi [OVA].mkv")
	spReal := filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [SP].mkv")
	bonuses := []string{
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [NCOP].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [NCED01].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [Menu07(OVA)].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [PV01(OVA)].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [Binaural Commentary EP01].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [Blu-ray & DVD Selling CM].mkv"),
		filepath.Join(root, "Takagi", "SPs", "[VCB-Studio] Takagi [IV].mkv"),
	}
	for _, p := range append([]string{ep1, ep12, spec, ova, spReal}, bonuses...) {
		mustWriteFile(t, p, "v")
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID:      "lib-anime",
		Name:    "Anime",
		Type:    store.LibraryTypeAnime,
		Folders: []string{root},
	})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}

	// Simulate source NFO conflict where OVA erroneously wrote S01E12 (same as ep12).
	ctx := QueryContext{
		Watched: map[string]bool{
			store.MediaID(ep1):  true,
			store.MediaID(ep12): true,
			store.MediaID(ova):  true,
		},
		MetaOf: func(k string) MetaSnapshot {
			if k == "local|"+ova {
				return MetaSnapshot{Found: true, Source: "nfo", Kind: "tv", Title: "Takagi", Season: 1, Episode: 12}
			}
			return MetaSnapshot{}
		},
	}

	page := QueryIndex(lib, idx, Query{}, ctx)
	if page.Total != 1 {
		t.Fatalf("expected 1 show card, got %d", page.Total)
	}
	card := page.Items[0]
	// Main episodes: ep1, ep12, ova (all 3 in Season 1 via NFO) -> watched=3/3 -> card.Watched=true
	// even though 7 bonus extras and 2 specials are unwatched!
	if card.EpisodeCount != 3 || !card.Watched || card.ExtraCount != len(bonuses) || card.SpecialCount != 2 {
		t.Fatalf("unexpected anime card counts: ep=%d watched=%v special=%d extra=%d", card.EpisodeCount, card.Watched, card.SpecialCount, card.ExtraCount)
	}

	detail, ok := BuildShowDetail(lib, idx, card.Key, ctx)
	if !ok {
		t.Fatal("BuildShowDetail failed")
	}
	if len(detail.Extras) != len(bonuses) {
		t.Fatalf("extras = %d, want %d", len(detail.Extras), len(bonuses))
	}
	if len(detail.Episodes) != 5 {
		t.Fatalf("episodes = %d, want 5 (3 main + 2 specials)", len(detail.Episodes))
	}
	if detail.ConflictCount != 1 {
		t.Fatalf("expected ConflictCount=1 for duplicate S01E12, got %d", detail.ConflictCount)
	}
	conflicted := 0
	foundS00 := false
	for _, e := range detail.Episodes {
		if e.Conflict {
			conflicted++
		}
		if e.Item.Path == spec && e.Season == 0 && e.Episode == 1 {
			foundS00 = true
		}
	}
	if conflicted != 2 || !foundS00 {
		t.Fatalf("conflicted=%d (want 2), foundS00=%v", conflicted, foundS00)
	}
}

func TestCancelScanPreservesIndexAndDoesNotOverwriteNewScan(t *testing.T) {
	root, acct := t.TempDir(), t.TempDir()
	mustWriteFile(t, filepath.Join(root, "Keep.mkv"), "v")
	lib := store.NormalizeLocalLibrary(store.LocalLibrary{ID: "lib-cancel", Name: "Test", Type: store.LibraryTypeMovie, Folders: []string{root}})

	mgr := NewManager(func() string { return acct }, nil, nil)
	if _, err := mgr.ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}
	if mgr.GetIndex(lib.ID) == nil || len(mgr.GetIndex(lib.ID).AllEntries()) != 1 {
		t.Fatalf("initial index missing")
	}

	// Start scan #1 blocked in progress callback, then supersede it with scan #2.
	block1, release1 := make(chan struct{}), make(chan struct{})
	firstBlocked := false
	var events []ScanStatus
	mgr2 := NewManager(func() string { return acct }, func(s ScanStatus) {
		events = append(events, s)
		if !firstBlocked && s.Running {
			firstBlocked = true
			close(block1)
			<-release1
		}
	}, nil)
	mgr2.StartScan(lib, false)
	<-block1
	// Supersede scan #1 with synchronous scan #2.
	done2 := make(chan error, 1)
	go func() {
		_, err := mgr2.ScanSync(context.Background(), lib, false)
		done2 <- err
	}()
	close(release1)
	if err := <-done2; err != nil {
		t.Fatalf("superseding scan failed: %v", err)
	}
	mgr2.CancelAll()
	st := mgr2.Status(lib)
	if st.Running || st.Phase != "done" || st.TotalItems != 1 {
		t.Fatalf("old cancelled scan overwrote newer scan status: %+v", st)
	}
}

func TestBonusFolderSkippedAndNeverSpawnsGhostShow(t *testing.T) {
	root := t.TempDir()
	mainPath := filepath.Join(root, "SteinsGate 2013", "SteinsGate 2013.mkv")
	bonus1 := filepath.Join(root, "SteinsGate 2013", "Bonus", "SteinsGate - Menu.mkv")
	bonus2 := filepath.Join(root, "SteinsGate 2013", "Bonus", "SteinsGate - PV.mkv")
	for _, p := range []string{mainPath, bonus1, bonus2} {
		mustWriteFile(t, p, "v")
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{ID: "lib-anime-bonus", Name: "Anime", Type: store.LibraryTypeAnime, Folders: []string{root}})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(idx.AllEntries()) != 1 {
		t.Fatalf("expected Bonus/ skipped on scan by default, got %d entries", len(idx.AllEntries()))
	}

	// Legacy v3 snapshot containing already-indexed Bonus/ entries must also hide them
	// when IncludeExtra is false so Bonus/ never spawns a duplicate ghost show card.
	legacyIdx := &Index{
		Version:   IndexVersion,
		LibraryID: lib.ID,
		Roots: map[string]RootSnapshot{
			pathKey(root): {
				Root: root,
				Entries: []Entry{
					{ID: "m1", Root: root, RelDir: "/SteinsGate 2013", Path: mainPath, Name: "SteinsGate 2013.mkv", ShowDir: "/SteinsGate 2013", ShowName: "SteinsGate 2013"},
					{ID: "b1", Root: root, RelDir: "/SteinsGate 2013/Bonus", Path: bonus1, Name: "SteinsGate - Menu.mkv", ShowDir: "/SteinsGate 2013/Bonus", ShowName: "Bonus"},
					{ID: "b2", Root: root, RelDir: "/SteinsGate 2013/Bonus", Path: bonus2, Name: "SteinsGate - PV.mkv", ShowDir: "/SteinsGate 2013/Bonus", ShowName: "Bonus"},
				},
			},
		},
	}
	page := QueryIndex(lib, legacyIdx, Query{}, QueryContext{})
	if page.Total != 1 || page.TotalFiles != 1 {
		t.Fatalf("expected legacy Bonus/ hidden without spawning ghost card, got cards=%d files=%d", page.Total, page.TotalFiles)
	}

	// If an anime theatrical film is explicitly matched as kind="movie" (e.g. via Fix Match),
	// it must render as a standalone movie card rather than a 1-episode TV show wrapper.
	moviePage := QueryIndex(lib, legacyIdx, Query{}, QueryContext{
		ShowScrapedTitle: true,
		MetaOf: func(key string) MetaSnapshot {
			if key == "local|"+mainPath {
				return MetaSnapshot{Found: true, Source: "bangumi", Kind: "movie", Title: "命运石之门 负荷领域的既视感", Year: 2013}
			}
			return MetaSnapshot{}
		},
	})
	if moviePage.Total != 1 || moviePage.Items[0].Kind != "movie" || moviePage.Items[0].Title != "命运石之门 负荷领域的既视感" {
		t.Fatalf("expected anime movie matched as kind=movie to render as standalone movie card, got %+v", moviePage.Items)
	}
}

func TestMixedLibraryGroupsTvshowNfoFolderWithoutEpisodeNumbers(t *testing.T) {
	root := t.TempDir()
	showDir := filepath.Join(root, "Evangelion Death and Rebirth")
	epA := filepath.Join(showDir, "Death.mkv")
	epB := filepath.Join(showDir, "Rebirth.mkv")
	tvNfo := filepath.Join(showDir, "tvshow.nfo")
	movieA := filepath.Join(root, "Movies", "Inception.2010.mkv")
	movieB := filepath.Join(root, "Movies", "Interstellar.2014.mkv")
	for _, p := range []string{epA, epB, movieA, movieB} {
		mustWriteFile(t, p, "v")
	}
	mustWriteFile(t, tvNfo, "<tvshow><title>新世纪福音战士剧场版：死与新生</title><year>1997</year></tvshow>")

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{ID: "lib-mixed", Name: "混合", Type: store.LibraryTypeMixed, Folders: []string{root}})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	page := QueryIndex(lib, idx, Query{}, QueryContext{
		ShowScrapedTitle: true,
		MetaOf: func(key string) MetaSnapshot {
			if key == "local|"+epA || key == "local|"+epB {
				return MetaSnapshot{Found: true, Source: "nfo", Kind: "tv", Title: "新世纪福音战士剧场版：死与新生", Year: 1997, WorkKey: "nfo|新世纪福音战士剧场版：死与新生|1997"}
			}
			return MetaSnapshot{}
		},
	})
	// Should produce 3 cards: 1 merged show card (2 episodes) + 2 standalone movie cards.
	if page.Total != 3 {
		t.Fatalf("expected 3 cards (1 merged tvshow.nfo show + 2 movies), got %d: %+v", page.Total, page.Items)
	}
	showCards, movieCards := 0, 0
	for _, c := range page.Items {
		if c.Kind == "show" {
			showCards++
			if c.EpisodeCount != 2 {
				t.Fatalf("expected merged show with 2 episodes, got %+v", c)
			}
		} else {
			movieCards++
		}
	}
	if showCards != 1 || movieCards != 2 {
		t.Fatalf("showCards=%d movieCards=%d, want 1 and 2", showCards, movieCards)
	}
}

func TestActorFacetFilterAndSearch(t *testing.T) {
	root := t.TempDir()
	// Movie 1 is a 2-CD movie starring Alice & Bob (must count each actor ONCE, not per disc).
	m1cd1 := filepath.Join(root, "M1", "M1-CD1.strm")
	m1cd2 := filepath.Join(root, "M1", "M1-CD2.strm")
	// Movie 2 stars Alice only.
	m2 := filepath.Join(root, "M2", "M2.strm")
	// Movie 3 stars Carol only.
	m3 := filepath.Join(root, "M3", "M3.strm")
	for _, p := range []string{m1cd1, m1cd2, m2, m3} {
		mustWriteFile(t, p, "https://example.invalid/v.mp4")
	}

	lib := store.NormalizeLocalLibrary(store.LocalLibrary{ID: "lib-actors", Name: "Movies", Type: store.LibraryTypeMovie, Folders: []string{root}})
	idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	ctx := QueryContext{
		ShowScrapedTitle: true,
		MetaOf: func(key string) MetaSnapshot {
			switch key {
			case "local|" + m1cd1, "local|" + m1cd2:
				return MetaSnapshot{Found: true, Source: "nfo", Title: "Movie One", Actors: []string{"Alice", "Bob"}}
			case "local|" + m2:
				return MetaSnapshot{Found: true, Source: "nfo", Title: "Movie Two", Actors: []string{"Alice"}}
			case "local|" + m3:
				return MetaSnapshot{Found: true, Source: "nfo", Title: "Movie Three", Actors: []string{"Carol"}}
			}
			return MetaSnapshot{}
		},
	}

	all := QueryIndex(lib, idx, Query{}, ctx)
	if all.Total != 3 || len(all.Facets.Actors) != 3 {
		t.Fatalf("unexpected total=%d actors=%+v", all.Total, all.Facets.Actors)
	}
	// Sorted by film count desc: Alice (2), then Bob (1), Carol (1).
	if all.Facets.Actors[0].Name != "Alice" || all.Facets.Actors[0].Count != 2 {
		t.Fatalf("expected Alice (2) first, got %+v", all.Facets.Actors)
	}

	byActor := QueryIndex(lib, idx, Query{Actor: "Alice"}, ctx)
	if byActor.Total != 2 {
		t.Fatalf("expected 2 films for Alice, got %d", byActor.Total)
	}

	bySearch := QueryIndex(lib, idx, Query{Search: "carol"}, ctx)
	if bySearch.Total != 1 || bySearch.Items[0].Title != "Movie Three" {
		t.Fatalf("expected actor search to match Movie Three, got %+v", bySearch.Items)
	}
}

func TestActorUnion(t *testing.T) {
	for _, kind := range []string{"movie", "tv"} {
		t.Run(kind, func(t *testing.T) {
			root := t.TempDir()
			names := []string{"Film-CD1.strm", "Film-CD2.strm"}
			if kind == "tv" {
				names = []string{"Show.S01E01.mkv", "Show.S01E02.mkv"}
			}
			for _, n := range names {
				mustWriteFile(t, filepath.Join(root, "Example", n), "sample")
			}
			lib := store.NormalizeLocalLibrary(store.LocalLibrary{ID: "cast", Type: kind, Folders: []string{root}})
			idx, _, err := ScanLibrary(context.Background(), lib, nil, nil)
			if err != nil {
				t.Fatal(err)
			}
			ctx := QueryContext{MetaOf: func(key string) MetaSnapshot {
				a := []string{"Alice"}
				if strings.HasSuffix(key, names[1]) {
					a = append(a, "Bob")
				}
				return MetaSnapshot{Found: true, Kind: kind, Source: "nfo", Title: "Example", WorkKey: "example", Actors: a}
			}}
			all := QueryIndex(lib, idx, Query{}, ctx)
			if all.Total != 1 {
				t.Fatal("expected one grouped card", all.Total)
			}
			for _, q := range []Query{{Actor: "Bob"}, {Search: "Bob"}} {
				if QueryIndex(lib, idx, q, ctx).Total != 1 {
					t.Errorf("second file cast missing for filter=%q search=%q, facets=%v", q.Actor, q.Search, all.Facets.Actors)
				}
			}
		})
	}
}
