package library

import (
	"context"
	"fmt"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"runtime"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// Default system/metadata directories skipped during library scans.
var builtinSkipDirs = map[string]bool{
	"@eadir":                    true,
	"#recycle":                  true,
	"$recycle.bin":              true,
	"system volume information": true,
	".actors":                   true,
	".trickplay":                true,
	"extrafanart":               true,
	"extrathumbs":               true,
	"bdmv":                      true,
	"certificate":               true,
}

var sidecarImageExts = []string{".jpg", ".jpeg", ".png", ".webp"}

// ScanLibrary walks all configured root directories of lib using incremental
// directory-level reuse when reliable snapshots exist, preserving cached
// snapshots for temporarily offline roots and unreadable directories, detecting
// added/changed/removed entries (including in-place NFO & artwork edits), and
// computing folder-based show/special/bonus classification.
func ScanLibrary(ctx context.Context, lib store.LocalLibrary, prev *Index, onProgress func(ScanStatus)) (*Index, ScanResult, error) {
	return ScanLibraryWithOptions(ctx, lib, prev, ScanOptions{Full: false}, onProgress)
}

// ScanLibraryWithOptions scans lib with explicit full vs incremental control
// and returns directory-level scan telemetry in ScanResult.Stats.
func ScanLibraryWithOptions(ctx context.Context, lib store.LocalLibrary, prev *Index, opts ScanOptions, onProgress func(ScanStatus)) (*Index, ScanResult, error) {
	lib = store.NormalizeLocalLibrary(lib)
	nowTime := time.Now()
	if opts.Now != nil {
		nowTime = time.UnixMilli(opts.Now())
	}
	nowMs := nowTime.UnixMilli()
	maxDepth := lib.EffectiveMaxDepth()
	maxItems := lib.EffectiveMaxItems()

	next := &Index{
		Version:   IndexVersion,
		LibraryID: lib.ID,
		ScannedAt: nowMs,
		Roots:     make(map[string]RootSnapshot, len(lib.Folders)),
	}
	st := ScanStatus{
		LibraryID: lib.ID,
		Running:   true,
		Phase:     "walking",
	}
	var stats ScanStats
	lastEmit := time.Time{}
	emit := func(force bool) {
		if onProgress == nil {
			return
		}
		if force || time.Since(lastEmit) >= 150*time.Millisecond {
			lastEmit = time.Now()
			cp := st
			cp.OfflineRoots = slices.Clone(st.OfflineRoots)
			onProgress(cp)
		}
	}
	emit(true)

	// Build previous lookup map by canonical path for delta detection.
	prevByPath := map[string]Entry{}
	if prev != nil {
		for _, rs := range prev.Roots {
			for _, e := range rs.Entries {
				prevByPath[pathKey(e.Path)] = e
			}
		}
	}

	seenFiles := map[string]bool{}
	var allEntries []Entry
	totalCount := 0

	for _, root := range lib.Folders {
		if ctx.Err() != nil {
			st.Running = false
			st.Phase = "cancelled"
			emit(true)
			return nil, ScanResult{Status: st, Full: opts.Full, Stats: stats}, ctx.Err()
		}
		rk := pathKey(root)
		var prevSnap *RootSnapshot
		if prev != nil {
			if oldSnap, ok := prev.Roots[rk]; ok {
				cp := oldSnap
				prevSnap = &cp
			}
		}

		stats.StatCalls++
		fi, err := os.Stat(root)
		if err != nil || !fi.IsDir() {
			// Preserve existing index entries if this drive/mount is offline.
			st.OfflineRoots = append(st.OfflineRoots, root)
			if prevSnap != nil {
				oldSnap := *prevSnap
				oldSnap.Offline = true
				next.Roots[rk] = oldSnap
				for _, e := range oldSnap.Entries {
					pk := pathKey(e.Path)
					if !seenFiles[pk] {
						seenFiles[pk] = true
						allEntries = append(allEntries, e)
					}
				}
				totalCount += len(oldSnap.Entries)
				continue
			}
			next.Roots[rk] = RootSnapshot{Root: root, ScannedAt: nowMs, Offline: true, Entries: []Entry{}}
			continue
		}

		cfgSig := rootConfigSig(lib, root)
		snap := RootSnapshot{
			Root:           root,
			ScannedAt:      nowMs,
			DirSnapVersion: DirSnapshotVersion,
			ConfigSig:      cfgSig,
			DirMods:        map[string]int64{},
			Dirs:           map[string]DirSnapshot{},
			Entries:        []Entry{},
		}
		structureChanged, walkErr := walkRoot(ctx, root, lib, prevSnap, cfgSig, opts.Full, nowTime, maxDepth, maxItems, &totalCount, seenFiles, &snap, &st, &stats, func() { emit(false) })
		if walkErr != nil {
			st.Running = false
			if ctx.Err() != nil {
				st.Phase = "cancelled"
			} else {
				st.Phase = "error"
				st.Error = walkErr.Error()
			}
			emit(true)
			return nil, ScanResult{Status: st, Full: opts.Full, Stats: stats}, walkErr
		}
		if totalCount >= maxItems {
			snap.Truncated = true
		}
		if structureChanged || opts.Full || prevSnap == nil || len(snap.Entries) != len(prevSnap.Entries) {
			tagRootShows(snap.Entries, lib.Type)
		}
		next.Roots[rk] = snap
		allEntries = append(allEntries, snap.Entries...)
	}

	// Compute diff against previous index (including sidecar NFO & art content edits).
	var added, changed []Entry
	nextPaths := make(map[string]bool, len(allEntries))
	for _, e := range allEntries {
		pk := pathKey(e.Path)
		nextPaths[pk] = true
		old, had := prevByPath[pk]
		if !had {
			added = append(added, e)
		} else if entryChanged(old, e) {
			changed = append(changed, e)
		}
	}
	var removed []string
	for pk, old := range prevByPath {
		if !nextPaths[pk] {
			removed = append(removed, old.Path)
		}
	}

	st.Running = false
	st.Phase = "done"
	st.TotalItems = len(allEntries)
	st.UnitCount = countScanUnits(allEntries, lib)
	st.Added = len(added)
	st.Removed = len(removed)
	st.LastScanned = nowMs
	emit(true)

	return next, ScanResult{
		Status:  st,
		Full:    opts.Full,
		Stats:   stats,
		Added:   added,
		Changed: changed,
		Removed: removed,
		All:     allEntries,
	}, nil
}

func rootConfigSig(lib store.LocalLibrary, root string) string {
	excludes := make([]string, 0, len(lib.Scan.ExcludeDirs))
	for _, x := range lib.Scan.ExcludeDirs {
		if lx := strings.ToLower(strings.TrimSpace(x)); lx != "" {
			excludes = append(excludes, lx)
		}
	}
	sort.Strings(excludes)
	folders := make([]string, 0, len(lib.Folders))
	for _, f := range lib.Folders {
		folders = append(folders, pathKey(f))
	}
	return fmt.Sprintf("v=%d|t=%s|ex=%v|d=%d|m=%d|r=%s|f=%s|sk=%s",
		DirSnapshotVersion,
		lib.Type,
		lib.Scan.IncludeExtra,
		lib.EffectiveMaxDepth(),
		lib.EffectiveMaxItems(),
		pathKey(root),
		strings.Join(folders, ","),
		strings.Join(excludes, ","),
	)
}

func isUNCPath(p string) bool {
	return strings.HasPrefix(p, `\\`) || strings.HasPrefix(p, "//")
}

func dirMtimeReliable(modTime time.Time, now time.Time, prevScannedMs int64) bool {
	if modTime.IsZero() {
		return false
	}
	nano := modTime.UnixNano()
	if nano <= 0 {
		return false
	}
	// Future clock skew makes directory mtime unsafe to trust.
	if modTime.After(now.Add(2 * time.Second)) {
		return false
	}
	// Coarse 1-second-granularity timestamps within a 2s window of the scan
	// could hide same-second file additions/removals; conservatively fall back.
	if nano%int64(time.Second) == 0 {
		if diff := now.Sub(modTime); diff >= -2*time.Second && diff < 2*time.Second {
			return false
		}
		if prevScannedMs > 0 {
			msDiff := prevScannedMs - modTime.UnixMilli()
			if msDiff < 0 {
				msDiff = -msDiff
			}
			if msDiff < 2000 {
				return false
			}
		}
	}
	return true
}

func sidecarRelPath(s *SidecarStamp) string {
	if s == nil {
		return ""
	}
	return s.RelPath
}

func entryChanged(old, cur Entry) bool {
	if old.Size != cur.Size || old.ModTime != cur.ModTime {
		return true
	}
	if old.HasNfo != cur.HasNfo || old.HasPoster != cur.HasPoster || old.HasBackdrop != cur.HasBackdrop {
		return true
	}
	if !sidecarStampsEqual(old.NfoFiles, cur.NfoFiles) {
		return true
	}
	if !sidecarStampPtrEqual(old.PosterFile, cur.PosterFile) {
		return true
	}
	if !sidecarStampPtrEqual(old.BackdropFile, cur.BackdropFile) {
		return true
	}
	return false
}

func sidecarStampsEqual(a, b []SidecarStamp) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

func sidecarStampPtrEqual(a, b *SidecarStamp) bool {
	if a == nil && b == nil {
		return true
	}
	if a == nil || b == nil {
		return false
	}
	return *a == *b
}

func walkRoot(
	ctx context.Context,
	root string,
	lib store.LocalLibrary,
	prevSnap *RootSnapshot,
	configSig string,
	full bool,
	now time.Time,
	maxDepth, maxItems int,
	totalCount *int,
	seenFiles map[string]bool,
	snap *RootSnapshot,
	st *ScanStatus,
	stats *ScanStats,
	tick func(),
) (bool, error) {
	type dirNode struct {
		absPath    string
		relDir     string
		depth      int
		inExtraDir bool
	}
	type cachedStat struct {
		stamp  SidecarStamp
		exists bool
		err    error
	}

	queue := []dirNode{{absPath: root, relDir: "/", depth: 0}}
	visitedDirs := map[string]bool{}
	dirsTvshow := map[string]SidecarStamp{}
	dirsPoster := map[string]SidecarStamp{}
	dirsBackdrop := map[string]SidecarStamp{}
	parentSidecarStructChanged := map[string]bool{}
	statCache := map[string]cachedStat{}
	excludes := make([]string, 0, len(lib.Scan.ExcludeDirs))
	for _, x := range lib.Scan.ExcludeDirs {
		if lx := strings.ToLower(strings.TrimSpace(x)); lx != "" {
			excludes = append(excludes, lx)
		}
	}

	allowReuseRoot := !full &&
		!isUNCPath(root) &&
		prevSnap != nil &&
		prevSnap.DirSnapVersion == DirSnapshotVersion &&
		prevSnap.ConfigSig == configSig &&
		!prevSnap.Offline &&
		!prevSnap.Truncated &&
		len(prevSnap.Dirs) > 0

	structureChanged := !allowReuseRoot

	statFile := func(p string) (os.FileInfo, error) {
		stats.StatCalls++
		return os.Stat(p)
	}

	statRelSidecar := func(relPath string) (SidecarStamp, bool, error) {
		if c, ok := statCache[relPath]; ok {
			return c.stamp, c.exists, c.err
		}
		abs := filepath.Join(root, filepath.FromSlash(strings.TrimPrefix(relPath, "/")))
		fi, err := statFile(abs)
		if err != nil {
			if os.IsNotExist(err) {
				statCache[relPath] = cachedStat{exists: false}
				return SidecarStamp{}, false, nil
			}
			statCache[relPath] = cachedStat{err: err}
			return SidecarStamp{}, false, err
		}
		s := SidecarStamp{RelPath: relPath, Size: fi.Size(), ModNano: fi.ModTime().UnixNano()}
		statCache[relPath] = cachedStat{stamp: s, exists: true}
		return s, true, nil
	}

	preserveUnreadable := func(relDir string) {
		if prevSnap == nil {
			return
		}
		prefix := relDir
		if prefix != "/" {
			prefix += "/"
		}
		idxMap := map[int]int{}
		for oldIdx, old := range prevSnap.Entries {
			if old.RelDir != relDir && !strings.HasPrefix(old.RelDir, prefix) {
				continue
			}
			pk := pathKey(old.Path)
			if seenFiles[pk] || *totalCount >= maxItems {
				continue
			}
			seenFiles[pk] = true
			newIdx := len(snap.Entries)
			snap.Entries = append(snap.Entries, old)
			idxMap[oldIdx] = newIdx
			*totalCount++
			st.ScannedFiles++
		}
		for dRel, dSnap := range prevSnap.Dirs {
			if dRel != relDir && !strings.HasPrefix(dRel, prefix) {
				continue
			}
			cp := dSnap
			if len(dSnap.EntryIdx) > 0 {
				cp.EntryIdx = make([]int, 0, len(dSnap.EntryIdx))
				for _, oldIdx := range dSnap.EntryIdx {
					if ni, ok := idxMap[oldIdx]; ok {
						cp.EntryIdx = append(cp.EntryIdx, ni)
					}
				}
			}
			snap.Dirs[dRel] = cp
			if mod, ok := prevSnap.DirMods[dRel]; ok {
				snap.DirMods[dRel] = mod
			}
		}
	}

	tryReuseDir := func(cur dirNode, dirInfo os.FileInfo, prevDir DirSnapshot) bool {
		if prevDir.IsBDMV {
			if _, err := statFile(filepath.Join(cur.absPath, "BDMV", "index.bdmv")); err != nil {
				return false
			}
			if len(prevDir.EntryIdx) != 1 || prevDir.EntryIdx[0] < 0 || prevDir.EntryIdx[0] >= len(prevSnap.Entries) {
				return false
			}
			e := prevSnap.Entries[prevDir.EntryIdx[0]]
			if !e.IsBDMV {
				return false
			}
			pk := pathKey(e.Path)
			if seenFiles[pk] {
				snap.DirMods[cur.relDir] = dirInfo.ModTime().UnixMilli()
				snap.Dirs[cur.relDir] = prevDir
				return true
			}
			e.ModTime = dirInfo.ModTime().UnixMilli()
			if len(e.NfoFiles) > 0 {
				nfos := make([]SidecarStamp, len(e.NfoFiles))
				for i, nf := range e.NfoFiles {
					s, exists, err := statRelSidecar(nf.RelPath)
					if err != nil {
						nfos[i] = nf
					} else if !exists {
						return false
					} else {
						nfos[i] = s
					}
				}
				e.NfoFiles = nfos
			}
			if e.PosterFile != nil {
				if s, exists, err := statRelSidecar(e.PosterFile.RelPath); err == nil {
					if !exists {
						return false
					}
					cp := s
					e.PosterFile = &cp
				}
			}
			if e.BackdropFile != nil {
				if s, exists, err := statRelSidecar(e.BackdropFile.RelPath); err == nil {
					if !exists {
						return false
					}
					cp := s
					e.BackdropFile = &cp
				}
			}
			seenFiles[pk] = true
			newIdx := len(snap.Entries)
			snap.Entries = append(snap.Entries, e)
			*totalCount++
			st.ScannedFiles++
			newDir := prevDir
			newDir.EntryIdx = []int{newIdx}
			snap.DirMods[cur.relDir] = dirInfo.ModTime().UnixMilli()
			snap.Dirs[cur.relDir] = newDir
			return true
		}

		// Verify folder-level shared sidecars (tvshow.nfo, poster.jpg, fanart.jpg).
		var tvPtr, postPtr, backPtr *SidecarStamp
		if prevDir.TvshowNfo != nil {
			s, exists, err := statRelSidecar(prevDir.TvshowNfo.RelPath)
			if err == nil && !exists {
				return false
			}
			if err != nil {
				s = *prevDir.TvshowNfo
			}
			cp := s
			tvPtr = &cp
		}
		if prevDir.FolderPoster != nil {
			s, exists, err := statRelSidecar(prevDir.FolderPoster.RelPath)
			if err == nil && !exists {
				return false
			}
			if err != nil {
				s = *prevDir.FolderPoster
			}
			cp := s
			postPtr = &cp
		}
		if prevDir.FolderBackdrop != nil {
			s, exists, err := statRelSidecar(prevDir.FolderBackdrop.RelPath)
			if err == nil && !exists {
				return false
			}
			if err != nil {
				s = *prevDir.FolderBackdrop
			}
			cp := s
			backPtr = &cp
		}

		reusedEntries := make([]Entry, 0, len(prevDir.EntryIdx))
		for _, oldIdx := range prevDir.EntryIdx {
			if oldIdx < 0 || oldIdx >= len(prevSnap.Entries) {
				return false
			}
			e := prevSnap.Entries[oldIdx]
			if seenFiles[pathKey(e.Path)] {
				continue
			}
			fi, err := statFile(e.Path)
			if err != nil {
				if os.IsNotExist(err) {
					return false
				}
			} else {
				if e.IsStrm {
					e.Size = 0
				} else {
					e.Size = fi.Size()
				}
				e.ModTime = fi.ModTime().UnixMilli()
			}
			if len(e.NfoFiles) > 0 {
				nfos := make([]SidecarStamp, len(e.NfoFiles))
				for i, nf := range e.NfoFiles {
					s, exists, err := statRelSidecar(nf.RelPath)
					if err == nil && !exists {
						return false
					}
					if err != nil {
						nfos[i] = nf
					} else {
						nfos[i] = s
					}
				}
				e.NfoFiles = nfos
			}
			if e.PosterFile != nil {
				s, exists, err := statRelSidecar(e.PosterFile.RelPath)
				if err == nil && !exists {
					return false
				}
				if err == nil {
					cp := s
					e.PosterFile = &cp
				}
			}
			if e.BackdropFile != nil {
				s, exists, err := statRelSidecar(e.BackdropFile.RelPath)
				if err == nil && !exists {
					return false
				}
				if err == nil {
					cp := s
					e.BackdropFile = &cp
				}
			}
			reusedEntries = append(reusedEntries, e)
		}

		// Commit atomically after every entry and sidecar verified cleanly.
		entryIdxs := make([]int, 0, len(reusedEntries))
		for _, e := range reusedEntries {
			if *totalCount >= maxItems {
				break
			}
			pk := pathKey(e.Path)
			if seenFiles[pk] {
				continue
			}
			seenFiles[pk] = true
			entryIdxs = append(entryIdxs, len(snap.Entries))
			snap.Entries = append(snap.Entries, e)
			*totalCount++
			st.ScannedFiles++
			tick()
		}
		if tvPtr != nil {
			dirsTvshow[cur.relDir] = *tvPtr
		}
		if postPtr != nil {
			dirsPoster[cur.relDir] = *postPtr
		}
		if backPtr != nil {
			dirsBackdrop[cur.relDir] = *backPtr
		}
		snap.DirMods[cur.relDir] = dirInfo.ModTime().UnixMilli()
		snap.Dirs[cur.relDir] = DirSnapshot{
			ModNano:        dirInfo.ModTime().UnixNano(),
			SubDirs:        slices.Clone(prevDir.SubDirs),
			EntryIdx:       entryIdxs,
			InExtraDir:     cur.inExtraDir,
			TvshowNfo:      tvPtr,
			FolderPoster:   postPtr,
			FolderBackdrop: backPtr,
			DirMtimeValid:  true,
		}
		if cur.depth < maxDepth {
			for _, childName := range prevDir.SubDirs {
				childExtra := cur.inExtraDir || scrape.SidelineFolder(childName)
				if childExtra && !lib.Scan.IncludeExtra {
					continue
				}
				childAbs := filepath.Join(cur.absPath, childName)
				childRel := path.Join(cur.relDir, childName)
				if !strings.HasPrefix(childRel, "/") {
					childRel = "/" + childRel
				}
				queue = append(queue, dirNode{absPath: childAbs, relDir: childRel, depth: cur.depth + 1, inExtraDir: childExtra})
			}
		}
		return true
	}

	for len(queue) > 0 && *totalCount < maxItems {
		if ctx.Err() != nil {
			return true, ctx.Err()
		}
		cur := queue[0]
		queue = queue[1:]

		dk := pathKey(cur.absPath)
		if visitedDirs[dk] {
			continue
		}
		visitedDirs[dk] = true
		st.ScannedDirs++
		tick()

		dirInfo, statErr := statFile(cur.absPath)
		if statErr != nil {
			if !os.IsNotExist(statErr) {
				preserveUnreadable(cur.relDir)
			} else {
				structureChanged = true
			}
			continue
		}
		curModTime := dirInfo.ModTime()
		curModNano := curModTime.UnixNano()
		snap.DirMods[cur.relDir] = curModTime.UnixMilli()

		parentRel := path.Dir(cur.relDir)
		parentStructChanged := cur.relDir != "/" && parentSidecarStructChanged[parentRel]
		if allowReuseRoot && !parentStructChanged {
			if prevDir, ok := prevSnap.Dirs[cur.relDir]; ok &&
				prevDir.InExtraDir == cur.inExtraDir &&
				prevDir.DirMtimeValid &&
				prevDir.ModNano > 0 &&
				curModNano == prevDir.ModNano &&
				dirMtimeReliable(curModTime, now, prevSnap.ScannedAt) {
				if tryReuseDir(cur, dirInfo, prevDir) {
					stats.ReusedDirs++
					continue
				}
				stats.FullFallbackDirs++
			} else if ok {
				stats.FullFallbackDirs++
			}
		}

		// Full enumeration of cur.absPath (new dir, changed dir mtime, full scan,
		// UNC root, unreliable mtime, or parent sidecar structure change).
		structureChanged = true

		// Collapse Blu-ray disc folders into a single item.
		if _, err := statFile(filepath.Join(cur.absPath, "BDMV", "index.bdmv")); err == nil {
			pk := pathKey(cur.absPath)
			var entryIdxs []int
			if !seenFiles[pk] {
				seenFiles[pk] = true
				e := Entry{
					ID:      store.MediaID(cur.absPath),
					Root:    root,
					RelDir:  cur.relDir,
					Path:    cur.absPath,
					Name:    filepath.Base(cur.absPath),
					ModTime: curModTime.UnixMilli(),
					IsBDMV:  true,
				}
				stats.ReadDirs++
				if entries, err := os.ReadDir(cur.absPath); err == nil {
					applyDirSidecars(&e, cur.relDir, entries, "")
				}
				entryIdxs = []int{len(snap.Entries)}
				snap.Entries = append(snap.Entries, e)
				*totalCount++
				st.ScannedFiles++
			}
			snap.Dirs[cur.relDir] = DirSnapshot{
				ModNano:       curModNano,
				EntryIdx:      entryIdxs,
				IsBDMV:        true,
				InExtraDir:    cur.inExtraDir,
				DirMtimeValid: !isUNCPath(root) && dirMtimeReliable(curModTime, now, 0),
			}
			continue
		}

		stats.ReadDirs++
		dirEntries, err := os.ReadDir(cur.absPath)
		if err != nil {
			// Transient read error: preserve previous entries under this folder
			// instead of falsely treating them as removed.
			if !os.IsNotExist(err) {
				preserveUnreadable(cur.relDir)
			}
			continue
		}

		// Build sidecar stamp index for this folder in one pass.
		fileStamps := make(map[string]SidecarStamp, len(dirEntries))
		var subDirs []fs.DirEntry
		var videos []fs.DirEntry
		for _, d := range dirEntries {
			name := d.Name()
			if shouldSkipName(name, cur.relDir, excludes, d.IsDir()) {
				continue
			}
			if d.IsDir() {
				subDirs = append(subDirs, d)
				continue
			}
			var sz, modNano int64
			if fi, err := d.Info(); err == nil {
				sz = fi.Size()
				modNano = fi.ModTime().UnixNano()
			}
			relFile := path.Join(cur.relDir, name)
			if !strings.HasPrefix(relFile, "/") {
				relFile = "/" + relFile
			}
			fileStamps[strings.ToLower(name)] = SidecarStamp{RelPath: relFile, Size: sz, ModNano: modNano}
			if vfs.IsVideoFile(name) {
				videos = append(videos, d)
			}
		}

		dirBaseLower := strings.ToLower(filepath.Base(cur.absPath))
		var folderTvPtr, folderPosterPtr, folderBackdropPtr *SidecarStamp
		if s, ok := fileStamps["tvshow.nfo"]; ok {
			dirsTvshow[cur.relDir] = s
			cp := s
			folderTvPtr = &cp
		}
		if s, ok := firstImageStamp(fileStamps, "poster", "folder", "cover", "movie"); ok {
			dirsPoster[cur.relDir] = s
			cp := s
			folderPosterPtr = &cp
		}
		if s, ok := firstImageStamp(fileStamps, "fanart", "backdrop", "background", "landscape"); ok {
			dirsBackdrop[cur.relDir] = s
			cp := s
			folderBackdropPtr = &cp
		}
		if prevSnap != nil && len(prevSnap.Dirs) > 0 {
			prevDir, hadPrev := prevSnap.Dirs[cur.relDir]
			if !hadPrev ||
				sidecarRelPath(prevDir.TvshowNfo) != sidecarRelPath(folderTvPtr) ||
				sidecarRelPath(prevDir.FolderPoster) != sidecarRelPath(folderPosterPtr) ||
				sidecarRelPath(prevDir.FolderBackdrop) != sidecarRelPath(folderBackdropPtr) {
				parentSidecarStructChanged[cur.relDir] = true
			}
		}

		parentTvshow, hasParentTvshow := SidecarStamp{}, false
		parentPoster, hasParentPoster := SidecarStamp{}, false
		parentBackdrop, hasParentBackdrop := SidecarStamp{}, false
		if cur.relDir != "/" {
			parentTvshow, hasParentTvshow = dirsTvshow[parentRel]
			parentPoster, hasParentPoster = dirsPoster[parentRel]
			parentBackdrop, hasParentBackdrop = dirsBackdrop[parentRel]
		}
		folderTvshow, hasFolderTvshow := dirsTvshow[cur.relDir]
		folderPoster, hasFolderPoster := dirsPoster[cur.relDir]
		folderBackdrop, hasFolderBackdrop := dirsBackdrop[cur.relDir]

		// Count non-extra videos and check if all belong to the same multi-part/multi-version film.
		nonExtraCount := 0
		sameStem := ""
		allSameStem := true
		if !cur.inExtraDir {
			for _, d := range videos {
				if scrape.IsExtra(d.Name()) {
					continue
				}
				nonExtraCount++
				b := strings.TrimSuffix(d.Name(), filepath.Ext(d.Name()))
				stName, _ := scrape.StripPartSuffix(b)
				sl := strings.ToLower(stName)
				if sameStem == "" {
					sameStem = sl
				} else if sl != sameStem {
					allSameStem = false
				}
			}
		}
		_, hasMovieNfo := fileStamps["movie.nfo"]
		_, hasDirNfo := fileStamps[dirBaseLower+".nfo"]
		_, hasDirCD1Nfo := fileStamps[dirBaseLower+"-cd1.nfo"]
		_, hasDirPart1Nfo := fileStamps[dirBaseLower+"-part1.nfo"]
		folderHasMovieNfo := hasMovieNfo || hasDirNfo
		sameFilmFolder := nonExtraCount <= 1 || (allSameStem && sameStem != "") || folderHasMovieNfo || hasDirCD1Nfo || hasDirPart1Nfo

		entryIdxs := make([]int, 0, len(videos))
		for _, d := range videos {
			if *totalCount >= maxItems {
				break
			}
			full := filepath.Join(cur.absPath, d.Name())
			pk := pathKey(full)
			if seenFiles[pk] {
				continue
			}
			seenFiles[pk] = true

			var sz, mod int64
			if fi, err := d.Info(); err == nil {
				sz = fi.Size()
				mod = fi.ModTime().UnixMilli()
			}
			isStrm := vfs.IsStrmFile(d.Name())
			if isStrm {
				sz = 0
			}
			rawBase := strings.TrimSuffix(d.Name(), filepath.Ext(d.Name()))
			base := strings.ToLower(rawBase)

			// Strict disc-part parsing (CD1..CD10, Part1.., Disc1..) vs broader
			// multi-version stem matching for NFO/poster sharing.
			discStem, discLabel, discOrder, isDisc := scrape.ParseDiscPart(rawBase)
			rawStem, partAny := discStem, discLabel
			if !isDisc {
				rawStem, partAny = scrape.StripPartSuffix(rawBase)
			}
			stem := strings.ToLower(rawStem)
			extra := cur.inExtraDir || scrape.IsExtra(d.Name())

			singleFilmDir := sameFilmFolder && !extra
			showContext := hasFolderTvshow || hasParentTvshow

			// Collect exact matched NFO stamps affecting this video.
			var nfos []SidecarStamp
			seenNfo := map[string]bool{}
			addNfo := func(name string) {
				if s, ok := fileStamps[name]; ok && !seenNfo[s.RelPath] {
					seenNfo[s.RelPath] = true
					nfos = append(nfos, s)
				}
			}
			addNfo(base + ".nfo")
			if partAny != "" {
				for _, cand := range []string{
					stem + ".nfo",
					stem + "-cd1.nfo", stem + ".cd1.nfo", stem + "_cd1.nfo", stem + " cd1.nfo",
					stem + "-part1.nfo", stem + "-pt1.nfo", stem + "-disc1.nfo", stem + "-disk1.nfo",
					stem + "-1.nfo", stem + "_1.nfo", stem + "-a.nfo", stem + "_a.nfo",
				} {
					addNfo(cand)
				}
			}
			if singleFilmDir {
				addNfo("movie.nfo")
				addNfo(dirBaseLower + ".nfo")
				addNfo(dirBaseLower + "-cd1.nfo")
				addNfo(dirBaseLower + "-part1.nfo")
			}
			if hasFolderTvshow && !seenNfo[folderTvshow.RelPath] {
				seenNfo[folderTvshow.RelPath] = true
				nfos = append(nfos, folderTvshow)
			}
			if hasParentTvshow && !seenNfo[parentTvshow.RelPath] {
				seenNfo[parentTvshow.RelPath] = true
				nfos = append(nfos, parentTvshow)
			}
			if len(nfos) > 1 {
				sort.Slice(nfos, func(i, j int) bool { return nfos[i].RelPath < nfos[j].RelPath })
			}

			var posterPtr *SidecarStamp
			if s, ok := firstImageStamp(fileStamps, base+"-poster", base+"-cover", base, stem+"-poster", stem+"-cover", stem); ok {
				cp := s
				posterPtr = &cp
			} else if (singleFilmDir || showContext) && hasFolderPoster {
				cp := folderPoster
				posterPtr = &cp
			} else if (singleFilmDir || showContext) && hasParentPoster {
				cp := parentPoster
				posterPtr = &cp
			}

			var backdropPtr *SidecarStamp
			if s, ok := firstImageStamp(fileStamps, base+"-fanart", base+"-backdrop", base+"-landscape", stem+"-fanart", stem+"-backdrop", stem+"-landscape"); ok {
				cp := s
				backdropPtr = &cp
			} else if (singleFilmDir || showContext) && hasFolderBackdrop {
				cp := folderBackdrop
				backdropPtr = &cp
			} else if (singleFilmDir || showContext) && hasParentBackdrop {
				cp := parentBackdrop
				backdropPtr = &cp
			}

			partLabel := ""
			partOrder := 0
			if isDisc {
				partLabel = discLabel
				partOrder = discOrder
			}

			entryIdxs = append(entryIdxs, len(snap.Entries))
			snap.Entries = append(snap.Entries, Entry{
				ID:           store.MediaID(full),
				Root:         root,
				RelDir:       cur.relDir,
				Path:         full,
				Name:         d.Name(),
				Size:         sz,
				ModTime:      mod,
				IsStrm:       isStrm,
				Extra:        extra,
				HasNfo:       len(nfos) > 0,
				HasPoster:    posterPtr != nil,
				HasBackdrop:  backdropPtr != nil,
				NfoFiles:     nfos,
				PosterFile:   posterPtr,
				BackdropFile: backdropPtr,
				PartLabel:    partLabel,
				PartOrder:    partOrder,
			})
			*totalCount++
			st.ScannedFiles++
			tick()
		}

		keptSubDirs := make([]string, 0, len(subDirs))
		for _, d := range subDirs {
			childExtra := cur.inExtraDir || scrape.SidelineFolder(d.Name())
			if childExtra && !lib.Scan.IncludeExtra {
				continue
			}
			keptSubDirs = append(keptSubDirs, d.Name())
			if cur.depth < maxDepth {
				childAbs := filepath.Join(cur.absPath, d.Name())
				childRel := path.Join(cur.relDir, d.Name())
				if !strings.HasPrefix(childRel, "/") {
					childRel = "/" + childRel
				}
				queue = append(queue, dirNode{absPath: childAbs, relDir: childRel, depth: cur.depth + 1, inExtraDir: childExtra})
			}
		}

		snap.Dirs[cur.relDir] = DirSnapshot{
			ModNano:        curModNano,
			SubDirs:        keptSubDirs,
			EntryIdx:       entryIdxs,
			InExtraDir:     cur.inExtraDir,
			TvshowNfo:      folderTvPtr,
			FolderPoster:   folderPosterPtr,
			FolderBackdrop: folderBackdropPtr,
			DirMtimeValid:  !isUNCPath(root) && dirMtimeReliable(curModTime, now, 0),
		}
	}
	return structureChanged, nil
}

func shouldSkipName(name, relDir string, excludes []string, isDir bool) bool {
	if name == "" || strings.HasPrefix(name, ".") || strings.HasPrefix(name, "$") {
		return true
	}
	low := strings.ToLower(name)
	if isDir && builtinSkipDirs[low] {
		return true
	}
	if len(excludes) > 0 && isDir {
		fullRel := strings.ToLower(path.Join(relDir, name))
		for _, ex := range excludes {
			if low == ex || strings.Contains(fullRel, ex) {
				return true
			}
		}
	}
	return false
}

func firstImageStamp(stamps map[string]SidecarStamp, stems ...string) (SidecarStamp, bool) {
	for _, s := range stems {
		if s == "" {
			continue
		}
		for _, ext := range sidecarImageExts {
			if st, ok := stamps[s+ext]; ok {
				return st, true
			}
		}
	}
	return SidecarStamp{}, false
}

func applyDirSidecars(e *Entry, relDir string, entries []fs.DirEntry, base string) {
	stamps := make(map[string]SidecarStamp, len(entries))
	for _, d := range entries {
		if d.IsDir() {
			continue
		}
		var sz, modNano int64
		if fi, err := d.Info(); err == nil {
			sz = fi.Size()
			modNano = fi.ModTime().UnixNano()
		}
		rf := path.Join(relDir, d.Name())
		if !strings.HasPrefix(rf, "/") {
			rf = "/" + rf
		}
		stamps[strings.ToLower(d.Name())] = SidecarStamp{RelPath: rf, Size: sz, ModNano: modNano}
	}
	var nfos []SidecarStamp
	for _, cand := range []string{"movie.nfo", strings.ToLower(e.Name) + ".nfo", base + ".nfo"} {
		if cand == ".nfo" {
			continue
		}
		if s, ok := stamps[cand]; ok {
			nfos = append(nfos, s)
		}
	}
	e.NfoFiles = nfos
	e.HasNfo = len(nfos) > 0
	if s, ok := firstImageStamp(stamps, "poster", "folder", "cover", "movie"); ok {
		cp := s
		e.PosterFile = &cp
		e.HasPoster = true
	}
	if s, ok := firstImageStamp(stamps, "fanart", "backdrop", "background", "landscape"); ok {
		cp := s
		e.BackdropFile = &cp
		e.HasBackdrop = true
	}
}

// tagRootShows computes folder-level show/season/episode/special/bonus grouping
// for one root while distinguishing explicit Season 0 (Specials) from unknown
// seasons and separating bonus extras (NCOP/NCED/Menu/PV/CM/Commentary).
func tagRootShows(entries []Entry, libType string) {
	if len(entries) == 0 || libType == store.LibraryTypeMovie || libType == store.LibraryTypeVR {
		return
	}

	// Group non-extra non-BDMV videos by directory to run ParseFolder.
	byDir := map[string][]int{}
	for i := range entries {
		e := &entries[i]
		e.ShowDir, e.ShowName, e.ShowSeason = "", "", false
		e.SeasonSet, e.Category = false, ""
		if e.Extra || e.IsBDMV {
			continue
		}
		if scrape.IsShowBonus(e.Name, e.RelDir) {
			e.Category = "bonus"
			continue
		}
		byDir[e.RelDir] = append(byDir[e.RelDir], i)
	}

	guesses := make([]scrape.Guess, len(entries))
	for _, idxs := range byDir {
		paths := make([]string, len(idxs))
		for j, i := range idxs {
			paths[j] = entries[i].Path
		}
		for j, g := range scrape.ParseFolder(paths) {
			guesses[idxs[j]] = g
			entries[idxs[j]].Season = g.Season
			entries[idxs[j]].SeasonSet = g.SeasonSet || g.Season > 0
			entries[idxs[j]].Episode = g.Episode
		}
	}

	type showGroup struct {
		idxs         []int
		bonusIdxs    []int
		numbered     int
		titles       map[string]bool
		packs        map[string]bool
		named        bool // inside season/specials folders
		season       bool // show folder itself is a season dir
		hasTvNfo     bool
		hasTvshowNfo bool
	}
	groups := map[string]*showGroup{}
	place := func(dir string, i int, named, season bool, pack string, forcedSeason int, hasForcedSeason bool) {
		g := groups[dir]
		if g == nil {
			g = &showGroup{titles: map[string]bool{}, packs: map[string]bool{}}
			groups[dir] = g
		}
		if entries[i].Category == "bonus" {
			g.bonusIdxs = append(g.bonusIdxs, i)
			g.named = g.named || named
			return
		}
		g.idxs = append(g.idxs, i)
		g.named = g.named || named
		g.season = g.season || season
		if pack != "" {
			g.packs[pack] = true
		}
		if hasForcedSeason {
			if forcedSeason == 0 {
				// Inside Specials/SPs/OVA folder: Season 0 is explicit unless file itself explicitly states S01+.
				if !(entries[i].SeasonSet && entries[i].Season > 0) {
					entries[i].Season = 0
					entries[i].SeasonSet = true
				}
			} else {
				entries[i].Season = forcedSeason
				entries[i].SeasonSet = true
			}
		}
		if guesses[i].Episode > 0 {
			g.numbered++
			if t := scrape.TitleKey(guesses[i].Title); t != "" {
				g.titles[t] = true
			}
		}
		if entries[i].HasNfo {
			g.hasTvNfo = true
			for _, nf := range entries[i].NfoFiles {
				if strings.EqualFold(path.Base(nf.RelPath), "tvshow.nfo") {
					g.hasTvshowNfo = true
					break
				}
			}
		}
	}

	strictTV := libType == store.LibraryTypeTV || libType == store.LibraryTypeAnime
	for i := range entries {
		e := &entries[i]
		if e.Extra || e.IsBDMV {
			continue
		}
		dir := path.Clean("/" + strings.Trim(e.RelDir, "/"))
		if dir == "/" {
			continue // loose files at root
		}
		up := path.Dir(dir)
		sNum, pack, isSeason := scrape.SeasonFolder(path.Base(dir))
		switch {
		case isSeason && up != "/":
			// Handle nested "<Show>/<Season Dir>/SPs" (common in VCB-Studio releases):
			// if up itself is a season/pack dir and has a parent show dir, group under show root.
			if _, _, upIsSeason := scrape.SeasonFolder(path.Base(up)); upIsSeason && path.Dir(up) != "/" && sNum == 0 && pack == "" {
				place(path.Dir(up), i, true, false, "", 0, true)
			} else {
				place(up, i, true, false, pack, sNum, true)
			}
		case isSeason:
			place(dir, i, true, true, "", sNum, true)
		default:
			place(dir, i, false, false, "", 0, false)
		}
	}

	for dir, g := range groups {
		if len(g.packs) > 1 {
			continue
		}
		if strictTV {
			// In TV/Anime libraries, even a 1-episode ongoing show folder counts as a show.
			if !g.named && g.numbered == 0 && len(g.idxs) < 2 && !g.hasTvNfo {
				continue
			}
		} else {
			// Mixed library: group folders explicitly marked with tvshow.nfo (>=2 videos)
			// or folders with clear episode numbering so movie collections don't collapse.
			if !(g.hasTvshowNfo && len(g.idxs) >= 2) && (g.numbered == 0 || g.numbered*2 < len(g.idxs) || (!g.named && (len(g.idxs) < 2 || len(g.titles) > 1))) {
				continue
			}
		}
		name := path.Base(dir)
		for _, i := range g.idxs {
			entries[i].ShowDir = dir
			entries[i].ShowName = name
			entries[i].ShowSeason = g.season
			isSpec := (entries[i].SeasonSet && entries[i].Season == 0) || scrape.IsSpecialItem(entries[i].Name, entries[i].RelDir)
			if isSpec && !(entries[i].SeasonSet && entries[i].Season > 0) {
				entries[i].Season = 0
				entries[i].SeasonSet = true
				entries[i].Category = "special"
			} else {
				if !entries[i].SeasonSet && entries[i].Season == 0 && entries[i].Episode > 0 {
					entries[i].Season = 1
				}
				entries[i].Category = "main"
			}
		}
		for _, i := range g.bonusIdxs {
			entries[i].ShowDir = dir
			entries[i].ShowName = name
			entries[i].ShowSeason = g.season
			entries[i].Season = 0
			entries[i].Episode = 0
			entries[i].Category = "bonus"
		}
	}
}

func countScanUnits(entries []Entry, lib store.LocalLibrary) int {
	shows := map[string]bool{}
	stackKeys := discStackKeys(entries)
	discGroups := map[string]bool{}
	count := 0
	for _, e := range entries {
		if e.Extra && !lib.Scan.IncludeExtra {
			continue
		}
		if e.ShowDir != "" && lib.Type != store.LibraryTypeMovie && lib.Type != store.LibraryTypeVR {
			if e.Category == "bonus" || scrape.IsShowBonus(e.Name, e.RelDir) {
				continue
			}
			k := showFallbackKey(e)
			if !shows[k] {
				shows[k] = true
				count++
			}
			continue
		}
		if gk := stackKeys[e.Path]; gk != "" {
			if !discGroups[gk] {
				discGroups[gk] = true
				count++
			}
			continue
		}
		count++
	}
	return count
}

func pathKey(p string) string {
	s := strings.TrimRight(strings.ReplaceAll(strings.TrimSpace(p), `\`, "/"), "/")
	if runtime.GOOS == "windows" || (len(s) >= 2 && s[1] == ':') || strings.HasPrefix(s, "//") {
		return strings.ToLower(s)
	}
	return s
}

func showFallbackKey(e Entry) string {
	if !e.ShowSeason && e.ShowName != "" {
		return "dir:" + strings.ToLower(strings.TrimSpace(e.ShowName))
	}
	return "dir:" + pathKey(e.Root) + "|" + strings.ToLower(e.ShowDir)
}
