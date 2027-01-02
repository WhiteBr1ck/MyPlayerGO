package service

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/library"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestServiceZeroLibraryNoAllocationAndSkip(t *testing.T) {
	a := newLibraryTestAPI(t)
	if st := a.LocalLibraryScanStatus(); len(st) != 0 {
		t.Fatalf("expected empty scan statuses, got %d", len(st))
	}
	a.LocalLibraryScanDue()
	home := a.LocalLibraryHome(24)
	if len(home.Libraries) != 0 || len(home.Hero) != 0 {
		t.Fatalf("expected empty home payload, got %+v", home)
	}
	if a.libs != nil {
		t.Fatalf("zero-library account must not allocate library.Manager")
	}
	if a.libCache != nil {
		t.Fatalf("zero-library account must not allocate QueryCache")
	}
}

func TestServiceAutoScanSingleConcurrencyPoliciesAndManualPriority(t *testing.T) {
	a := newLibraryTestAPI(t)
	now := time.Date(2027, 1, 1, 12, 0, 0, 0, time.UTC)
	a.libNow = func() time.Time { return now }

	dirs := make([]string, 4)
	for i := range dirs {
		dirs[i] = t.TempDir()
		_ = os.WriteFile(filepath.Join(dirs[i], fmt.Sprintf("Film-%d.strm", i)), []byte("https://example.invalid/f"), 0o644)
	}

	_ = a.store.Update(func(st *store.State) {
		st.Libraries = []store.LocalLibrary{
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID: "lib-start-1", Name: "Start1", Type: store.LibraryTypeMovie, Folders: []string{dirs[0]},
				Scan: store.LibraryScanPolicy{Rescan: "start"}, Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeOff},
			}),
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID: "lib-start-2", Name: "Start2", Type: store.LibraryTypeMovie, Folders: []string{dirs[1]},
				Scan: store.LibraryScanPolicy{Rescan: "start"}, Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeOff},
			}),
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID: "lib-manual", Name: "Manual", Type: store.LibraryTypeMovie, Folders: []string{dirs[2]},
				Scan: store.LibraryScanPolicy{Rescan: "manual"}, Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeOff},
			}),
			store.NormalizeLocalLibrary(store.LocalLibrary{
				ID: "lib-12h", Name: "12h", Type: store.LibraryTypeMovie, Folders: []string{dirs[3]},
				Scan: store.LibraryScanPolicy{Rescan: "12h"}, Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeOff},
			}),
		}
	})

	// Seed lib-12h as freshly scanned 1 hour ago (should NOT be due yet).
	lib12h, _ := a.libraryByID("lib-12h")
	if _, err := a.libraries().ScanSync(context.Background(), lib12h, false); err != nil {
		t.Fatal(err)
	}
	if idx := a.libraries().GetIndex("lib-12h"); idx != nil {
		now = time.UnixMilli(idx.ScannedAt).Add(1 * time.Hour)
	}

	// Suppress lib-start-2 via cancel before calling LocalLibraryScanDue -> must NOT auto-scan lib-start-2.
	a.LocalLibraryScanCancel("lib-start-2")

	// Trigger duplicate LocalLibraryScanDue calls rapidly.
	a.LocalLibraryScanDue()
	a.LocalLibraryScanDue()
	a.libAutoWG.Wait()

	if a.libraries().GetIndex("lib-start-1") == nil {
		t.Fatalf("expected lib-start-1 auto-scanned")
	}
	if a.libraries().GetIndex("lib-start-2") != nil {
		t.Fatalf("canceled lib-start-2 must not be auto-scanned by LocalLibraryScanDue")
	}
	if a.libraries().GetIndex("lib-manual") != nil {
		t.Fatalf("manual policy library must not be auto-scanned")
	}

	// Duplicate LocalLibraryScanDue in the same session must NOT re-scan lib-start-1.
	_, genBefore := a.libraries().IndexGeneration("lib-start-1")
	a.LocalLibraryScanDue()
	a.libAutoWG.Wait()
	_, genAfter := a.libraries().IndexGeneration("lib-start-1")
	if genAfter != genBefore {
		t.Fatalf("expected start-policy lib deduplicated within session (gen %d -> %d)", genBefore, genAfter)
	}

	// Advance clock by 13 hours -> lib-12h becomes due!
	_, gen12Before := a.libraries().IndexGeneration("lib-12h")
	now = now.Add(13 * time.Hour)
	a.LocalLibraryScanDue()
	a.libAutoWG.Wait()
	_, gen12After := a.libraries().IndexGeneration("lib-12h")
	if gen12After <= gen12Before {
		t.Fatalf("expected 12h library to auto-scan after 13h elapsed (gen %d -> %d)", gen12Before, gen12After)
	}

	// Manual scan on previously canceled lib-start-2 must succeed immediately!
	if err := a.LocalLibraryScan("lib-start-2", false); err != nil {
		t.Fatal(err)
	}
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if a.libraries().GetIndex("lib-start-2") != nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	if a.libraries().GetIndex("lib-start-2") == nil {
		t.Fatalf("manual scan on lib-start-2 did not complete")
	}
}

func TestServiceSetPhaseForRunStaleGuard(t *testing.T) {
	a := newLibraryTestAPI(t)
	root := t.TempDir()
	_ = os.WriteFile(filepath.Join(root, "One.strm"), []byte("https://example.invalid/1"), 0o644)
	lib := store.NormalizeLocalLibrary(store.LocalLibrary{
		ID: "lib-phase", Name: "Phase", Type: store.LibraryTypeMovie, Folders: []string{root},
		Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeOff},
	})
	mgr := a.libraries()
	res, err := mgr.ScanSync(context.Background(), lib, false)
	if err != nil {
		t.Fatal(err)
	}
	// Stale runID (runID-1 or runID+99) must NOT overwrite "done" back to "local-meta" / running=true!
	mgr.SetPhaseForRun(res.AccountDir, lib.ID, res.RunID+99, "local-meta", true)
	st := mgr.Status(lib)
	if st.Running || st.Phase != "done" {
		t.Fatalf("stale runID overwrote status: %+v", st)
	}
	// Wrong AccountDir must NOT overwrite status!
	mgr.SetPhaseForRun("/wrong/account/libraries", lib.ID, res.RunID, "local-meta", true)
	st = mgr.Status(lib)
	if st.Running || st.Phase != "done" {
		t.Fatalf("wrong accountDir overwrote status: %+v", st)
	}
}

func TestServiceWarmLocalArtRestartableAndCancelNoDeadlock(t *testing.T) {
	a := newLibraryTestAPI(t)
	root := t.TempDir()
	for i := 0; i < 40; i++ {
		sub := filepath.Join(root, fmt.Sprintf("VR-%03d", i))
		_ = os.MkdirAll(sub, 0o755)
		_ = os.WriteFile(filepath.Join(sub, fmt.Sprintf("VR-%03d.strm", i)), []byte("https://example.invalid/v"), 0o644)
		_ = os.WriteFile(filepath.Join(sub, "poster.jpg"), []byte("\xff\xd8\xff\xe0img"), 0o644)
	}
	lib, err := a.LocalLibrarySave(store.LocalLibrary{
		ID: "lib-warm", Name: "Warm", Type: store.LibraryTypeVR, Folders: []string{root},
		Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}

	// Simulate restart: clear partial map & trigger warm, then immediately cancel mid-flight
	// to prove stopLocalArtWarm never deadlocks on a full channel AND resets libWarmCtx!
	a.meta().sc.ClearPartial()
	a.stopLocalArtWarm() // resets libWarmCtx = nil and clears libWarmed

	// Trigger warm via LocalLibraryQuery (non-blocking) and cancel immediately.
	if _, err := a.LocalLibraryQuery(lib.ID, library.Query{Limit: 10}); err != nil {
		t.Fatal(err)
	}
	done := make(chan struct{})
	go func() {
		a.stopLocalArtWarm()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatalf("stopLocalArtWarm deadlocked on cancellation")
	}

	// Now query AGAIN after stopLocalArtWarm() — previously this failed forever because libWarmCtx stayed canceled!
	a.meta().sc.ClearPartial()
	if _, err := a.LocalLibraryQuery(lib.ID, library.Query{Limit: 10}); err != nil {
		t.Fatal(err)
	}
	a.libWarmWG.Wait()
	page, err := a.LocalLibraryQuery(lib.ID, library.Query{Limit: 40})
	if err != nil {
		t.Fatal(err)
	}
	withPoster := 0
	for _, c := range page.Items {
		if c.PosterURL != "" {
			withPoster++
		}
	}
	if withPoster != 40 {
		t.Fatalf("expected warmLocalArt to recover after stopLocalArtWarm and hydrate all 40 posters, got %d", withPoster)
	}
}

func TestServiceQueryCacheEndToEndInvalidationAndAccountSwitch(t *testing.T) {
	a := newLibraryTestAPI(t)
	root := t.TempDir()
	for i := 0; i < 6; i++ {
		p := filepath.Join(root, fmt.Sprintf("Movie-%02d.strm", i))
		_ = os.WriteFile(p, []byte("https://example.invalid/m"), 0o644)
		_ = os.WriteFile(filepath.Join(root, fmt.Sprintf("Movie-%02d.nfo", i)),
			[]byte(fmt.Sprintf(`<movie><title>Film %02d</title><year>%d</year></movie>`, i, 2020+i)), 0o644)
	}
	lib, err := a.LocalLibrarySave(store.LocalLibrary{
		Name: "CacheTest", Type: store.LibraryTypeMovie, Folders: []string{root},
		ShowOnHome: true, Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), lib, false); err != nil {
		t.Fatal(err)
	}

	// Reset stats and query 3 consecutive pages -> must build snapshot once and sort once.
	a.libraryCache().ResetStats()
	for p := 0; p < 3; p++ {
		pg, err := a.LocalLibraryQuery(lib.ID, library.Query{SortBy: "year", SortOrder: "desc", Start: p * 2, Limit: 2})
		if err != nil || len(pg.Items) != 2 {
			t.Fatalf("page %d error=%v items=%d", p, err, len(pg.Items))
		}
	}
	// LocalLibraryHome reuses the same snapshot!
	_ = a.LocalLibraryHome(6)
	st := a.libraryCache().Stats()
	if st.SnapshotBuilds != 1 || st.SortBuilds != 2 { // 1 for year desc, 1 for Home's added desc
		t.Fatalf("expected 1 snapshot build across 3 pages + Home, got %+v", st)
	}

	// 1) Mark first movie watched -> must immediately invalidate & reflect Watched=true.
	p0, _ := a.LocalLibraryQuery(lib.ID, library.Query{SortBy: "year", SortOrder: "desc", Limit: 6})
	first := p0.Items[0]
	if first.Watched || first.Item == nil {
		t.Fatalf("expected first movie initially unwatched")
	}
	_ = a.store.Update(func(s *store.State) { s.Watched = append(s.Watched, first.Item.ID) })
	pWatched, _ := a.LocalLibraryQuery(lib.ID, library.Query{Filter: "played", Limit: 6})
	if pWatched.Total != 1 || pWatched.Items[0].Key != first.Key {
		t.Fatalf("expected watched mutation to invalidate cache, got total=%d", pWatched.Total)
	}

	// 2) Favorite mutation -> immediately reflected.
	_ = a.store.Update(func(s *store.State) { s.FavoriteIDs = append(s.FavoriteIDs, first.Item.ID) })
	pFav, _ := a.LocalLibraryQuery(lib.ID, library.Query{Filter: "favorite", Limit: 6})
	if pFav.Total != 1 {
		t.Fatalf("expected favorite mutation to invalidate cache, got total=%d", pFav.Total)
	}

	// 3) Playback history progress -> immediately reflected in resumable filter.
	second := p0.Items[1]
	a.store.UpsertHistory(store.HistoryEntry{
		MediaID: second.Item.ID, Path: second.Item.Path, DurationSec: 3600, PositionSec: 1200, PlayedAt: time.Now().UnixMilli(),
	})
	pRes, _ := a.LocalLibraryQuery(lib.ID, library.Query{Filter: "resumable", Limit: 6})
	if pRes.Total != 1 || pRes.Items[0].Key != second.Key {
		t.Fatalf("expected history progress to invalidate cache, got total=%d", pRes.Total)
	}

	// 4) Manual custom match -> immediately reflected!
	if _, err := a.MetaSaveCustom("local|"+first.Item.Path, scrape.Custom{Title: "Manually Renamed Film", Year: 2029, Kind: "movie"}); err != nil {
		t.Fatal(err)
	}
	pRenamed, _ := a.LocalLibraryQuery(lib.ID, library.Query{Search: "Manually Renamed", Limit: 6})
	if pRenamed.Total != 1 || pRenamed.Items[0].Title != "Manually Renamed Film" {
		t.Fatalf("expected manual match to invalidate cache, got total=%d", pRenamed.Total)
	}

	// 5) MetaCancel -> immediately reflects cleared/blocked metadata!
	if err := a.MetaCancel("local|" + first.Item.Path); err != nil {
		t.Fatal(err)
	}
	pCleared, _ := a.LocalLibraryQuery(lib.ID, library.Query{Search: "Manually Renamed", Limit: 6})
	if pCleared.Total != 0 {
		t.Fatalf("expected MetaCancel to invalidate cache, got total=%d", pCleared.Total)
	}

	// 6) ShowScrapedTitle toggle -> immediately reflected!
	_ = a.store.Update(func(s *store.State) { s.Settings.ShowScrapedTitle = false })
	pRaw, _ := a.LocalLibraryQuery(lib.ID, library.Query{SortBy: "year", SortOrder: "desc", Limit: 6})
	if pRaw.Items[0].Title == "Film 05" {
		t.Fatalf("expected ShowScrapedTitle=false to invalidate cache and show file title, got %q", pRaw.Items[0].Title)
	}
	_ = a.store.Update(func(s *store.State) { s.Settings.ShowScrapedTitle = true })

	// 7) GatewayBase change -> immediately invalidates cached poster URLs!
	origGW := a.gateway.BaseURL
	_ = os.WriteFile(filepath.Join(root, "Movie-04-poster.jpg"), []byte("\xff\xd8\xff\xe0img"), 0o644)
	if _, err := a.libraries().ScanSync(context.Background(), lib, true); err != nil {
		t.Fatal(err)
	}
	pGW1, _ := a.LocalLibraryQuery(lib.ID, library.Query{Search: "Film 04", Limit: 6})
	if pGW1.Total != 1 || pGW1.Items[0].PosterURL == "" {
		t.Fatalf("expected poster URL under initial gateway, got %+v", pGW1.Items)
	}
	a.gateway.BaseURL = "http://127.0.0.1:54321"
	pGW2, _ := a.LocalLibraryQuery(lib.ID, library.Query{Search: "Film 04", Limit: 6})
	a.gateway.BaseURL = origGW
	if pGW2.Items[0].PosterURL == pGW1.Items[0].PosterURL {
		t.Fatalf("expected GatewayBase change to invalidate cache and refresh artwork URL, got %q", pGW2.Items[0].PosterURL)
	}

	// 8) StopLocalLibraries (account switch / quit path) clears cache cleanly.
	a.StopLocalLibraries()
	a.libraryCache().ResetStats()
	_, _ = a.LocalLibraryQuery(lib.ID, library.Query{Limit: 6})
	if a.libraryCache().Stats().SnapshotBuilds != 1 {
		t.Fatalf("expected cache rebuild after StopLocalLibraries, got %+v", a.libraryCache().Stats())
	}
}

func TestServiceAccountSwitchSameLibraryIDIsolation(t *testing.T) {
	a := newLibraryTestAPI(t)
	_ = a.store.Update(func(s *store.State) {
		s.Settings.AccountEnabled = true
		s.Profiles[0].Name = "AcctA"
	})
	acctA := a.store.ActiveAccountID()
	dirA := t.TempDir()
	dirB := t.TempDir()
	_ = os.WriteFile(filepath.Join(dirA, "Alpha.2021.strm"), []byte("https://example.invalid/a"), 0o644)
	_ = os.WriteFile(filepath.Join(dirA, "Alpha.2021.nfo"), []byte(`<movie><title>AccountA Movie</title><year>2021</year></movie>`), 0o644)
	_ = os.WriteFile(filepath.Join(dirB, "Beta.2022.strm"), []byte("https://example.invalid/b"), 0o644)
	_ = os.WriteFile(filepath.Join(dirB, "Beta.2022.nfo"), []byte(`<movie><title>AccountB Movie</title><year>2022</year></movie>`), 0o644)

	const sharedLibID = "lib-same-id"
	libA, err := a.LocalLibrarySave(store.LocalLibrary{
		ID: sharedLibID, Name: "MoviesA", Type: store.LibraryTypeMovie, Folders: []string{dirA},
		Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), libA, false); err != nil {
		t.Fatal(err)
	}
	pgA, err := a.LocalLibraryQuery(sharedLibID, library.Query{Limit: 10})
	if err != nil || pgA.Total != 1 || pgA.Items[0].Title != "AccountA Movie" {
		t.Fatalf("Account A query failed: err=%v items=%+v", err, pgA.Items)
	}

	// Create and switch to Account B; configure a DIFFERENT folder under the SAME library ID!
	stB, err := a.AccountCreate(store.LocalProfile{Name: "AcctB"}, false)
	if err != nil {
		t.Fatal(err)
	}
	acctB := stB.ActiveProfileID
	if acctB == acctA {
		t.Fatalf("expected switched to new account")
	}
	libB, err := a.LocalLibrarySave(store.LocalLibrary{
		ID: sharedLibID, Name: "MoviesB", Type: store.LibraryTypeMovie, Folders: []string{dirB},
		Scrape: store.LibraryScrapePolicy{Mode: store.ScrapeModeLocalOnly, SaveNfo: store.SaveNfoOff},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := a.libraries().ScanSync(context.Background(), libB, false); err != nil {
		t.Fatal(err)
	}
	pgB, err := a.LocalLibraryQuery(sharedLibID, library.Query{Limit: 10})
	if err != nil || pgB.Total != 1 || pgB.Items[0].Title != "AccountB Movie" {
		t.Fatalf("Account B query leaked Account A data: err=%v items=%+v", err, pgB.Items)
	}

	// Switch back to Account A -> must cleanly restore Account A's index without stale B cache!
	if _, err := a.AccountSwitch(acctA); err != nil {
		t.Fatal(err)
	}
	pgA2, err := a.LocalLibraryQuery(sharedLibID, library.Query{Limit: 10})
	if err != nil || pgA2.Total != 1 || pgA2.Items[0].Title != "AccountA Movie" {
		t.Fatalf("Account A query after switching back failed: err=%v items=%+v", err, pgA2.Items)
	}
}
