package service

import (
	"context"
	"errors"
	"path"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/library"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

var (
	// LibraryScanEvent broadcasts live per-library scan progress.
	LibraryScanEvent = mygo.NewEvent[library.ScanStatus]("myplayergo:library-scan")
	// LibraryUpdatedEvent tells views to refresh when a library's index or local metadata changes.
	LibraryUpdatedEvent = mygo.NewEvent[string]("myplayergo:library-updated")
)

const (
	localMetaIngestWorkers = 6
	localArtWarmWorkers    = 2
)

func (a *AppAPI) libraryClock() time.Time {
	if a.libNow != nil {
		return a.libNow()
	}
	return time.Now()
}

func (a *AppAPI) libraryCache() *library.QueryCache {
	a.libCacheMu.Lock()
	defer a.libCacheMu.Unlock()
	if a.libCache == nil {
		a.libCache = library.NewQueryCache()
	}
	return a.libCache
}

func (a *AppAPI) invalidateLibraryCache(libID string) {
	a.libCacheMu.Lock()
	c := a.libCache
	a.libCacheMu.Unlock()
	if c != nil {
		c.Invalidate(filepath.Join(a.store.AccountDir(), "libraries"), libID)
	}
}

func (a *AppAPI) libraries() *library.Manager {
	a.libsOnce.Do(func() {
		a.libs = library.NewManager(
			a.store.AccountDir,
			func(st library.ScanStatus) {
				LibraryScanEvent.Broadcast(st)
			},
			func(ctx context.Context, lib store.LocalLibrary, res library.ScanResult) {
				if res.AccountDir != "" && filepath.Join(a.store.AccountDir(), "libraries") != res.AccountDir {
					return
				}
				LibraryUpdatedEvent.Broadcast(lib.ID)
				a.onLibraryScanDone(ctx, lib, res)
			},
		)
	})
	return a.libs
}

func (a *AppAPI) libraryByID(id string) (store.LocalLibrary, bool) {
	for _, lib := range a.store.Snapshot().Libraries {
		if lib.ID == id {
			return lib, true
		}
	}
	return store.LocalLibrary{}, false
}

// libraryForLocalPath finds the LocalLibrary whose configured root folder is
// the longest prefix containing p.
func (a *AppAPI) libraryForLocalPath(p string) (store.LocalLibrary, bool) {
	if p == "" {
		return store.LocalLibrary{}, false
	}
	var best store.LocalLibrary
	bestLen := -1
	for _, lib := range a.store.Snapshot().Libraries {
		for _, root := range lib.Folders {
			if root == "" || !localPathHere(root) {
				continue
			}
			if store.Within(p, root) && len(root) > bestLen {
				best = lib
				bestLen = len(root)
			}
		}
	}
	return best, bestLen >= 0
}

func (a *AppAPI) libraryForMetaKey(key string) (store.LocalLibrary, bool) {
	id, p, ok := strings.Cut(key, "|")
	if !ok || id != "local" || p == "" {
		return store.LocalLibrary{}, false
	}
	return a.libraryForLocalPath(p)
}

// notifyLibraryMetaChanged schedules a debounced LibraryUpdatedEvent for the
// local library owning key (used after manual match edits or online scrapes).
func (a *AppAPI) notifyLibraryMetaChanged(key string) {
	lib, ok := a.libraryForMetaKey(key)
	if !ok {
		return
	}
	libID := lib.ID
	acctDir := a.store.AccountDir()
	a.libMetaNotifyMu.Lock()
	defer a.libMetaNotifyMu.Unlock()
	if a.libMetaTimers == nil {
		a.libMetaTimers = map[string]*time.Timer{}
	}
	if t, exists := a.libMetaTimers[libID]; exists {
		t.Reset(300 * time.Millisecond)
		return
	}
	a.libMetaTimers[libID] = time.AfterFunc(300*time.Millisecond, func() {
		a.libMetaNotifyMu.Lock()
		delete(a.libMetaTimers, libID)
		a.libMetaNotifyMu.Unlock()
		if a.store.AccountDir() != acctDir {
			return
		}
		LibraryUpdatedEvent.Broadcast(libID)
	})
}

func (a *AppAPI) stopMetaNotifyTimers(libID string) {
	a.libMetaNotifyMu.Lock()
	defer a.libMetaNotifyMu.Unlock()
	if libID != "" {
		if t, ok := a.libMetaTimers[libID]; ok {
			t.Stop()
			delete(a.libMetaTimers, libID)
		}
		return
	}
	for id, t := range a.libMetaTimers {
		t.Stop()
		delete(a.libMetaTimers, id)
	}
}

func (a *AppAPI) librarySaveNfo(localPath string) string {
	lib, ok := a.libraryForLocalPath(localPath)
	if !ok {
		return store.SaveNfoInherit
	}
	return lib.Scrape.SaveNfo
}

// scrapePolicyForKey maps a file's owning LocalLibrary into a scrape.Policy.
func (a *AppAPI) scrapePolicyForKey(key string) scrape.Policy {
	lib, ok := a.libraryForMetaKey(key)
	if !ok {
		return scrape.Policy{}
	}
	pol := scrape.Policy{
		Mode:       lib.Scrape.Mode,
		NFOOnline:  lib.Scrape.NFOOnline,
		Providers:  lib.Scrape.Providers,
		OwnSources: lib.Scrape.OwnSources,
		Language:   lib.Scrape.Language,
	}
	switch lib.Type {
	case store.LibraryTypeMovie:
		pol.ForceKind = "movie"
	case store.LibraryTypeTV:
		pol.ForceKind = "tv"
	case store.LibraryTypeAnime:
		pol.ForceKind = "tv"
		pol.PreferAnime = true
	case store.LibraryTypeVR:
		// VR libraries should not fall back to mainstream TMDB/Bangumi unless
		// the user explicitly configured providers for the library.
		if len(pol.Providers) == 0 && (pol.Mode == store.ScrapeModeLocalFirst || pol.Mode == store.ScrapeModeOnline) && len(pol.OwnSources) > 0 {
			pol.RestrictProviders = true
		}
	}
	return pol
}

// LocalLibrarySave creates or updates a local media library and triggers a scan.
func (a *AppAPI) LocalLibrarySave(lib store.LocalLibrary) (store.LocalLibrary, error) {
	for i := range lib.Folders {
		lib.Folders[i] = expandUserPath(lib.Folders[i])
	}
	lib = store.NormalizeLocalLibrary(lib)
	if lib.Name == "" {
		return store.LocalLibrary{}, errors.New(i18n.T("svc.err.libraryNameRequired"))
	}
	isNew := lib.ID == ""
	if isNew {
		lib.ID = "lib-" + strconv.FormatInt(time.Now().UnixMilli(), 36)
		if lib.CreatedAt == 0 {
			lib.CreatedAt = time.Now().UnixMilli()
		}
	}
	var prev store.LocalLibrary
	var hadPrev bool
	err := a.store.Update(func(st *store.State) {
		for i := range st.Libraries {
			if st.Libraries[i].ID == lib.ID {
				prev, hadPrev = st.Libraries[i], true
				if lib.CreatedAt == 0 {
					lib.CreatedAt = prev.CreatedAt
				}
				st.Libraries[i] = lib
				return
			}
		}
		if lib.CreatedAt == 0 {
			lib.CreatedAt = time.Now().UnixMilli()
		}
		st.Libraries = append(st.Libraries, lib)
	})
	if err != nil {
		return store.LocalLibrary{}, err
	}
	if hadPrev && (prev.Scrape.Mode != lib.Scrape.Mode || prev.Type != lib.Type || !slices.Equal(prev.Scrape.Providers, lib.Scrape.Providers) || !slices.Equal(prev.Scrape.OwnSources, lib.Scrape.OwnSources)) {
		if ms := metaLoaded(); ms != nil {
			_, _ = ms.store.ClearFailures()
		}
	}
	a.invalidateLibraryCache(lib.ID)
	if len(lib.Folders) > 0 {
		a.suppressAutoScan(lib.ID)
		a.libraries().StartScan(lib, false)
	}
	return lib, nil
}

// LocalLibraryDelete removes a local media library and its cached index.
func (a *AppAPI) LocalLibraryDelete(id string) error {
	a.suppressAutoScan(id)
	a.stopMetaNotifyTimers(id)
	err := a.store.Update(func(st *store.State) {
		st.Libraries = slices.DeleteFunc(slices.Clone(st.Libraries), func(l store.LocalLibrary) bool {
			return l.ID == id
		})
		st.SidebarOrder = slices.DeleteFunc(slices.Clone(st.SidebarOrder), func(k string) bool {
			return k == "library:"+id
		})
	})
	if err == nil {
		if a.libs != nil {
			a.libraries().Delete(id)
		}
		a.libWarmMu.Lock()
		delete(a.libWarmed, id)
		delete(a.libWarmActive, id)
		a.libWarmMu.Unlock()
		a.invalidateLibraryCache(id)
	}
	return err
}

// LocalLibraryScan starts an asynchronous manual scan for one local library.
// Manual scans take priority over queued auto-scans and suppress duplicate
// deferred auto-scans for the same library in the current session.
func (a *AppAPI) LocalLibraryScan(id string, full bool) error {
	lib, ok := a.libraryByID(id)
	if !ok {
		return errors.New(i18n.T("svc.err.libraryNotFound"))
	}
	a.suppressAutoScan(id)
	a.libraries().StartScan(lib, full)
	return nil
}

// LocalLibraryScanCancel cancels an active scan on a local library and
// suppresses deferred auto-scan timers from re-launching it.
func (a *AppAPI) LocalLibraryScanCancel(id string) {
	a.suppressAutoScan(id)
	if a.libs != nil {
		a.libraries().Cancel(id)
	}
}

// LocalLibraryScanStatus returns the current/last scan status for all visible libraries.
func (a *AppAPI) LocalLibraryScanStatus() []library.ScanStatus {
	libs := visibleLibraries(a.store.Snapshot())
	if len(libs) == 0 {
		return []library.ScanStatus{}
	}
	return a.libraries().AllStatuses(libs)
}

func (a *AppAPI) ensureAutoScopeLocked() string {
	acctDir := a.store.AccountDir()
	if a.libAutoAcctDir != acctDir {
		if a.libAutoActStop != nil {
			a.libAutoActStop()
			a.libAutoActStop = nil
		}
		if a.libAutoCancel != nil {
			a.libAutoCancel()
			a.libAutoCancel = nil
		}
		a.libAutoCtx = nil
		a.libAutoAcctDir = acctDir
		a.libAutoGen++
		a.libAutoQueue = nil
		a.libAutoQueued = map[string]bool{}
		a.libAutoDone = map[string]bool{}
		a.libAutoSuppress = map[string]bool{}
		a.libAutoActiveID = ""
	}
	if a.libAutoQueued == nil {
		a.libAutoQueued = map[string]bool{}
	}
	if a.libAutoDone == nil {
		a.libAutoDone = map[string]bool{}
	}
	if a.libAutoSuppress == nil {
		a.libAutoSuppress = map[string]bool{}
	}
	return acctDir
}

func (a *AppAPI) suppressAutoScan(libID string) {
	a.libAutoMu.Lock()
	a.ensureAutoScopeLocked()
	a.libAutoSuppress[libID] = true
	if a.libAutoQueued[libID] {
		delete(a.libAutoQueued, libID)
		a.libAutoQueue = slices.DeleteFunc(a.libAutoQueue, func(id string) bool { return id == libID })
	}
	var actStop context.CancelFunc
	if a.libAutoActiveID == libID {
		actStop = a.libAutoActStop
	}
	a.libAutoMu.Unlock()
	if actStop != nil {
		actStop()
	}
}

func (a *AppAPI) isAutoScanSuppressed(libID string) bool {
	a.libAutoMu.Lock()
	defer a.libAutoMu.Unlock()
	a.ensureAutoScopeLocked()
	return a.libAutoSuppress[libID]
}

// StopLocalLibraries cancels all deferred auto-scans, background artwork
// warming, active index scans, and debounced notifications, waits for worker
// goroutines to finish, and clears the read-only query cache. Called on
// account switch and application quit.
func (a *AppAPI) StopLocalLibraries() {
	a.stopMetaNotifyTimers("")

	a.libAutoMu.Lock()
	a.libAutoGen++
	actStop := a.libAutoActStop
	cancel := a.libAutoCancel
	a.libAutoActStop = nil
	a.libAutoCancel = nil
	a.libAutoCtx = nil
	a.libAutoQueue = nil
	clear(a.libAutoQueued)
	clear(a.libAutoDone)
	clear(a.libAutoSuppress)
	a.libAutoActiveID = ""
	a.libAutoMu.Unlock()
	if actStop != nil {
		actStop()
	}
	if cancel != nil {
		cancel()
	}
	if a.libs != nil {
		a.libs.CancelAll()
	}
	a.libAutoWG.Wait()
	a.stopLocalArtWarm()

	a.libCacheMu.Lock()
	c := a.libCache
	a.libCacheMu.Unlock()
	if c != nil {
		c.Clear()
	}
}

// LocalLibraryScanDue enqueues background scans for due libraries and runs at
// most one auto-scan at a time, deduplicated by account, library ID, and session
// generation.
func (a *AppAPI) LocalLibraryScanDue() {
	libs := visibleLibraries(a.store.Snapshot())
	if len(libs) == 0 {
		return
	}
	now := a.libraryClock()
	mgr := a.libraries()

	due := make([]store.LocalLibrary, 0, len(libs))
	for _, lib := range libs {
		if len(lib.Folders) == 0 {
			continue
		}
		st := mgr.Status(lib)
		if st.Running {
			continue
		}
		if libraryRescanDue(lib, st.LastScanned, now) {
			due = append(due, lib)
		}
	}
	if len(due) == 0 {
		return
	}

	a.libAutoMu.Lock()
	acctDir := a.ensureAutoScopeLocked()
	for _, lib := range due {
		if a.libAutoSuppress[lib.ID] || a.libAutoQueued[lib.ID] || a.libAutoActiveID == lib.ID {
			continue
		}
		if (lib.Scan.Rescan == "" || lib.Scan.Rescan == "start") && a.libAutoDone[lib.ID] {
			continue
		}
		a.libAutoQueue = append(a.libAutoQueue, lib.ID)
		a.libAutoQueued[lib.ID] = true
	}
	if len(a.libAutoQueue) > 0 && !a.libAutoRunning {
		if a.libAutoCtx == nil {
			ctx, cancel := context.WithCancel(context.Background())
			a.libAutoCtx = ctx
			a.libAutoCancel = cancel
		}
		a.libAutoRunning = true
		ctx := a.libAutoCtx
		gen := a.libAutoGen
		a.libAutoWG.Add(1)
		go a.runAutoScanWorker(ctx, acctDir, gen)
	}
	a.libAutoMu.Unlock()
}

func (a *AppAPI) runAutoScanWorker(ctx context.Context, acctDir string, gen uint64) {
	defer a.libAutoWG.Done()
	for {
		a.libAutoMu.Lock()
		if ctx.Err() != nil || a.libAutoGen != gen || a.libAutoAcctDir != acctDir || len(a.libAutoQueue) == 0 {
			a.libAutoRunning = false
			a.libAutoActiveID = ""
			a.libAutoActStop = nil
			a.libAutoMu.Unlock()
			return
		}
		libID := a.libAutoQueue[0]
		a.libAutoQueue = a.libAutoQueue[1:]
		delete(a.libAutoQueued, libID)
		if a.libAutoSuppress[libID] {
			a.libAutoMu.Unlock()
			continue
		}
		scanCtx, scanCancel := context.WithCancel(ctx)
		a.libAutoActiveID = libID
		a.libAutoActStop = scanCancel
		a.libAutoMu.Unlock()

		if a.store.AccountDir() == acctDir {
			if lib, ok := a.libraryByID(libID); ok && len(lib.Folders) > 0 {
				mgr := a.libraries()
				st := mgr.Status(lib)
				if !st.Running && libraryRescanDue(lib, st.LastScanned, a.libraryClock()) {
					_, _ = mgr.ScanSync(scanCtx, lib, false)
					a.libAutoMu.Lock()
					if a.libAutoGen == gen && a.libAutoAcctDir == acctDir {
						a.libAutoDone[libID] = true
					}
					a.libAutoMu.Unlock()
				}
			}
		}
		scanCancel()

		a.libAutoMu.Lock()
		if a.libAutoActiveID == libID {
			a.libAutoActiveID = ""
			a.libAutoActStop = nil
		}
		a.libAutoMu.Unlock()
	}
}

func libraryRescanDue(lib store.LocalLibrary, lastScannedMs int64, now time.Time) bool {
	if lastScannedMs == 0 {
		return lib.Scan.Rescan != "manual"
	}
	switch lib.Scan.Rescan {
	case "manual":
		return false
	case "12h":
		return now.Sub(time.UnixMilli(lastScannedMs)) >= 12*time.Hour
	case "24h":
		return now.Sub(time.UnixMilli(lastScannedMs)) >= 24*time.Hour
	default: // "" or "start"
		return true
	}
}

// LocalLibraryScrape runs scraping for a library under its own Scrape policy.
// For local_only libraries, this runs the fast parallel local NFO/poster reader
// without making any network requests.
func (a *AppAPI) LocalLibraryScrape(id string, force bool) (ScrapeFolderResult, error) {
	lib, ok := a.libraryByID(id)
	if !ok {
		return ScrapeFolderResult{}, errors.New(i18n.T("svc.err.libraryNotFound"))
	}
	mgr := a.libraries()
	idx := mgr.GetIndex(id)
	if idx == nil && len(lib.Folders) > 0 {
		if _, err := mgr.ScanSync(context.Background(), lib, false); err != nil {
			return ScrapeFolderResult{}, err
		}
		idx = mgr.GetIndex(id)
	}
	entries := idx.AllEntries()
	if len(entries) == 0 || lib.Scrape.Mode == store.ScrapeModeOff {
		return ScrapeFolderResult{Videos: len(entries), Queued: 0}, nil
	}

	ms := a.meta()
	if lib.Scrape.Mode == store.ScrapeModeLocalOnly {
		targets := make([]library.Entry, 0, len(entries))
		for _, e := range entries {
			if e.Extra && !lib.Scan.IncludeExtra {
				continue
			}
			key := "local|" + e.Path
			if !force {
				if _, cached := ms.store.Get(key); cached {
					continue
				}
			}
			targets = append(targets, e)
		}
		if len(targets) > 0 {
			a.libWarmMu.Lock()
			ctx := a.libWarmCtxLocked()
			a.libWarmMu.Unlock()
			dirAtStart := filepath.Join(a.store.AccountDir(), "libraries")
			a.libWarmWG.Add(1)
			go func() {
				defer a.libWarmWG.Done()
				a.runLocalMetaIngest(ctx, dirAtStart, lib.ID, 0, targets, force)
			}()
		}
		return ScrapeFolderResult{Videos: len(entries), Queued: len(targets)}, nil
	}

	jobs := make([]scrape.Job, 0, len(entries))
	for _, e := range entries {
		if e.Extra && !lib.Scan.IncludeExtra {
			continue
		}
		key := "local|" + e.Path
		if force {
			ms.store.Unblock(key)
		}
		jobs = append(jobs, scrape.Job{
			Key:   key,
			Name:  e.Name,
			Force: force,
		})
	}
	return ScrapeFolderResult{Videos: len(jobs), Queued: ms.sc.Add(jobs)}, nil
}

func (a *AppAPI) onLibraryScanDone(ctx context.Context, lib store.LocalLibrary, res library.ScanResult) {
	if lib.Scrape.Mode == store.ScrapeModeOff || len(res.All) == 0 {
		return
	}
	ms := a.meta()
	changedKeys := map[string]bool{}
	for _, e := range res.Changed {
		changedKeys["local|"+e.Path] = true
	}

	// Fast pass: ingest local NFOs & artwork immediately in parallel without hitting the network.
	var localTargets []library.Entry
	var forceTargets []library.Entry
	var onlineJobs []scrape.Job
	s := a.store.Snapshot().Settings
	wantAuto := a.scrapeOn() && s.ScrapeAuto
	if lib.Scrape.AutoScrape != nil {
		wantAuto = *lib.Scrape.AutoScrape && (lib.Scrape.Mode == store.ScrapeModeLocalOnly || ms.sc.Usable())
	}
	if lib.Scrape.Mode == store.ScrapeModeLocalOnly {
		wantAuto = lib.Scrape.AutoScrape == nil || *lib.Scrape.AutoScrape
	}

	for _, e := range res.All {
		if e.Extra && !lib.Scan.IncludeExtra {
			continue
		}
		key := "local|" + e.Path
		if ms.store.Blocked(key) {
			continue
		}
		oldMeta, cached := ms.store.Get(key)
		needsNfoUpgrade := cached && !oldMeta.Custom && e.HasNfo && (oldMeta.Source == "local" || (oldMeta.Source == "nfo" && oldMeta.ReleaseDate == "" && oldMeta.Year > 0))
		changed := changedKeys[key] || res.Full
		// If an NFO file was genuinely removed on disk (directory readable,
		// not a transient error), drop the stale NFO cache while keeping
		// manual custom/locked edits intact.
		if changed && !e.HasNfo && cached && !oldMeta.Custom && !oldMeta.Locked && oldMeta.Source == "nfo" {
			_ = ms.store.Forget(key)
			oldMeta, cached = scrape.Meta{}, false
		}
		if lib.Scrape.Mode == store.ScrapeModeLocalOnly {
			if wantAuto && (e.HasNfo || e.HasPoster || e.HasBackdrop) {
				if needsNfoUpgrade || (cached && changed) {
					forceTargets = append(forceTargets, e)
				} else if !cached {
					localTargets = append(localTargets, e)
				}
			}
			continue
		}
		// Non-local_only: fast-read entries that already have local NFO/art first,
		// and queue unmatched entries for online matching if auto-scrape is on.
		if e.HasNfo || e.HasPoster || e.HasBackdrop {
			if needsNfoUpgrade || (cached && changed) {
				forceTargets = append(forceTargets, e)
			} else if !cached {
				localTargets = append(localTargets, e)
			}
		}
		if wantAuto && !cached && !e.HasNfo {
			onlineJobs = append(onlineJobs, scrape.Job{Key: key, Name: e.Name})
		}
	}

	if len(localTargets) > 0 {
		a.runLocalMetaIngest(ctx, res.AccountDir, lib.ID, res.RunID, localTargets, res.Full)
		if ctx.Err() != nil || (res.AccountDir != "" && filepath.Join(a.store.AccountDir(), "libraries") != res.AccountDir) {
			return
		}
		a.calendarChanged()
	}
	if len(forceTargets) > 0 {
		a.runLocalMetaIngest(ctx, res.AccountDir, lib.ID, res.RunID, forceTargets, true)
		if ctx.Err() != nil || (res.AccountDir != "" && filepath.Join(a.store.AccountDir(), "libraries") != res.AccountDir) {
			return
		}
		a.calendarChanged()
	}
	if ctx.Err() != nil || (res.AccountDir != "" && filepath.Join(a.store.AccountDir(), "libraries") != res.AccountDir) {
		return
	}
	if len(onlineJobs) > 0 {
		ms.sc.Add(onlineJobs)
	}
	a.searchRecordLibrary(lib, res.All)
}

func (a *AppAPI) runLocalMetaIngest(ctx context.Context, dirAtStart, libID string, runID uint64, entries []library.Entry, force bool) {
	if len(entries) == 0 || ctx.Err() != nil {
		return
	}
	sameAccount := func() bool {
		return dirAtStart == "" || filepath.Join(a.store.AccountDir(), "libraries") == dirAtStart
	}
	mgr := a.libraries()
	mgr.SetPhaseForRun(dirAtStart, libID, runID, "local-meta", true)
	ms := a.meta()
	defer func() {
		_ = ms.store.FlushIndex()
		phase := "done"
		if ctx.Err() != nil {
			phase = "cancelled"
		}
		mgr.SetPhaseForRun(dirAtStart, libID, runID, phase, false)
		if sameAccount() {
			LibraryUpdatedEvent.Broadcast(libID)
		}
	}()

	workers := min(localMetaIngestWorkers, len(entries))
	ch := make(chan library.Entry, workers*2)
	var notifyMu sync.Mutex
	lastNotify := time.Now()
	dirty := 0
	var wg sync.WaitGroup
	for range workers {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for e := range ch {
				if ctx.Err() != nil {
					return
				}
				key := "local|" + e.Path
				if _, ok := ms.sc.ReadLocalBulk(ctx, key, e.Name, force); ok {
					notifyMu.Lock()
					dirty++
					shouldFlush := dirty >= 64
					if shouldFlush {
						dirty = 0
					}
					shouldNotify := time.Since(lastNotify) >= 1200*time.Millisecond
					if shouldNotify {
						lastNotify = time.Now()
					}
					notifyMu.Unlock()
					if shouldFlush {
						_ = ms.store.FlushIndex()
					}
					if shouldNotify && sameAccount() {
						LibraryUpdatedEvent.Broadcast(libID)
					}
				}
			}
		}()
	}
ingestLoop:
	for _, e := range entries {
		select {
		case ch <- e:
		case <-ctx.Done():
			break ingestLoop
		}
	}
	close(ch)
	wg.Wait()
}

func (a *AppAPI) libraryQueryContext(st store.State) library.QueryContext {
	watched := make(map[string]bool, len(st.Watched))
	for _, id := range st.Watched {
		watched[id] = true
	}
	favs := make(map[string]bool, len(st.FavoriteIDs))
	for _, id := range st.FavoriteIDs {
		favs[id] = true
	}
	progress := make(map[string]float64, len(st.History))
	playedAt := make(map[string]int64, len(st.History))
	for _, h := range st.History {
		var p float64
		if h.DurationSec > 0 {
			p = h.PositionSec / h.DurationSec
		}
		if h.MediaID != "" {
			if p > 0 {
				if _, ok := progress[h.MediaID]; !ok {
					progress[h.MediaID] = p
				}
			}
			if h.PlayedAt > playedAt[h.MediaID] {
				playedAt[h.MediaID] = h.PlayedAt
			}
		}
		if h.Path != "" {
			k := strings.TrimRight(strings.ReplaceAll(strings.TrimSpace(h.Path), `\`, "/"), "/")
			if runtime.GOOS == "windows" || (len(k) >= 2 && k[1] == ':') || strings.HasPrefix(k, "//") {
				k = strings.ToLower(k)
			}
			if p > 0 {
				if _, ok := progress[k]; !ok {
					progress[k] = p
				}
			}
			if h.PlayedAt > playedAt[k] {
				playedAt[k] = h.PlayedAt
			}
		}
	}
	ms := a.meta()
	return library.QueryContext{
		Watched:          watched,
		Favorites:        favs,
		Progress:         progress,
		PlayedAt:         playedAt,
		ShowScrapedTitle: st.Settings.ShowScrapedTitle,
		MetaOf: func(key string) library.MetaSnapshot {
			m, ok := ms.store.Get(key)
			if !ok {
				m, ok = ms.sc.Partial(key)
			}
			if !ok {
				return library.MetaSnapshot{}
			}
			poster := ms.img(a, m.Poster)
			backdrop := ms.img(a, m.Backdrop)
			still := ms.img(a, m.Still)
			if ms.isAdult(key, m) {
				vfs.MarkAdult(&poster, &backdrop, &still)
			}
			var actors []string
			if len(m.Cast) > 0 {
				actors = make([]string, 0, len(m.Cast))
				seen := make(map[string]bool, len(m.Cast))
				for _, p := range m.Cast {
					name := strings.TrimSpace(p.Name)
					if name == "" {
						continue
					}
					k := strings.ToLower(name)
					if !seen[k] {
						seen[k] = true
						actors = append(actors, name)
					}
				}
			}
			return library.MetaSnapshot{
				Found:         true,
				Source:        m.Source,
				ID:            m.ID,
				Kind:          m.Kind,
				Title:         m.Title,
				OriginalTitle: m.OriginalTitle,
				Year:          m.Year,
				ReleaseDate:   m.ReleaseDate,
				Rating:        m.Rating,
				Genres:        m.Genres,
				Tags:          m.Tags,
				Actors:        actors,
				PosterURL:     poster,
				BackdropURL:   backdrop,
				StillURL:      still,
				Season:        m.Season,
				SeasonZero:    m.SeasonZero,
				Episode:       m.Episode,
				WorkKey:       scrape.WorkKey(key, m),
			}
		},
	}
}

// stopLocalArtWarm cancels any background cold-start partial artwork hydration
// and manual local-meta ingest, resets the warm context lifecycle so future
// warm passes start with a fresh context, and waits for workers to exit cleanly.
func (a *AppAPI) stopLocalArtWarm() {
	a.libWarmMu.Lock()
	stop := a.libWarmStop
	a.libWarmStop = nil
	a.libWarmCtx = nil
	clear(a.libWarmed)
	clear(a.libWarmActive)
	a.libWarmMu.Unlock()
	if stop != nil {
		stop()
	}
	a.libWarmWG.Wait()
}

// warmLocalArt triggers a non-blocking, low-concurrency, cancellable background
// pass to hydrate in-memory local poster/backdrop metadata (sc.Partial) once
// per library index generation. First-screen queries return immediately without
// scanning cached entries synchronously.
func (a *AppAPI) warmLocalArt(lib store.LocalLibrary, idx *library.Index, dirAtStart string, indexGen uint64) {
	if idx == nil || lib.Scrape.Mode == store.ScrapeModeOff {
		return
	}
	mgr := a.libraries()
	if mgr.Status(lib).Running {
		return
	}
	if indexGen == 0 {
		indexGen = 1
	}
	a.libWarmMu.Lock()
	if a.libWarmed == nil {
		a.libWarmed = map[string]uint64{}
	}
	if a.libWarmActive == nil {
		a.libWarmActive = map[string]bool{}
	}
	if a.libWarmed[lib.ID] == indexGen || a.libWarmActive[lib.ID] {
		a.libWarmMu.Unlock()
		return
	}
	a.libWarmed[lib.ID] = indexGen
	a.libWarmActive[lib.ID] = true
	ctx := a.libWarmCtxLocked()
	a.libWarmMu.Unlock()

	a.libWarmWG.Add(1)
	go func() {
		defer func() {
			a.libWarmMu.Lock()
			delete(a.libWarmActive, lib.ID)
			a.libWarmMu.Unlock()
			a.libWarmWG.Done()
		}()
		sameAccount := func() bool {
			return dirAtStart == "" || filepath.Join(a.store.AccountDir(), "libraries") == dirAtStart
		}
		if ctx.Err() != nil || !sameAccount() {
			return
		}
		if mgr.Status(lib).Running {
			a.clearWarmedGen(lib.ID, indexGen)
			return
		}

		ms := a.meta()
		var missing []library.Entry
		for _, rs := range idx.Roots {
			if ctx.Err() != nil || !sameAccount() {
				return
			}
			if rs.Offline {
				continue
			}
			for _, e := range rs.Entries {
				if ctx.Err() != nil {
					return
				}
				if e.Extra && !lib.Scan.IncludeExtra {
					continue
				}
				if !e.HasPoster && !e.HasBackdrop {
					continue
				}
				key := "local|" + e.Path
				if ms.store.Blocked(key) {
					continue
				}
				if _, ok := ms.store.Get(key); ok {
					continue
				}
				if _, ok := ms.sc.Partial(key); ok {
					continue
				}
				missing = append(missing, e)
			}
		}
		if len(missing) == 0 || ctx.Err() != nil || !sameAccount() {
			return
		}

		workers := min(localArtWarmWorkers, len(missing))
		ch := make(chan library.Entry, workers*2)
		var mu sync.Mutex
		foundAny := false
		needFlush := false
		abortedByScan := false
		var wg sync.WaitGroup
		for range workers {
			wg.Add(1)
			go func() {
				defer wg.Done()
				for e := range ch {
					if ctx.Err() != nil {
						return
					}
					if m, ok := ms.sc.ReadLocalBulk(ctx, "local|"+e.Path, e.Name, false); ok && (m.Poster != "" || m.Backdrop != "") {
						mu.Lock()
						foundAny = true
						if m.Source != "local" {
							needFlush = true
						}
						mu.Unlock()
					}
				}
			}()
		}
	warmLoop:
		for _, e := range missing {
			if mgr.Status(lib).Running {
				abortedByScan = true
				break warmLoop
			}
			select {
			case ch <- e:
			case <-ctx.Done():
				break warmLoop
			}
		}
		close(ch)
		wg.Wait()
		if ctx.Err() != nil || !sameAccount() {
			return
		}
		if abortedByScan {
			a.clearWarmedGen(lib.ID, indexGen)
		}
		if needFlush {
			_ = ms.store.FlushIndex()
		}
		if foundAny {
			LibraryUpdatedEvent.Broadcast(lib.ID)
		}
	}()
}

func (a *AppAPI) clearWarmedGen(libID string, gen uint64) {
	a.libWarmMu.Lock()
	if a.libWarmed[libID] == gen {
		delete(a.libWarmed, libID)
	}
	a.libWarmMu.Unlock()
}

func (a *AppAPI) libWarmCtxLocked() context.Context {
	if a.libWarmCtx == nil {
		ctx, cancel := context.WithCancel(context.Background())
		a.libWarmCtx = ctx
		a.libWarmStop = cancel
	}
	return a.libWarmCtx
}

func (a *AppAPI) snapshotKeyFor(st store.State, stateRev uint64, lib store.LocalLibrary, dir string, indexGen uint64) library.SnapshotKey {
	ms := a.meta()
	gwBase := ""
	if a.gateway != nil {
		gwBase = a.gateway.BaseURL
	}
	return library.SnapshotKey{
		AccountDir:       dir,
		LibraryID:        lib.ID,
		IndexGen:         indexGen,
		ConfigSig:        library.LibraryConfigSig(lib),
		StateRev:         stateRev,
		MetaRev:          ms.store.Revision(),
		PartialRev:       ms.sc.PartialRevision(),
		GatewayBase:      gwBase,
		ShowScrapedTitle: st.Settings.ShowScrapedTitle,
	}
}

// LocalLibraryQuery returns a filtered, sorted, paginated slice of a library,
// reusing cached read-only snapshots and filtered+sorted index sequences.
func (a *AppAPI) LocalLibraryQuery(id string, q library.Query) (library.Page, error) {
	lib, ok := a.libraryByID(id)
	if !ok {
		return library.Page{}, errors.New(i18n.T("svc.err.libraryNotFound"))
	}
	mgr := a.libraries()
	idx, dir, gen := mgr.IndexWithGen(id)
	if idx == nil && len(lib.Folders) > 0 && !mgr.Status(lib).Running && lib.Scan.Rescan != "manual" && !a.isAutoScanSuppressed(lib.ID) {
		mgr.StartScan(lib, false)
	} else if idx != nil {
		a.warmLocalArt(lib, idx, dir, gen)
	}
	st, stateRev := a.store.SnapshotWithRev()
	key := a.snapshotKeyFor(st, stateRev, lib, dir, gen)
	return a.libraryCache().Query(key, lib, idx, q, func() library.QueryContext {
		return a.libraryQueryContext(st)
	}), nil
}

// LocalLibraryHome returns lightweight home-page rows and hero candidates for
// all ShowOnHome local libraries visible on this OS.
func (a *AppAPI) LocalLibraryHome(limit int) library.HomePayload {
	st, stateRev := a.store.SnapshotWithRev()
	libs := visibleLibraries(st)
	hasHomeLib := false
	for _, lib := range libs {
		if lib.ShowOnHome {
			hasHomeLib = true
			break
		}
	}
	if !hasHomeLib {
		return library.HomePayload{Libraries: []library.HomeLibrary{}, Hero: []vfs.MediaItem{}}
	}
	mgr := a.libraries()
	type homeIdx struct {
		idx *library.Index
		dir string
		gen uint64
	}
	loaded := make(map[string]homeIdx, len(libs))
	for _, lib := range libs {
		if !lib.ShowOnHome {
			continue
		}
		idx, dir, gen := mgr.IndexWithGen(lib.ID)
		loaded[lib.ID] = homeIdx{idx: idx, dir: dir, gen: gen}
		if len(lib.Folders) == 0 {
			continue
		}
		if idx == nil && !mgr.Status(lib).Running && lib.Scan.Rescan != "manual" && !a.isAutoScanSuppressed(lib.ID) {
			mgr.StartScan(lib, false)
		} else if idx != nil {
			a.warmLocalArt(lib, idx, dir, gen)
		}
	}
	return a.libraryCache().BuildHome(
		libs,
		func(lib store.LocalLibrary) library.SnapshotKey {
			h := loaded[lib.ID]
			return a.snapshotKeyFor(st, stateRev, lib, h.dir, h.gen)
		},
		func(id string) *library.Index {
			return loaded[id].idx
		},
		limit,
		func() library.QueryContext {
			return a.libraryQueryContext(st)
		},
	)
}

// localLibraryMediaByPath resolves indexed local library items whose
// "local|<path>" key is in want (used by Calendar to attach rich items).
func (a *AppAPI) localLibraryMediaByPath(want map[string]bool) map[string]vfs.MediaItem {
	out := map[string]vfs.MediaItem{}
	if len(want) == 0 {
		return out
	}
	libs := visibleLibraries(a.store.Snapshot())
	if len(libs) == 0 {
		return out
	}
	mgr := a.libraries()
	for _, lib := range libs {
		idx := mgr.GetIndex(lib.ID)
		if idx == nil {
			continue
		}
		for _, e := range idx.AllEntries() {
			k := "local|" + e.Path
			if want[k] {
				out[k] = library.ToMediaItem(lib, e)
			}
		}
	}
	return out
}

// LocalLibraryShow returns all seasons and episodes of a show merged across the
// library's folders, reusing the cached read-only LibrarySnapshot.
func (a *AppAPI) LocalLibraryShow(id, showKey string) (library.ShowDetail, error) {
	lib, ok := a.libraryByID(id)
	if !ok {
		return library.ShowDetail{}, errors.New(i18n.T("svc.err.libraryNotFound"))
	}
	idx, dir, gen := a.libraries().IndexWithGen(id)
	st, stateRev := a.store.SnapshotWithRev()
	key := a.snapshotKeyFor(st, stateRev, lib, dir, gen)
	detail, ok := a.libraryCache().ShowDetail(key, lib, idx, showKey, func() library.QueryContext {
		return a.libraryQueryContext(st)
	})
	if !ok {
		return library.ShowDetail{}, errors.New(i18n.T("svc.err.libraryShowNotFound"))
	}
	return detail, nil
}

// LocalLibraryBrowseDir lists one of a library's root folders (or a subfolder
// within it) for the library's directory-browsing view mode.
func (a *AppAPI) LocalLibraryBrowseDir(id string, rootIdx int, relPath string) (vfs.Listing, error) {
	lib, ok := a.libraryByID(id)
	if !ok {
		return vfs.Listing{}, errors.New(i18n.T("svc.err.libraryNotFound"))
	}
	if rootIdx < 0 || rootIdx >= len(lib.Folders) {
		return vfs.Listing{}, errors.New(i18n.T("svc.err.libraryRootInvalid"))
	}
	root := lib.Folders[rootIdx]
	name := filepath.Base(root)
	if name == "" || name == "." || name == string(filepath.Separator) {
		name = root
	}
	if relPath == "" {
		relPath = "/"
	}
	l, err := vfs.ListLocalFolder(name, root, relPath)
	if err != nil {
		return vfs.Listing{}, err
	}
	return l, nil
}

// ShortcutToLibrary converts an existing local folder shortcut into an
// independent local media library without deleting the original shortcut.
func (a *AppAPI) ShortcutToLibrary(shortcutID, libType, scrapeMode string) (store.LocalLibrary, error) {
	var found *store.FolderShortcut
	for _, sc := range a.store.Snapshot().Shortcuts {
		if sc.ID == shortcutID {
			cp := sc
			found = &cp
			break
		}
	}
	if found == nil {
		return store.LocalLibrary{}, errors.New(i18n.T("svc.err.folderNotFound"))
	}
	name := strings.TrimSpace(found.Name)
	if name == "" {
		name = path.Base(strings.ReplaceAll(found.Path, `\`, "/"))
	}
	saveNfo := store.SaveNfoInherit
	if scrapeMode == store.ScrapeModeLocalOnly {
		saveNfo = store.SaveNfoOff
	}
	return a.LocalLibrarySave(store.LocalLibrary{
		Name:       name,
		Type:       libType,
		Folders:    []string{found.Path},
		Pinned:     true,
		ShowOnHome: true,
		Scrape: store.LibraryScrapePolicy{
			Mode:    scrapeMode,
			SaveNfo: saveNfo,
		},
	})
}
