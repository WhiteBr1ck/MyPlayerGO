package library

import (
	"fmt"
	"slices"
	"strings"
	"sync"
	"sync/atomic"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

const (
	defaultMaxCachedSnapshots = 8
	defaultMaxViewsPerSnap    = 16
	defaultMaxTotalOrderInts  = 250_000
)

// SnapshotKey uniquely identifies a read-only library snapshot across accounts,
// libraries, index revisions, library config, user state, metadata/art stores,
// gateway URL, and title display preference.
type SnapshotKey struct {
	AccountDir       string
	LibraryID        string
	IndexGen         uint64
	ConfigSig        string
	StateRev         uint64
	MetaRev          uint64
	PartialRev       uint64
	GatewayBase      string
	ShowScrapedTitle bool
}

// LibraryConfigSig returns a deterministic signature of every library config
// field that affects card assembly, facets, or default sorting.
func LibraryConfigSig(lib store.LocalLibrary) string {
	folders := make([]string, len(lib.Folders))
	for i, f := range lib.Folders {
		folders[i] = pathKey(f)
	}
	return fmt.Sprintf("t=%s|ex=%v|sb=%s|so=%s|n=%s|f=%s",
		lib.Type,
		lib.Scan.IncludeExtra,
		lib.SortBy,
		lib.SortOrder,
		lib.Name,
		strings.Join(folders, ","),
	)
}

// FilterSortKey covers every query input affecting filtered membership or sort
// order, intentionally excluding pagination offsets (Start, Limit).
type FilterSortKey struct {
	Kind      string
	Filter    string
	Genre     string
	Actor     string
	Year      int
	Folder    string
	Search    string
	SortBy    string
	SortOrder string
	Seed      int64
}

// CacheStats exposes observability counters for benchmarks and tests.
type CacheStats struct {
	SnapshotBuilds uint64
	SnapshotHits   uint64
	SortBuilds     uint64
	SortHits       uint64
	PageSlices     uint64
	Coalesced      uint64
}

type libScope struct {
	accountDir string
	libraryID  string
}

type cachedView struct {
	key      FilterSortKey
	order    []int
	lastUsed uint64
}

type cachedSnapshot struct {
	key      SnapshotKey
	snap     *LibrarySnapshot
	views    map[FilterSortKey]*cachedView
	lastUsed uint64
}

type snapFlight struct {
	done chan struct{}
	snap *LibrarySnapshot
}

type sortFlightKey struct {
	snap SnapshotKey
	view FilterSortKey
}

type sortFlight struct {
	done  chan struct{}
	order []int
}

// QueryCache caches immutable per-library card/facet snapshots and lightweight
// filtered+sorted index slices so pagination only copies O(limit) cards.
// Locks are only held for map lookups/updates, never during snapshot assembly
// or sorting.
type QueryCache struct {
	maxSnapshots int
	maxViews     int
	maxOrderInts int

	mu          sync.Mutex
	useSeq      uint64
	totalOrders int
	snaps       map[SnapshotKey]*cachedSnapshot
	latestScope map[libScope]uint64
	snapIn      map[SnapshotKey]*snapFlight
	sortIn      map[sortFlightKey]*sortFlight

	snapBuilds atomic.Uint64
	snapHits   atomic.Uint64
	sortBuilds atomic.Uint64
	sortHits   atomic.Uint64
	pageSlices atomic.Uint64
	coalesced  atomic.Uint64
}

// NewQueryCache creates a bounded read-only library query cache.
func NewQueryCache() *QueryCache {
	return NewQueryCacheWithLimits(defaultMaxCachedSnapshots, defaultMaxViewsPerSnap, defaultMaxTotalOrderInts)
}

// NewQueryCacheWithLimits creates a QueryCache with custom capacity bounds.
func NewQueryCacheWithLimits(maxSnapshots, maxViewsPerSnap, maxOrderInts int) *QueryCache {
	if maxSnapshots <= 0 {
		maxSnapshots = defaultMaxCachedSnapshots
	}
	if maxViewsPerSnap <= 0 {
		maxViewsPerSnap = defaultMaxViewsPerSnap
	}
	if maxOrderInts <= 0 {
		maxOrderInts = defaultMaxTotalOrderInts
	}
	return &QueryCache{
		maxSnapshots: maxSnapshots,
		maxViews:     maxViewsPerSnap,
		maxOrderInts: maxOrderInts,
		snaps:        map[SnapshotKey]*cachedSnapshot{},
		latestScope:  map[libScope]uint64{},
		snapIn:       map[SnapshotKey]*snapFlight{},
		sortIn:       map[sortFlightKey]*sortFlight{},
	}
}

// Stats returns a point-in-time snapshot of cache hit/build counters.
func (c *QueryCache) Stats() CacheStats {
	return CacheStats{
		SnapshotBuilds: c.snapBuilds.Load(),
		SnapshotHits:   c.snapHits.Load(),
		SortBuilds:     c.sortBuilds.Load(),
		SortHits:       c.sortHits.Load(),
		PageSlices:     c.pageSlices.Load(),
		Coalesced:      c.coalesced.Load(),
	}
}

// ResetStats clears observability counters without clearing cached entries.
func (c *QueryCache) ResetStats() {
	c.snapBuilds.Store(0)
	c.snapHits.Store(0)
	c.sortBuilds.Store(0)
	c.sortHits.Store(0)
	c.pageSlices.Store(0)
	c.coalesced.Store(0)
}

// Invalidate drops cached snapshots for one (accountDir, libID) scope and
// bumps its epoch so older in-flight builds cannot overwrite newer state.
func (c *QueryCache) Invalidate(accountDir, libID string) {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	sc := libScope{accountDir: accountDir, libraryID: libID}
	c.useSeq++
	c.latestScope[sc] = c.useSeq
	for k, cs := range c.snaps {
		if k.AccountDir == accountDir && k.LibraryID == libID {
			c.deleteSnapshotLocked(k, cs)
		}
	}
}

// InvalidateAccount drops all cached snapshots for accountDir.
func (c *QueryCache) InvalidateAccount(accountDir string) {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.useSeq++
	for sc := range c.latestScope {
		if sc.accountDir == accountDir {
			c.latestScope[sc] = c.useSeq
		}
	}
	for k, cs := range c.snaps {
		if k.AccountDir == accountDir {
			c.deleteSnapshotLocked(k, cs)
		}
	}
}

// Clear empties the entire cache and advances epochs so stale builds don't commit.
func (c *QueryCache) Clear() {
	if c == nil {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	c.useSeq++
	for sc := range c.latestScope {
		c.latestScope[sc] = c.useSeq
	}
	clear(c.snaps)
	c.totalOrders = 0
}

func (c *QueryCache) deleteSnapshotLocked(k SnapshotKey, cs *cachedSnapshot) {
	for _, v := range cs.views {
		c.totalOrders -= len(v.order)
	}
	if c.totalOrders < 0 {
		c.totalOrders = 0
	}
	delete(c.snaps, k)
}

func (c *QueryCache) evictSnapshotsLocked() {
	for len(c.snaps) > c.maxSnapshots {
		var oldestKey SnapshotKey
		var oldest *cachedSnapshot
		for k, cs := range c.snaps {
			if oldest == nil || cs.lastUsed < oldest.lastUsed {
				oldestKey, oldest = k, cs
			}
		}
		if oldest == nil {
			break
		}
		c.deleteSnapshotLocked(oldestKey, oldest)
	}
}

func (c *QueryCache) evictViewsLocked(cs *cachedSnapshot, keep FilterSortKey) {
	for len(cs.views) > c.maxViews {
		var oldestKey FilterSortKey
		var oldest *cachedView
		for vk, v := range cs.views {
			if vk == keep {
				continue
			}
			if oldest == nil || v.lastUsed < oldest.lastUsed {
				oldestKey, oldest = vk, v
			}
		}
		if oldest == nil {
			break
		}
		c.totalOrders -= len(oldest.order)
		delete(cs.views, oldestKey)
	}
	for c.totalOrders > c.maxOrderInts {
		var victimSnap *cachedSnapshot
		var victimKey FilterSortKey
		var victim *cachedView
		for _, s := range c.snaps {
			for vk, v := range s.views {
				if s == cs && vk == keep {
					continue
				}
				if victim == nil || v.lastUsed < victim.lastUsed {
					victimSnap, victimKey, victim = s, vk, v
				}
			}
		}
		if victim == nil {
			break
		}
		c.totalOrders -= len(victim.order)
		delete(victimSnap.views, victimKey)
	}
	if c.totalOrders < 0 {
		c.totalOrders = 0
	}
}

// Snapshot returns the cached read-only LibrarySnapshot for key, building it
// outside the lock on a miss and coalescing concurrent identical requests.
func (c *QueryCache) Snapshot(key SnapshotKey, lib store.LocalLibrary, idx *Index, ctxFn func() QueryContext) *LibrarySnapshot {
	if c == nil {
		return BuildSnapshot(lib, idx, ctxFn())
	}
	scope := libScope{accountDir: key.AccountDir, libraryID: key.LibraryID}

	c.mu.Lock()
	if cs, ok := c.snaps[key]; ok {
		c.useSeq++
		cs.lastUsed = c.useSeq
		c.mu.Unlock()
		c.snapHits.Add(1)
		return cs.snap
	}
	if fl, ok := c.snapIn[key]; ok {
		c.mu.Unlock()
		c.coalesced.Add(1)
		<-fl.done
		return fl.snap
	}
	c.useSeq++
	startEpoch := c.useSeq
	if prev := c.latestScope[scope]; startEpoch > prev {
		c.latestScope[scope] = startEpoch
	}
	fl := &snapFlight{done: make(chan struct{})}
	c.snapIn[key] = fl
	c.mu.Unlock()

	// Build completely outside cache lock.
	snap := BuildSnapshot(lib, idx, ctxFn())
	c.snapBuilds.Add(1)

	c.mu.Lock()
	fl.snap = snap
	delete(c.snapIn, key)
	// Do not let a stale build overwrite a newer snapshot or post-invalidation epoch.
	if c.latestScope[scope] <= startEpoch {
		// Drop older snapshots for the exact same (account, library) so stale
		// revisions don't consume cache slots.
		for oldKey, oldCS := range c.snaps {
			if oldKey != key && oldKey.AccountDir == key.AccountDir && oldKey.LibraryID == key.LibraryID {
				c.deleteSnapshotLocked(oldKey, oldCS)
			}
		}
		c.useSeq++
		c.snaps[key] = &cachedSnapshot{
			key:      key,
			snap:     snap,
			views:    map[FilterSortKey]*cachedView{},
			lastUsed: c.useSeq,
		}
		c.evictSnapshotsLocked()
	}
	close(fl.done)
	c.mu.Unlock()
	return snap
}

// Query returns a safely cloned paginated slice for q, reusing both the
// read-only LibrarySnapshot and the filtered+sorted index sequence.
func (c *QueryCache) Query(key SnapshotKey, lib store.LocalLibrary, idx *Index, q Query, ctxFn func() QueryContext) Page {
	snap := c.Snapshot(key, lib, idx, ctxFn)
	fk := normalizeFilterSort(lib, q)
	order := c.sortedOrder(key, snap, fk)
	c.pageSlices.Add(1)
	return slicePage(snap, order, q.Start, q.Limit)
}

func (c *QueryCache) sortedOrder(key SnapshotKey, snap *LibrarySnapshot, fk FilterSortKey) []int {
	if c == nil {
		return filterAndSortIndices(snap, fk)
	}
	sfk := sortFlightKey{snap: key, view: fk}

	c.mu.Lock()
	if cs, ok := c.snaps[key]; ok && cs.snap == snap {
		if v, ok := cs.views[fk]; ok {
			c.useSeq++
			v.lastUsed = c.useSeq
			cs.lastUsed = c.useSeq
			order := v.order
			c.mu.Unlock()
			c.sortHits.Add(1)
			return order
		}
	}
	if fl, ok := c.sortIn[sfk]; ok {
		c.mu.Unlock()
		c.coalesced.Add(1)
		<-fl.done
		return fl.order
	}
	fl := &sortFlight{done: make(chan struct{})}
	c.sortIn[sfk] = fl
	c.mu.Unlock()

	// Filter + sort outside cache lock.
	order := filterAndSortIndices(snap, fk)
	c.sortBuilds.Add(1)

	c.mu.Lock()
	fl.order = order
	delete(c.sortIn, sfk)
	if cs, ok := c.snaps[key]; ok && cs.snap == snap {
		if old, had := cs.views[fk]; had {
			c.totalOrders -= len(old.order)
		}
		c.useSeq++
		cs.views[fk] = &cachedView{key: fk, order: order, lastUsed: c.useSeq}
		cs.lastUsed = c.useSeq
		c.totalOrders += len(order)
		c.evictViewsLocked(cs, fk)
	}
	close(fl.done)
	c.mu.Unlock()
	return order
}

// ShowDetail returns a cloned ShowDetail reusing the cached LibrarySnapshot's
// pre-assembled show episodes & extras.
func (c *QueryCache) ShowDetail(key SnapshotKey, lib store.LocalLibrary, idx *Index, showKey string, ctxFn func() QueryContext) (ShowDetail, bool) {
	snap := c.Snapshot(key, lib, idx, ctxFn)
	return showDetailFromSnapshot(snap, showKey)
}

// BuildHome builds the home-page payload reusing each ShowOnHome library's
// cached snapshot and recent-order index sequence.
func (c *QueryCache) BuildHome(
	libs []store.LocalLibrary,
	keyOf func(store.LocalLibrary) SnapshotKey,
	indexOf func(string) *Index,
	limit int,
	ctxFn func() QueryContext,
) HomePayload {
	if limit <= 0 {
		limit = 24
	}
	out := HomePayload{
		Libraries: make([]HomeLibrary, 0, len(libs)),
		Hero:      []vfs.MediaItem{},
	}
	var heroByLib [][]vfs.MediaItem
	for _, lib := range libs {
		if !lib.ShowOnHome {
			continue
		}
		var idx *Index
		if indexOf != nil {
			idx = indexOf(lib.ID)
		}
		var page Page
		if c != nil && keyOf != nil {
			page = c.Query(keyOf(lib), lib, idx, Query{SortBy: "added", SortOrder: "desc", Start: 0, Limit: limit}, ctxFn)
		} else {
			page = QueryIndex(lib, idx, Query{SortBy: "added", SortOrder: "desc", Start: 0, Limit: limit}, ctxFn())
		}
		homeLib, libHero := buildHomeLibraryEntry(lib, page)
		if len(libHero) > 0 {
			heroByLib = append(heroByLib, libHero)
		}
		out.Libraries = append(out.Libraries, homeLib)
	}
	out.Hero = interleaveHero(heroByLib, 8)
	return out
}

func cloneMediaItem(it vfs.MediaItem) vfs.MediaItem {
	if len(it.AudioTracks) > 0 {
		it.AudioTracks = slices.Clone(it.AudioTracks)
	}
	if len(it.SubtitleTracks) > 0 {
		it.SubtitleTracks = slices.Clone(it.SubtitleTracks)
	}
	if len(it.Chapters) > 0 {
		it.Chapters = slices.Clone(it.Chapters)
	}
	return it
}

func cloneCard(c Card) Card {
	if len(c.Parts) > 0 {
		parts := slices.Clone(c.Parts)
		for i := range parts {
			parts[i].Item = cloneMediaItem(parts[i].Item)
		}
		c.Parts = parts
	}
	if len(c.Genres) > 0 {
		c.Genres = slices.Clone(c.Genres)
	}
	if len(c.Tags) > 0 {
		c.Tags = slices.Clone(c.Tags)
	}
	if len(c.Actors) > 0 {
		c.Actors = slices.Clone(c.Actors)
	}
	if len(c.EpisodeIDs) > 0 {
		c.EpisodeIDs = slices.Clone(c.EpisodeIDs)
	}
	if len(c.RootFolders) > 0 {
		c.RootFolders = slices.Clone(c.RootFolders)
	}
	if c.Item != nil {
		cp := cloneMediaItem(*c.Item)
		c.Item = &cp
	}
	if c.Sample != nil {
		cp := cloneMediaItem(*c.Sample)
		c.Sample = &cp
	}
	return c
}

func cloneShowEpisodes(eps []ShowEpisode) []ShowEpisode {
	if len(eps) == 0 {
		return nil
	}
	out := slices.Clone(eps)
	for i := range out {
		out[i].Item = cloneMediaItem(out[i].Item)
	}
	return out
}

func cloneFacets(f Facets) Facets {
	return Facets{
		Genres:  slices.Clone(f.Genres),
		Actors:  slices.Clone(f.Actors),
		Years:   slices.Clone(f.Years),
		Folders: slices.Clone(f.Folders),
	}
}
