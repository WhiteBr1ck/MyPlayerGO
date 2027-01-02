package library

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

type activeScan struct {
	runID  uint64
	cancel context.CancelFunc
}

// Manager manages per-library on-disk indexes, in-memory cache, and active
// scan goroutines scoped to the active account directory.
type Manager struct {
	accountDir func() string
	onProgress func(ScanStatus)
	onDone     func(context.Context, store.LocalLibrary, ScanResult)

	mu        sync.Mutex
	wg        sync.WaitGroup
	curDir    string
	nextRun   uint64
	nextGen   uint64
	indexes   map[string]*Index
	indexGens map[string]uint64
	statuses  map[string]ScanStatus
	active    map[string]activeScan
	latestRun map[string]uint64
}

// NewManager creates a library index manager rooted at accountDir().
func NewManager(accountDir func() string, onProgress func(ScanStatus), onDone func(context.Context, store.LocalLibrary, ScanResult)) *Manager {
	return &Manager{
		accountDir: accountDir,
		onProgress: onProgress,
		onDone:     onDone,
		indexes:    map[string]*Index{},
		indexGens:  map[string]uint64{},
		statuses:   map[string]ScanStatus{},
		active:     map[string]activeScan{},
		latestRun:  map[string]uint64{},
	}
}

func (m *Manager) ensureDirLocked() string {
	dir := filepath.Join(m.accountDir(), "libraries")
	if m.curDir != dir {
		for id, act := range m.active {
			act.cancel()
			delete(m.active, id)
		}
		m.curDir = dir
		m.indexes = map[string]*Index{}
		m.indexGens = map[string]uint64{}
		m.statuses = map[string]ScanStatus{}
		m.latestRun = map[string]uint64{}
	}
	return dir
}

func (m *Manager) indexPathLocked(id string) string {
	safe := strings.Map(func(r rune) rune {
		if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '-' || r == '_' {
			return r
		}
		return '_'
	}, id)
	return filepath.Join(m.ensureDirLocked(), safe+".json")
}

// GetIndex returns the cached or persisted index for libID (nil if never scanned).
func (m *Manager) GetIndex(libID string) *Index {
	idx, _, _ := m.IndexWithGen(libID)
	return idx
}

// IndexWithGen atomically returns the cached or persisted index for libID
// together with the active libraries directory and monotonic generation.
func (m *Manager) IndexWithGen(libID string) (*Index, string, uint64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	dir := m.ensureDirLocked()
	if idx, ok := m.indexes[libID]; ok {
		return idx, dir, m.indexGens[libID]
	}
	p := m.indexPathLocked(libID)
	raw, err := os.ReadFile(p)
	if err != nil {
		return nil, dir, m.indexGens[libID]
	}
	var idx Index
	if json.Unmarshal(raw, &idx) != nil || idx.Version != IndexVersion {
		return nil, dir, m.indexGens[libID]
	}
	if idx.Roots == nil {
		idx.Roots = map[string]RootSnapshot{}
	}
	m.indexes[libID] = &idx
	m.nextGen++
	m.indexGens[libID] = m.nextGen
	return &idx, dir, m.indexGens[libID]
}

// IndexGeneration returns the active libraries directory and monotonic index
// generation for libID (0 if no index is loaded).
func (m *Manager) IndexGeneration(libID string) (string, uint64) {
	_, dir, gen := m.IndexWithGen(libID)
	return dir, gen
}

// HasIndex reports whether an index for libID is cached or persisted on disk.
func (m *Manager) HasIndex(libID string) bool {
	return m.GetIndex(libID) != nil
}

// Status returns the latest scan status for lib.
func (m *Manager) Status(lib store.LocalLibrary) ScanStatus {
	idx := m.GetIndex(lib.ID)
	m.mu.Lock()
	defer m.mu.Unlock()
	m.ensureDirLocked()
	if st, ok := m.statuses[lib.ID]; ok {
		return st
	}
	st := ScanStatus{LibraryID: lib.ID}
	if idx != nil {
		all := idx.AllEntries()
		st.TotalItems = len(all)
		st.UnitCount = countScanUnits(all, lib)
		st.OfflineRoots = idx.OfflineRoots()
		st.LastScanned = idx.ScannedAt
		st.Phase = "done"
	}
	return st
}

// AllStatuses returns scan statuses for all provided libraries.
func (m *Manager) AllStatuses(libs []store.LocalLibrary) []ScanStatus {
	out := make([]ScanStatus, 0, len(libs))
	for _, lib := range libs {
		out = append(out, m.Status(lib))
	}
	return out
}

// Cancel stops an active scan for libID, if any. The running scan observes
// context cancellation and publishes the terminal "cancelled" status while
// keeping the last successful index intact.
func (m *Manager) Cancel(libID string) {
	m.mu.Lock()
	act, ok := m.active[libID]
	m.mu.Unlock()
	if ok && act.cancel != nil {
		act.cancel()
	}
}

// CancelAll stops every active scan managed by m and waits for background
// scan goroutines to finish.
func (m *Manager) CancelAll() {
	m.mu.Lock()
	cancels := make([]context.CancelFunc, 0, len(m.active))
	for _, act := range m.active {
		if act.cancel != nil {
			cancels = append(cancels, act.cancel)
		}
	}
	m.mu.Unlock()
	for _, cancel := range cancels {
		cancel()
	}
	m.wg.Wait()
}

// Delete removes the persisted index and cancels any running scan for libID.
func (m *Manager) Delete(libID string) {
	m.Cancel(libID)
	m.mu.Lock()
	p := m.indexPathLocked(libID)
	delete(m.indexes, libID)
	m.nextGen++
	m.indexGens[libID] = m.nextGen
	delete(m.statuses, libID)
	delete(m.latestRun, libID)
	m.mu.Unlock()
	_ = os.Remove(p)
}

func (m *Manager) reserveScan(parent context.Context, libID string) (context.Context, context.CancelFunc, uint64, string) {
	m.mu.Lock()
	defer m.mu.Unlock()
	dirAtStart := m.ensureDirLocked()
	if old, ok := m.active[libID]; ok && old.cancel != nil {
		old.cancel()
	}
	m.nextRun++
	runID := m.nextRun
	ctx, cancel := context.WithCancel(parent)
	m.active[libID] = activeScan{runID: runID, cancel: cancel}
	m.latestRun[libID] = runID
	return ctx, cancel, runID, dirAtStart
}

// StartScan launches an asynchronous scan for lib, replacing any running scan on lib.ID.
func (m *Manager) StartScan(lib store.LocalLibrary, full bool) {
	lib = store.NormalizeLocalLibrary(lib)
	ctx, cancel, runID, dirAtStart := m.reserveScan(context.Background(), lib.ID)
	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		_, _ = m.scanReserved(ctx, cancel, runID, dirAtStart, lib, full)
	}()
}

// ScanSync scans lib synchronously, persists its updated index, and notifies callbacks.
func (m *Manager) ScanSync(parent context.Context, lib store.LocalLibrary, full bool) (ScanResult, error) {
	lib = store.NormalizeLocalLibrary(lib)
	ctx, cancel, runID, dirAtStart := m.reserveScan(parent, lib.ID)
	return m.scanReserved(ctx, cancel, runID, dirAtStart, lib, full)
}

func (m *Manager) scanReserved(ctx context.Context, cancel context.CancelFunc, runID uint64, dirAtStart string, lib store.LocalLibrary, full bool) (ScanResult, error) {
	defer func() {
		cancel()
		m.mu.Lock()
		if m.curDir == dirAtStart && m.active[lib.ID].runID == runID {
			delete(m.active, lib.ID)
		}
		m.mu.Unlock()
	}()

	prev := m.GetIndex(lib.ID)
	preservePrev := func(st *ScanStatus) {
		if prev == nil {
			return
		}
		all := prev.AllEntries()
		if st.TotalItems == 0 {
			st.TotalItems = len(all)
		}
		if st.UnitCount == 0 {
			st.UnitCount = countScanUnits(all, lib)
		}
		if len(st.OfflineRoots) == 0 {
			st.OfflineRoots = prev.OfflineRoots()
		}
		if st.LastScanned == 0 {
			st.LastScanned = prev.ScannedAt
		}
	}

	publishTerminal := func(st ScanStatus) {
		st.Running = false
		preservePrev(&st)
		m.mu.Lock()
		current := m.curDir == dirAtStart && m.latestRun[lib.ID] == runID
		if current {
			m.statuses[lib.ID] = st
		}
		m.mu.Unlock()
		if current && m.onProgress != nil {
			cp := st
			cp.OfflineRoots = slices.Clone(st.OfflineRoots)
			m.onProgress(cp)
		}
	}

	if ctx.Err() != nil {
		st := ScanStatus{LibraryID: lib.ID, Running: false, Phase: "cancelled"}
		publishTerminal(st)
		return ScanResult{Status: st}, ctx.Err()
	}

	terminalEmitted := false
	idx, res, err := ScanLibraryWithOptions(ctx, lib, prev, ScanOptions{Full: full}, func(st ScanStatus) {
		if !st.Running && (st.Phase == "cancelled" || st.Phase == "error") {
			preservePrev(&st)
			terminalEmitted = true
		}
		m.mu.Lock()
		current := m.curDir == dirAtStart && m.latestRun[lib.ID] == runID
		if current {
			m.statuses[lib.ID] = st
		}
		m.mu.Unlock()
		if current && m.onProgress != nil {
			m.onProgress(st)
		}
	})
	res.Full = full
	res.RunID = runID
	res.AccountDir = dirAtStart
	if err != nil {
		if !terminalEmitted {
			st := res.Status
			if st.LibraryID == "" {
				st.LibraryID = lib.ID
			}
			if ctx.Err() != nil {
				st.Phase = "cancelled"
			} else if st.Phase == "" || st.Phase == "walking" {
				st.Phase = "error"
				st.Error = err.Error()
			}
			publishTerminal(st)
			res.Status = st
		}
		return res, err
	}

	m.mu.Lock()
	current := m.curDir == dirAtStart && m.latestRun[lib.ID] == runID
	var savePath string
	if current {
		m.indexes[lib.ID] = idx
		m.nextGen++
		m.indexGens[lib.ID] = m.nextGen
		m.statuses[lib.ID] = res.Status
		savePath = m.indexPathLocked(lib.ID)
	}
	m.mu.Unlock()

	if current && savePath != "" {
		_ = saveIndexAtomic(savePath, idx)
		if m.onDone != nil {
			m.onDone(ctx, lib, res)
		}
	}
	return res, nil
}

// SetPhaseForRun updates a library's live status phase only if dirAtStart and
// runID still match the active account and latest scan generation for libID.
func (m *Manager) SetPhaseForRun(dirAtStart, libID string, runID uint64, phase string, running bool) {
	m.mu.Lock()
	curDir := m.ensureDirLocked()
	if (dirAtStart != "" && curDir != dirAtStart) || (runID != 0 && m.latestRun[libID] != runID) {
		m.mu.Unlock()
		return
	}
	st, ok := m.statuses[libID]
	if !ok {
		st = ScanStatus{LibraryID: libID}
		if idx := m.indexes[libID]; idx != nil {
			all := idx.AllEntries()
			st.TotalItems = len(all)
			st.OfflineRoots = idx.OfflineRoots()
			st.LastScanned = idx.ScannedAt
		}
	}
	st.Phase = phase
	st.Running = running
	m.statuses[libID] = st
	cp := st
	cp.OfflineRoots = slices.Clone(st.OfflineRoots)
	m.mu.Unlock()
	if m.onProgress != nil {
		m.onProgress(cp)
	}
}

// SetPhase updates a library's live status phase (e.g. "local-meta" -> "done").
func (m *Manager) SetPhase(libID, phase string, running bool) {
	m.SetPhaseForRun("", libID, 0, phase, running)
}

func saveIndexAtomic(path string, idx *Index) error {
	raw, err := json.Marshal(idx)
	if err != nil {
		return err
	}
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	f, err := os.CreateTemp(dir, ".lib-*")
	if err != nil {
		return err
	}
	tmp := f.Name()
	_, err = f.Write(raw)
	if err == nil {
		err = f.Sync()
	}
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	if err == nil {
		err = os.Rename(tmp, path)
	}
	if err != nil {
		_ = os.Remove(tmp)
	}
	return err
}
