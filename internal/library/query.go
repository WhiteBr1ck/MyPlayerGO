package library

import (
	"cmp"
	"hash/fnv"
	"path/filepath"
	"slices"
	"sort"
	"strconv"
	"strings"
	"unicode"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

const defaultPageLimit = 120

// AllEntries flattens all entries across all roots of idx.
func (idx *Index) AllEntries() []Entry {
	if idx == nil || len(idx.Roots) == 0 {
		return nil
	}
	total := 0
	for _, r := range idx.Roots {
		total += len(r.Entries)
	}
	out := make([]Entry, 0, total)
	// Deterministic root iteration order.
	keys := make([]string, 0, len(idx.Roots))
	for k := range idx.Roots {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		out = append(out, idx.Roots[k].Entries...)
	}
	return out
}

// OfflineRoots returns the configured roots marked offline in idx.
func (idx *Index) OfflineRoots() []string {
	if idx == nil {
		return nil
	}
	var out []string
	for _, r := range idx.Roots {
		if r.Offline {
			out = append(out, r.Root)
		}
	}
	sort.Strings(out)
	return out
}

// ToMediaItem converts an indexed Entry into a playable vfs.MediaItem.
func ToMediaItem(lib store.LocalLibrary, e Entry) vfs.MediaItem {
	m := vfs.BuildMediaItemFromPath(e.Path, e.Name, e.Size, "local", "", "", e.IsBDMV)
	m.ID = e.ID
	m.ModTime = e.ModTime
	m.Library = lib.Name
	m.LibraryPath = e.Root
	m.Dir = e.RelDir
	m.Extra = e.Extra
	if e.ShowDir != "" {
		m.ShowPath = e.ShowDir
		m.ShowSeason = e.ShowSeason
	}
	if e.Episode > 0 && (e.Season > 0 || (e.SeasonSet && e.Season == 0)) {
		m.EpisodeLabel = formatEpisodeCode(e.Season, e.Episode)
	}
	switch lib.Type {
	case store.LibraryTypeMovie:
		m.Kind = "movie"
	case store.LibraryTypeTV:
		m.Kind = "series"
	case store.LibraryTypeAnime:
		m.Kind = "anime"
	}
	return m
}

func formatEpisodeCode(season, episode int) string {
	s := strconv.Itoa(season)
	if season < 10 {
		s = "0" + s
	}
	e := strconv.Itoa(episode)
	if episode < 10 {
		e = "0" + e
	}
	return "S" + s + "E" + e
}

type assembledShow struct {
	key            string
	title          string
	orig           string
	year           int
	releaseDate    string
	rating         float64
	poster         string
	backdrop       string
	genres         []string
	tags           []string
	actors         []string
	addedAt        int64
	matched        bool
	favorite       bool
	mainCount      int
	mainWatched    int
	mainIDs        []string
	specialCount   int
	specialWatched int
	specialIDs     []string
	progress       float64
	showPath       string
	seasons        map[int]bool
	roots          []string
	eps            []ShowEpisode
	extras         []ShowEpisode
	conflictCount  int
}

// discStackKeys keeps mixed file formats together unless a disc number
// repeats. In that case separate editions by extension. Ambiguous editions
// stay unstacked so duplicate copies never count toward movie completion.
func discStackKeys(entries []Entry) map[string]string {
	type disc struct {
		path, ext string
		number    int
	}
	groups := make(map[string][]disc)
	for _, e := range entries {
		if e.Extra || e.IsBDMV {
			continue
		}
		ext := filepath.Ext(e.Name)
		stem, _, n, ok := scrape.ParseDiscPart(strings.TrimSuffix(e.Name, ext))
		if !ok {
			continue
		}
		key := pathKey(e.Root) + "|" + strings.ToLower(e.RelDir) + "|" + strings.ToLower(stem)
		groups[key] = append(groups[key], disc{e.Path, strings.ToLower(ext), n})
	}
	unique := func(ds []disc) bool {
		seen := map[int]bool{}
		for _, d := range ds {
			if seen[d.number] {
				return false
			}
			seen[d.number] = true
		}
		return true
	}
	keys := make(map[string]string)
	assign := func(key string, ds []disc) {
		for _, d := range ds {
			keys[d.path] = key
		}
	}
	for k, ds := range groups {
		if len(ds) < 2 {
			continue
		}
		if unique(ds) {
			assign(k, ds)
			continue
		}
		byExt := map[string][]disc{}
		for _, d := range ds {
			byExt[d.ext] = append(byExt[d.ext], d)
		}
		for ext, version := range byExt {
			if len(version) > 1 && unique(version) {
				assign(k+"|"+ext, version)
			}
		}
	}
	return keys
}

// MovieDiscIDs returns the stable membership of an indexed local movie.
// It never probes a mount or resolves the URL inside a STRM.
func (idx *Index) MovieDiscIDs(p string) (string, []string) {
	if idx == nil {
		return "", nil
	}
	dir := pathKey(filepath.Dir(p))
	var entries []Entry
	var target, targetID string
	want := pathKey(p)
	for _, root := range idx.Roots {
		for i := range root.Entries {
			e := &root.Entries[i]
			if e.ShowDir != "" || pathKey(filepath.Dir(e.Path)) != dir {
				continue
			}
			entries = append(entries, *e)
			if pathKey(e.Path) == want {
				target, targetID = e.Path, e.ID
			}
		}
	}
	if target == "" {
		return "", nil
	}
	keys := discStackKeys(entries)
	k := keys[target]
	if k == "" {
		return "", nil
	}
	var ids []string
	for _, e := range entries {
		if keys[e.Path] == k {
			ids = append(ids, e.ID)
		}
	}
	sort.Strings(ids)
	return targetID, ids
}

type movieCandidate struct {
	entry     Entry
	item      vfs.MediaItem
	meta      MetaSnapshot
	discStem  string
	discLabel string
	discOrder int
	isDisc    bool
	progress  float64
	playedAt  int64
	watched   bool
	favorite  bool
}

func inSidelineDir(relDir string) bool {
	for _, seg := range strings.Split(strings.ReplaceAll(relDir, `\`, "/"), "/") {
		seg = strings.TrimSpace(seg)
		if seg != "" && scrape.SidelineFolder(seg) {
			return true
		}
	}
	return false
}

// Keep guest appearances from later episodes and discs without modifying cached metadata.
func mergeActors(names, cast []string) []string {
	for _, name := range cast {
		name = strings.TrimSpace(name)
		if name != "" && !slices.ContainsFunc(names, func(n string) bool { return strings.EqualFold(n, name) }) {
			names = append(names, name)
		}
	}
	return names
}

func buildCards(lib store.LocalLibrary, idx *Index, ctx QueryContext) ([]Card, map[string]*assembledShow, int) {
	if idx == nil {
		return []Card{}, map[string]*assembledShow{}, 0
	}
	entries := idx.AllEntries()
	cards := make([]Card, 0, len(entries))
	shows := map[string]*assembledShow{}
	showOrder := []string{}
	movieSingles := make([]movieCandidate, 0, len(entries))
	stackKeys := discStackKeys(entries)
	discGroups := map[string][]movieCandidate{}
	discOrder := []string{}
	totalFiles := 0

	metaOf := ctx.MetaOf
	if metaOf == nil {
		metaOf = func(string) MetaSnapshot { return MetaSnapshot{} }
	}
	progressOf := func(id, p string) float64 {
		if ctx.Progress == nil {
			return 0
		}
		if v := ctx.Progress[id]; v > 0 {
			return v
		}
		return ctx.Progress[pathKey(p)]
	}
	playedAtOf := func(id, p string) int64 {
		if ctx.PlayedAt == nil {
			return 0
		}
		if v := ctx.PlayedAt[id]; v > 0 {
			return v
		}
		return ctx.PlayedAt[pathKey(p)]
	}

	canGroupShows := lib.Type != store.LibraryTypeMovie && lib.Type != store.LibraryTypeVR

	for _, e := range entries {
		if (e.Extra || inSidelineDir(e.RelDir)) && !lib.Scan.IncludeExtra {
			continue
		}
		totalFiles++
		item := ToMediaItem(lib, e)
		m := metaOf("local|" + e.Path)

		isShow := false
		if canGroupShows {
			if m.Found && m.Kind == "movie" && m.Source != "local" && m.Episode == 0 {
				// Explicitly matched as a movie (e.g. an anime theatrical film matched
				// via Bangumi/TMDB or manual Fix Match): display as a standalone movie
				// card instead of wrapping it inside a 1-episode TV show page.
				isShow = false
			} else if lib.Type == store.LibraryTypeTV || lib.Type == store.LibraryTypeAnime {
				isShow = e.ShowDir != "" || m.Kind == "tv" || e.Episode > 0 || e.Category == "bonus" || e.Category == "special"
			} else {
				// mixed: group folders marked as shows or files explicitly matched as TV
				// (e.g. a tvshow.nfo folder whose episodes omit episode numbers).
				isShow = e.ShowDir != "" || (m.Found && m.Kind == "tv" && m.Source != "local")
			}
		}

		if isShow {
			var sk string
			if m.Found && m.Kind == "tv" && m.WorkKey != "" {
				sk = "work:" + m.WorkKey
			} else if e.ShowDir != "" {
				sk = showFallbackKey(e)
			} else if m.Found && m.Title != "" {
				sk = "title:" + strings.ToLower(m.Title)
			} else {
				sk = "file:" + e.ID
			}
			sh := shows[sk]
			if sh == nil {
				sh = &assembledShow{
					key:      sk,
					title:    cmp.Or(e.ShowName, item.Title),
					showPath: cmp.Or(e.ShowDir, e.RelDir),
					seasons:  map[int]bool{},
				}
				shows[sk] = sh
				showOrder = append(showOrder, sk)
			}
			if !slices.Contains(sh.roots, e.Root) {
				sh.roots = append(sh.roots, e.Root)
			}

			// Separate bonus extras (NCOP, NCED, Menu, PV, CM, Commentary, etc.)
			// from main episodes and real OVA/Specials. Works for both new scans
			// and existing persisted v3 indexes.
			isBonus := e.Category == "bonus" || scrape.IsShowBonus(e.Name, e.RelDir)
			if isBonus {
				item.Extra = true
				sh.extras = append(sh.extras, ShowEpisode{
					Item:     item,
					Season:   0,
					Episode:  0,
					Category: "bonus",
				})
				continue
			}

			// Determine Season & Episode without coercing explicit Season 0 Specials into Season 1.
			season := e.Season
			episode := e.Episode
			seasonKnown := e.SeasonSet || e.Season > 0
			// Backward-compat for v3 snapshots where SeasonSet was not yet recorded.
			if !seasonKnown && scrape.IsSpecialItem(e.Name, e.RelDir) {
				season = 0
				seasonKnown = true
			}
			if m.Found && m.Kind == "tv" {
				if m.Season > 0 {
					season = m.Season
					seasonKnown = true
				} else if m.SeasonZero {
					season = 0
					seasonKnown = true
				}
				if m.Episode > 0 {
					episode = m.Episode
				}
			}
			if !seasonKnown && season == 0 && episode > 0 {
				season = 1
			}

			cat := "main"
			if season == 0 && (seasonKnown || e.Category == "special" || scrape.IsSpecialItem(e.Name, e.RelDir)) {
				cat = "special"
			}
			if episode > 0 && (season > 0 || cat == "special") {
				item.EpisodeLabel = formatEpisodeCode(season, episode)
			}
			sh.eps = append(sh.eps, ShowEpisode{
				Item:     item,
				Season:   season,
				Episode:  episode,
				Category: cat,
			})
			if e.ModTime > sh.addedAt {
				sh.addedAt = e.ModTime
			}
			isWatched := ctx.Watched[item.ID]
			if season > 0 {
				sh.seasons[season] = true
				sh.mainCount++
				sh.mainIDs = append(sh.mainIDs, item.ID)
				if isWatched {
					sh.mainWatched++
				}
			} else {
				sh.specialCount++
				sh.specialIDs = append(sh.specialIDs, item.ID)
				if isWatched {
					sh.specialWatched++
				}
			}
			if ctx.Favorites[item.ID] {
				sh.favorite = true
			}
			if pr := progressOf(item.ID, item.Path); pr > sh.progress {
				sh.progress = pr
			}
			if m.Found && m.Source != "local" {
				sh.matched = true
			}
			if m.Found {
				if ctx.ShowScrapedTitle && m.Title != "" && (sh.poster == "" || sh.title == e.ShowName || sh.title == item.Title) {
					sh.title = m.Title
				}
				if sh.orig == "" && m.OriginalTitle != "" {
					sh.orig = m.OriginalTitle
				}
				if sh.year == 0 && m.Year > 0 {
					sh.year = m.Year
				}
				if sh.releaseDate == "" && m.ReleaseDate != "" {
					sh.releaseDate = m.ReleaseDate
				}
				if sh.rating == 0 && m.Rating > 0 {
					sh.rating = m.Rating
				}
				if sh.poster == "" && m.PosterURL != "" {
					sh.poster = m.PosterURL
				}
				if sh.backdrop == "" && m.BackdropURL != "" {
					sh.backdrop = m.BackdropURL
				}
				if len(sh.genres) == 0 && len(m.Genres) > 0 {
					sh.genres = m.Genres
				}
				if len(sh.tags) == 0 && len(m.Tags) > 0 {
					sh.tags = m.Tags
				}
				sh.actors = mergeActors(sh.actors, m.Actors)
			}
			continue
		}

		// Movie / standalone video entry: check strict explicit multi-disc pattern
		// (same directory + same base stem after stripping CD1..CD10 / Part1.. / Disc1..).
		rawBase := strings.TrimSuffix(e.Name, filepath.Ext(e.Name))
		discStem, discLabel, discOrderNum, isDisc := scrape.ParseDiscPart(rawBase)
		mc := movieCandidate{
			entry:     e,
			item:      item,
			meta:      m,
			discStem:  discStem,
			discLabel: discLabel,
			discOrder: discOrderNum,
			isDisc:    isDisc,
			progress:  progressOf(item.ID, item.Path),
			playedAt:  playedAtOf(item.ID, item.Path),
			watched:   ctx.Watched[item.ID],
			favorite:  ctx.Favorites[item.ID],
		}
		if gk := stackKeys[e.Path]; gk != "" {
			if _, exists := discGroups[gk]; !exists {
				discOrder = append(discOrder, gk)
			}
			discGroups[gk] = append(discGroups[gk], mc)
		} else {
			movieSingles = append(movieSingles, mc)
		}
	}

	// Emit standalone movies.
	for _, mc := range movieSingles {
		cards = append(cards, buildSingleMovieCard(mc, ctx.ShowScrapedTitle))
	}

	// Emit multi-CD movie stacks (only aggregate when >= 2 discs share the exact
	// same directory and base stem; lone CD1 files remain standalone cards).
	for _, gk := range discOrder {
		group := discGroups[gk]
		if len(group) == 1 {
			cards = append(cards, buildSingleMovieCard(group[0], ctx.ShowScrapedTitle))
			continue
		}
		cards = append(cards, buildMultiDiscMovieCard(gk, group, ctx.ShowScrapedTitle))
	}

	for _, sk := range showOrder {
		sh := shows[sk]
		if len(sh.eps) == 0 && len(sh.extras) == 0 {
			continue
		}
		sortEpisodes(sh.eps)
		sortExtras(sh.extras)
		sh.conflictCount = markEpisodeConflicts(sh.eps)

		var firstItem vfs.MediaItem
		if len(sh.eps) > 0 {
			firstItem = sh.eps[0].Item
		} else {
			firstItem = sh.extras[0].Item
		}
		if sh.backdrop == "" {
			if m := metaOf("local|" + firstItem.Path); m.Found {
				sh.backdrop = cmp.Or(m.BackdropURL, m.StillURL)
			}
		}
		sample := firstItem
		if sh.poster != "" {
			sample.PosterURL = sh.poster
		}
		if sh.backdrop != "" {
			sample.BackdropURL = sh.backdrop
		}

		// Main episodes drive EpisodeCount, WatchedCount, EpisodeIDs and whole-show Watched;
		// only fall back to specials when a show has no numbered main episodes.
		epCount, watchedCount, epIDs := sh.mainCount, sh.mainWatched, sh.mainIDs
		if epCount == 0 {
			epCount, watchedCount, epIDs = len(sh.eps), sh.specialWatched, sh.specialIDs
		}
		allWatched := epCount > 0 && watchedCount >= epCount

		cards = append(cards, Card{
			Kind:          "show",
			Key:           sh.key,
			Title:         sh.title,
			OriginalTitle: sh.orig,
			Year:          sh.year,
			ReleaseDate:   sh.releaseDate,
			Rating:        sh.rating,
			PosterURL:     sh.poster,
			BackdropURL:   sh.backdrop,
			Genres:        sh.genres,
			Tags:          sh.tags,
			Actors:        sh.actors,
			AddedAt:       sh.addedAt,
			Matched:       sh.matched,
			Watched:       allWatched,
			Favorite:      sh.favorite,
			Progress:      sh.progress,
			ShowPath:      sh.showPath,
			EpisodeCount:  epCount,
			SpecialCount:  sh.specialCount,
			ExtraCount:    len(sh.extras),
			WatchedCount:  watchedCount,
			SeasonCount:   len(sh.seasons),
			Sample:        &sample,
			EpisodeIDs:    epIDs,
			RootFolders:   sh.roots,
		})
	}
	return cards, shows, totalFiles
}

func buildSingleMovieCard(mc movieCandidate, showScraped bool) Card {
	item := mc.item
	m := mc.meta
	title := item.Title
	orig := item.OriginalTitle
	year := item.Year
	var releaseDate string
	var rating float64
	var genres, tags, actors []string
	var poster, backdrop string
	matched := false
	if m.Found {
		matched = m.Source != "local"
		if showScraped && m.Title != "" {
			title = m.Title
		}
		if m.OriginalTitle != "" {
			orig = m.OriginalTitle
		}
		if m.Year > 0 {
			year = m.Year
		}
		releaseDate = m.ReleaseDate
		rating = m.Rating
		genres = m.Genres
		tags = m.Tags
		actors = m.Actors
		poster = m.PosterURL
		backdrop = cmp.Or(m.BackdropURL, m.StillURL)
		if poster != "" {
			item.PosterURL = poster
		}
		if backdrop != "" {
			item.BackdropURL = backdrop
		}
	}
	item.Progress = mc.progress
	item.Watched = mc.watched
	itCopy := item
	partLabel := mc.entry.PartLabel
	if partLabel == "" && mc.isDisc {
		partLabel = mc.discLabel
	}
	return Card{
		Kind:          "movie",
		Key:           item.ID,
		Title:         title,
		OriginalTitle: orig,
		Year:          year,
		ReleaseDate:   releaseDate,
		PartLabel:     partLabel,
		Rating:        rating,
		PosterURL:     poster,
		BackdropURL:   backdrop,
		Genres:        genres,
		Tags:          tags,
		Actors:        actors,
		AddedAt:       mc.entry.ModTime,
		Matched:       matched,
		Watched:       mc.watched,
		Favorite:      mc.favorite,
		Progress:      mc.progress,
		Item:          &itCopy,
		RootFolders:   []string{mc.entry.Root},
	}
}

func buildMultiDiscMovieCard(gk string, group []movieCandidate, showScraped bool) Card {
	// Numeric disc ordering: CD1, CD2, ..., CD9, CD10 (handles missing discs cleanly).
	sort.SliceStable(group, func(i, j int) bool {
		if group[i].discOrder != group[j].discOrder {
			return group[i].discOrder < group[j].discOrder
		}
		return naturalLess(group[i].entry.Name, group[j].entry.Name)
	})

	// Pick best metadata across discs (preferring the first matched disc).
	title := group[0].discStem
	if title == "" {
		title = group[0].item.Title
	}
	orig := group[0].item.OriginalTitle
	year := group[0].item.Year
	var releaseDate string
	var rating float64
	var genres, tags, actors []string
	var poster, backdrop string
	matched := false
	favorite := false
	var addedAt int64
	watchedCount := 0

	for _, mc := range group {
		if mc.entry.ModTime > addedAt {
			addedAt = mc.entry.ModTime
		}
		if mc.favorite {
			favorite = true
		}
		if mc.watched {
			watchedCount++
		}
		m := mc.meta
		if !m.Found {
			continue
		}
		if m.Source != "local" {
			matched = true
			if showScraped && m.Title != "" && (poster == "" || title == group[0].discStem || title == group[0].item.Title) {
				title = m.Title
			}
		}
		if orig == "" && m.OriginalTitle != "" {
			orig = m.OriginalTitle
		}
		if year == 0 && m.Year > 0 {
			year = m.Year
		}
		if releaseDate == "" && m.ReleaseDate != "" {
			releaseDate = m.ReleaseDate
		}
		if rating == 0 && m.Rating > 0 {
			rating = m.Rating
		}
		if poster == "" && m.PosterURL != "" {
			poster = m.PosterURL
		}
		if backdrop == "" && cmp.Or(m.BackdropURL, m.StillURL) != "" {
			backdrop = cmp.Or(m.BackdropURL, m.StillURL)
		}
		if len(genres) == 0 && len(m.Genres) > 0 {
			genres = m.Genres
		}
		if len(tags) == 0 && len(m.Tags) > 0 {
			tags = m.Tags
		}
		actors = mergeActors(actors, m.Actors)
	}

	parts := make([]MoviePart, 0, len(group))
	for _, mc := range group {
		it := mc.item
		it.Progress = mc.progress
		it.Watched = mc.watched
		if poster != "" && it.PosterURL == "" {
			it.PosterURL = poster
		}
		if backdrop != "" && it.BackdropURL == "" {
			it.BackdropURL = backdrop
		}
		parts = append(parts, MoviePart{
			Label:    mc.discLabel,
			Order:    mc.discOrder,
			Item:     it,
			Watched:  mc.watched,
			Progress: mc.progress,
			PlayedAt: mc.playedAt,
		})
	}

	// Cross-disc resume target:
	// 1) Most recently played in-progress disc (0.02 < progress < 0.95 and not watched)
	// 2) Next unwatched disc after the last watched disc (or first unwatched disc)
	// 3) First disc (CD1)
	resumePart := 0
	var bestPlayedAt int64 = -1
	inProgressIdx := -1
	for i, p := range parts {
		if !p.Watched && p.Progress > 0.02 && p.Progress < 0.95 {
			if inProgressIdx < 0 || p.PlayedAt > bestPlayedAt {
				inProgressIdx = i
				bestPlayedAt = p.PlayedAt
			}
		}
	}
	if inProgressIdx >= 0 {
		resumePart = inProgressIdx
	} else if watchedCount > 0 && watchedCount < len(parts) {
		lastWatched := -1
		for i, p := range parts {
			if p.Watched {
				lastWatched = i
			}
		}
		foundNext := false
		for i := lastWatched + 1; i < len(parts); i++ {
			if !parts[i].Watched {
				resumePart = i
				foundNext = true
				break
			}
		}
		if !foundNext {
			for i, p := range parts {
				if !p.Watched {
					resumePart = i
					break
				}
			}
		}
	}

	// Whole-movie watched triggers ONLY when every disc is finished.
	allWatched := len(parts) > 0 && watchedCount >= len(parts)
	overallProgress := 0.0
	if !allWatched && len(parts) > 0 {
		activeProg := 0.0
		if inProgressIdx >= 0 {
			activeProg = parts[inProgressIdx].Progress
		}
		if watchedCount > 0 || activeProg > 0.02 {
			overallProgress = (float64(watchedCount) + activeProg) / float64(len(parts))
			if overallProgress > 0.94 {
				overallProgress = 0.94
			}
		}
	}

	primaryItem := parts[0].Item
	primaryItem.Title = title
	if orig != "" {
		primaryItem.OriginalTitle = orig
	}
	if year > 0 {
		primaryItem.Year = year
	}
	if poster != "" {
		primaryItem.PosterURL = poster
	}
	if backdrop != "" {
		primaryItem.BackdropURL = backdrop
	}
	primaryItem.Progress = overallProgress
	primaryItem.Watched = allWatched

	return Card{
		Kind:          "movie",
		Key:           "parts:" + gk,
		Title:         title,
		OriginalTitle: orig,
		Year:          year,
		ReleaseDate:   releaseDate,
		PartCount:     len(parts),
		Parts:         parts,
		ResumePart:    resumePart,
		Rating:        rating,
		PosterURL:     poster,
		BackdropURL:   backdrop,
		Genres:        genres,
		Tags:          tags,
		Actors:        actors,
		AddedAt:       addedAt,
		Matched:       matched,
		Watched:       allWatched,
		WatchedCount:  watchedCount,
		Favorite:      favorite,
		Progress:      overallProgress,
		Item:          &primaryItem,
		RootFolders:   []string{group[0].entry.Root},
	}
}

func sortEpisodes(eps []ShowEpisode) {
	sort.SliceStable(eps, func(i, j int) bool {
		a, b := eps[i], eps[j]
		if a.Season != b.Season {
			// Specials (season 0) appear after numbered seasons.
			return b.Season == 0 || (a.Season != 0 && a.Season < b.Season)
		}
		if a.Episode != b.Episode {
			return a.Episode < b.Episode
		}
		return naturalLess(a.Item.Path, b.Item.Path)
	})
}

func sortExtras(extras []ShowEpisode) {
	sort.SliceStable(extras, func(i, j int) bool {
		return naturalLess(extras[i].Item.Path, extras[j].Item.Path)
	})
}

// markEpisodeConflicts flags files that share the same (Season, Episode) number
// without dropping any file or modifying source NFOs. Returns the number of
// colliding episode slots.
func markEpisodeConflicts(eps []ShowEpisode) int {
	counts := map[[2]int]int{}
	for _, e := range eps {
		if e.Episode <= 0 {
			continue
		}
		counts[[2]int{e.Season, e.Episode}]++
	}
	conflicts := 0
	counted := map[[2]int]bool{}
	for i := range eps {
		if eps[i].Episode <= 0 {
			continue
		}
		k := [2]int{eps[i].Season, eps[i].Episode}
		if counts[k] > 1 {
			eps[i].Conflict = true
			if !counted[k] {
				counted[k] = true
				conflicts++
			}
		}
	}
	return conflicts
}

// LibrarySnapshot is a read-only pre-assembled snapshot of a library's cards,
// shows, facets, total indexed file count, and offline roots. Once returned by
// BuildSnapshot, it is never mutated and may be safely shared across queries.
type LibrarySnapshot struct {
	cards        []Card
	shows        map[string]*assembledShow
	facets       Facets
	totalFiles   int
	offlineRoots []string
}

// BuildSnapshot constructs an immutable LibrarySnapshot from lib, idx, and ctx.
func BuildSnapshot(lib store.LocalLibrary, idx *Index, ctx QueryContext) *LibrarySnapshot {
	cards, shows, totalFiles := buildCards(lib, idx, ctx)
	return &LibrarySnapshot{
		cards:        cards,
		shows:        shows,
		facets:       buildFacets(lib, cards),
		totalFiles:   totalFiles,
		offlineRoots: idx.OfflineRoots(),
	}
}

func buildFacets(lib store.LocalLibrary, cards []Card) Facets {
	genreSet := map[string]bool{}
	yearSet := map[int]bool{}
	actorCount := map[string]int{}
	actorDisplay := map[string]string{}
	for _, c := range cards {
		for _, g := range c.Genres {
			if g = strings.TrimSpace(g); g != "" {
				genreSet[g] = true
			}
		}
		if len(c.Actors) > 0 {
			seenCard := map[string]bool{}
			for _, a := range c.Actors {
				if a = strings.TrimSpace(a); a == "" {
					continue
				}
				k := strings.ToLower(a)
				if !seenCard[k] {
					seenCard[k] = true
					actorCount[k]++
					if _, exists := actorDisplay[k]; !exists {
						actorDisplay[k] = a
					}
				}
			}
		}
		if c.Year > 0 {
			yearSet[c.Year] = true
		}
	}
	genres := make([]string, 0, len(genreSet))
	for g := range genreSet {
		genres = append(genres, g)
	}
	sort.Strings(genres)
	actors := make([]ActorFacet, 0, len(actorCount))
	for k, n := range actorCount {
		actors = append(actors, ActorFacet{Name: actorDisplay[k], Count: n})
	}
	sort.Slice(actors, func(i, j int) bool {
		if actors[i].Count != actors[j].Count {
			return actors[i].Count > actors[j].Count
		}
		return strings.ToLower(actors[i].Name) < strings.ToLower(actors[j].Name)
	})
	years := make([]int, 0, len(yearSet))
	for y := range yearSet {
		years = append(years, y)
	}
	sort.Sort(sort.Reverse(sort.IntSlice(years)))
	folders := append([]string{}, lib.Folders...)
	return Facets{Genres: genres, Actors: actors, Years: years, Folders: folders}
}

func normalizeFilterSort(lib store.LocalLibrary, q Query) FilterSortKey {
	kind := q.Kind
	if kind == "all" {
		kind = ""
	}
	filter := q.Filter
	if filter == "all" {
		filter = ""
	}
	wantFolder := ""
	if strings.TrimSpace(q.Folder) != "" {
		wantFolder = pathKey(q.Folder)
	}
	sortBy := q.SortBy
	if sortBy == "" {
		sortBy = cmp.Or(lib.SortBy, "added")
	}
	sortOrder := q.SortOrder
	if sortOrder == "" {
		if lib.SortOrder != "" {
			sortOrder = lib.SortOrder
		} else if sortBy == "name" {
			sortOrder = "asc"
		} else {
			sortOrder = "desc"
		}
	}
	var seed int64
	if sortBy == "random" {
		seed = q.Seed
		if seed == 0 {
			seed = 1
		}
		sortOrder = ""
	}
	return FilterSortKey{
		Kind:      kind,
		Filter:    filter,
		Genre:     strings.ToLower(strings.TrimSpace(q.Genre)),
		Actor:     strings.ToLower(strings.TrimSpace(q.Actor)),
		Year:      q.Year,
		Folder:    wantFolder,
		Search:    strings.ToLower(strings.TrimSpace(q.Search)),
		SortBy:    sortBy,
		SortOrder: sortOrder,
		Seed:      seed,
	}
}

func filterAndSortIndices(snap *LibrarySnapshot, fk FilterSortKey) []int {
	if snap == nil || len(snap.cards) == 0 {
		return nil
	}
	cards := snap.cards
	order := make([]int, 0, len(cards))
	for i := range cards {
		c := &cards[i]
		if fk.Kind != "" && c.Kind != fk.Kind {
			continue
		}
		switch fk.Filter {
		case "unplayed":
			if c.Watched {
				continue
			}
		case "played":
			if !c.Watched {
				continue
			}
		case "favorite":
			if !c.Favorite {
				continue
			}
		case "resumable":
			if !(c.Progress > 0.02 && c.Progress < 0.95) {
				continue
			}
		case "unmatched":
			if c.Matched {
				continue
			}
		}
		if fk.Genre != "" && !slices.ContainsFunc(c.Genres, func(g string) bool { return strings.EqualFold(g, fk.Genre) }) {
			continue
		}
		if fk.Actor != "" && !slices.ContainsFunc(c.Actors, func(a string) bool { return strings.EqualFold(a, fk.Actor) }) {
			continue
		}
		if fk.Year > 0 && c.Year != fk.Year {
			continue
		}
		if fk.Folder != "" && !slices.ContainsFunc(c.RootFolders, func(r string) bool { return pathKey(r) == fk.Folder }) {
			continue
		}
		if fk.Search != "" && !cardMatchesSearch(*c, fk.Search) {
			continue
		}
		order = append(order, i)
	}

	if fk.SortBy == "random" {
		type ranked struct {
			idx  int
			rank uint64
		}
		items := make([]ranked, len(order))
		for i, idx := range order {
			items[i] = ranked{idx: idx, rank: randomRank(fk.Seed, cards[idx].Key)}
		}
		sort.SliceStable(items, func(i, j int) bool {
			if items[i].rank != items[j].rank {
				return items[i].rank < items[j].rank
			}
			return cards[items[i].idx].Key < cards[items[j].idx].Key
		})
		for i, it := range items {
			order[i] = it.idx
		}
		return order
	}

	desc := fk.SortOrder == "desc"
	sort.SliceStable(order, func(i, j int) bool {
		a, b := &cards[order[i]], &cards[order[j]]
		var less bool
		var eq bool
		switch fk.SortBy {
		case "name":
			eq = strings.EqualFold(a.Title, b.Title)
			if !eq {
				less = naturalLess(a.Title, b.Title)
			}
		case "year":
			eq = a.Year == b.Year
			less = a.Year < b.Year
		case "release":
			da, db := cardReleaseKey(*a), cardReleaseKey(*b)
			eq = da == db
			less = da < db
		case "rating":
			eq = a.Rating == b.Rating
			less = a.Rating < b.Rating
		default: // "added"
			eq = a.AddedAt == b.AddedAt
			less = a.AddedAt < b.AddedAt
		}
		if eq {
			return naturalLess(a.Title, b.Title)
		}
		if desc {
			return !less
		}
		return less
	})
	return order
}

func slicePage(snap *LibrarySnapshot, order []int, start, limit int) Page {
	if snap == nil {
		return Page{Items: []Card{}}
	}
	total := len(order)
	if start < 0 {
		start = 0
	}
	if limit <= 0 {
		limit = defaultPageLimit
	}
	facets := cloneFacets(snap.facets)
	offline := slices.Clone(snap.offlineRoots)
	if start >= total {
		return Page{Items: []Card{}, Total: total, TotalFiles: snap.totalFiles, Facets: facets, OfflineRoots: offline}
	}
	end := min(total, start+limit)
	items := make([]Card, end-start)
	for i := start; i < end; i++ {
		items[i-start] = cloneCard(snap.cards[order[i]])
	}
	return Page{
		Items:        items,
		Total:        total,
		TotalFiles:   snap.totalFiles,
		Facets:       facets,
		OfflineRoots: offline,
	}
}

func showDetailFromSnapshot(snap *LibrarySnapshot, showKey string) (ShowDetail, bool) {
	if snap == nil {
		return ShowDetail{}, false
	}
	sh, ok := snap.shows[showKey]
	if !ok || (len(sh.eps) == 0 && len(sh.extras) == 0) {
		return ShowDetail{}, false
	}
	eps := cloneShowEpisodes(sh.eps)
	if eps == nil {
		eps = []ShowEpisode{}
	}
	return ShowDetail{
		Key:           sh.key,
		Title:         sh.title,
		PosterURL:     sh.poster,
		BackdropURL:   sh.backdrop,
		Episodes:      eps,
		Extras:        cloneShowEpisodes(sh.extras),
		ConflictCount: sh.conflictCount,
		RootFolders:   slices.Clone(sh.roots),
	}, true
}

func buildHomeLibraryEntry(lib store.LocalLibrary, page Page) (HomeLibrary, []vfs.MediaItem) {
	var cover, coverPoster string
	var libHero []vfs.MediaItem
	for _, c := range page.Items {
		if cover == "" && c.BackdropURL != "" {
			cover = c.BackdropURL
		}
		if coverPoster == "" && c.PosterURL != "" {
			coverPoster = c.PosterURL
		}
		if c.BackdropURL != "" && len(libHero) < 6 {
			var base *vfs.MediaItem
			if c.Item != nil {
				base = c.Item
			} else if c.Sample != nil {
				base = c.Sample
			}
			if base != nil {
				it := cloneMediaItem(*base)
				it.Title = c.Title
				if c.OriginalTitle != "" {
					it.OriginalTitle = c.OriginalTitle
				}
				if c.Year > 0 {
					it.Year = c.Year
				}
				it.Library = lib.Name
				it.LibraryPath = "library:" + lib.ID
				it.BackdropURL = c.BackdropURL
				if c.PosterURL != "" {
					it.PosterURL = c.PosterURL
				}
				libHero = append(libHero, it)
			}
		}
	}
	return HomeLibrary{
		Library:        lib,
		Total:          page.Total,
		TotalFiles:     page.TotalFiles,
		CoverURL:       cover,
		CoverPosterURL: coverPoster,
		OfflineRoots:   page.OfflineRoots,
		Items:          page.Items,
	}, libHero
}

func interleaveHero(heroByLib [][]vfs.MediaItem, maxHero int) []vfs.MediaItem {
	out := []vfs.MediaItem{}
	seenHero := map[string]bool{}
	for round := 0; len(out) < maxHero; round++ {
		progressed := false
		for _, list := range heroByLib {
			if round >= len(list) || len(out) >= maxHero {
				continue
			}
			progressed = true
			it := list[round]
			if seenHero[it.ID] {
				continue
			}
			seenHero[it.ID] = true
			out = append(out, it)
		}
		if !progressed {
			break
		}
	}
	return out
}

// QueryIndex filters, sorts, and paginates a local library's indexed units.
func QueryIndex(lib store.LocalLibrary, idx *Index, q Query, ctx QueryContext) Page {
	snap := BuildSnapshot(lib, idx, ctx)
	fk := normalizeFilterSort(lib, q)
	order := filterAndSortIndices(snap, fk)
	return slicePage(snap, order, q.Start, q.Limit)
}

// BuildShowDetail returns the merged multi-season episode list (main + specials)
// and separate bonus extras list for one show in lib.
func BuildShowDetail(lib store.LocalLibrary, idx *Index, showKey string, ctx QueryContext) (ShowDetail, bool) {
	snap := BuildSnapshot(lib, idx, ctx)
	return showDetailFromSnapshot(snap, showKey)
}

// BuildHome builds the lightweight home-page payload for all ShowOnHome local
// libraries: recent cards per library, cover artwork for "My Media" cards, and
// interleaved backdrop hero candidates.
func BuildHome(libs []store.LocalLibrary, indexOf func(string) *Index, limit int, ctx QueryContext) HomePayload {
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
		page := QueryIndex(lib, idx, Query{SortBy: "added", SortOrder: "desc", Start: 0, Limit: limit}, ctx)
		homeLib, libHero := buildHomeLibraryEntry(lib, page)
		if len(libHero) > 0 {
			heroByLib = append(heroByLib, libHero)
		}
		out.Libraries = append(out.Libraries, homeLib)
	}
	out.Hero = interleaveHero(heroByLib, 8)
	return out
}

func cardMatchesSearch(c Card, q string) bool {
	if strings.Contains(strings.ToLower(c.Title), q) ||
		strings.Contains(strings.ToLower(c.OriginalTitle), q) ||
		strings.Contains(strings.ToLower(c.ShowPath), q) {
		return true
	}
	if c.Item != nil && strings.Contains(strings.ToLower(c.Item.Path), q) {
		return true
	}
	for _, p := range c.Parts {
		if strings.Contains(strings.ToLower(p.Item.Path), q) || strings.Contains(strings.ToLower(p.Label), q) {
			return true
		}
	}
	for _, g := range c.Genres {
		if strings.Contains(strings.ToLower(g), q) {
			return true
		}
	}
	for _, tg := range c.Tags {
		if strings.Contains(strings.ToLower(tg), q) {
			return true
		}
	}
	for _, a := range c.Actors {
		if strings.Contains(strings.ToLower(a), q) {
			return true
		}
	}
	return false
}

func cardReleaseKey(c Card) string {
	if c.ReleaseDate != "" {
		return c.ReleaseDate
	}
	if c.Year > 0 {
		return strconv.Itoa(c.Year) + "-00-00"
	}
	return ""
}

func randomRank(seed int64, key string) uint64 {
	h := fnv.New64a()
	_, _ = h.Write([]byte(strconv.FormatInt(seed, 36)))
	_, _ = h.Write([]byte{0})
	_, _ = h.Write([]byte(key))
	return h.Sum64()
}

func naturalLess(a, b string) bool {
	ra, rb := []rune(strings.ToLower(a)), []rune(strings.ToLower(b))
	i, j := 0, 0
	for i < len(ra) && j < len(rb) {
		if unicode.IsDigit(ra[i]) && unicode.IsDigit(rb[j]) {
			si, sj := i, j
			for i < len(ra) && unicode.IsDigit(ra[i]) {
				i++
			}
			for j < len(rb) && unicode.IsDigit(rb[j]) {
				j++
			}
			na := strings.TrimLeft(string(ra[si:i]), "0")
			nb := strings.TrimLeft(string(rb[sj:j]), "0")
			if len(na) != len(nb) {
				return len(na) < len(nb)
			}
			if na != nb {
				return na < nb
			}
			continue
		}
		if ra[i] != rb[j] {
			return ra[i] < rb[j]
		}
		i++
		j++
	}
	return len(ra)-i < len(rb)-j
}
