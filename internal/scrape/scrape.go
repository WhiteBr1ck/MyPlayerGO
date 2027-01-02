// Package scrape matches video files to films and series: it parses file
// names, searches the metadata sources (TMDB, Bangumi, TVmaze, iTunes),
// picks a confident match, fetches details and artwork, and caches
// everything on disk.
package scrape

import (
	"context"
	"errors"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

type Config struct {
	TMDBKey     string   // v3 API key (32 hex) or v4 read token (starts "eyJ"; sent as Bearer); "" = BuiltinTMDBKey
	TMDBBase    string   // default "https://api.themoviedb.org/3"
	ImageBase   string   // default "https://image.tmdb.org/t/p"
	Language    string   // default "zh-CN"
	Region      string   // ISO 3166-1 country for release titles/dates ("CN"); "" = none
	Providers   []string // enabled sources, most trusted first; nil = DefaultProviders
	BangumiBase string   // default "https://api.bgm.tv"
	// BangumiImageBase serves Bangumi's pictures instead of lain.bgm.tv ("" = that).
	BangumiImageBase string
	TVmazeBase       string       // default "https://api.tvmaze.com"
	ITunesBase       string       // default "https://itunes.apple.com"
	Client           *http.Client // nil = a client with 15s timeout
	NFOOnline        bool         // fill what an NFO lacks from the network (off: an NFO is used as it is)
	Own              []OwnSource  // the user's own sources switched on, in order (own.go); after Providers
}

type Person struct{ Name, Role, Profile string } // Profile: cached image file name or ""

type Meta struct {
	Source                               string // "tmdb" | "bangumi" | "tvmaze" | "itunes" | "nfo" | "custom" | "local" (only artwork next to the file) | an OwnSource's ID
	ID                                   int    // the source's own id ("nfo": TMDB's, 0 if the NFO has none)
	Kind                                 string // "movie" | "tv"
	Title, OriginalTitle                 string
	Year                                 int
	ReleaseDate                          string // "YYYY-MM-DD" when known (premiered / releasedate)
	Overview, Tagline                    string
	Genres                               []string
	Tags                                 []string `json:",omitempty"`
	Rating                               float64  // 0-10
	RuntimeMin                           int
	Poster, Backdrop, Logo               string // cached image file names in the store's image dir ("" if none)
	Cast                                 []Person
	Season, Episode                      int
	SeasonZero                           bool `json:",omitempty"` // true when Season==0 is explicitly Specials (S00 / <season>0</season>)
	EpisodeTitle, EpisodeOverview, Still string // Still: cached file name
	FetchedAt                            int64  // unix ms
	Locked                               bool   // chosen by hand: never re-matched automatically
	Studios, Directors, Writers          []string
	OfficialRating                       string // MPAA / age rating
	Local                                bool   // an NFO or artwork next to the file was used
	Custom                               bool   // edited by the user: only 修正匹配 or 恢复自动匹配 replace it
	Ref                                  string `json:",omitempty"` // an OwnSource's own ID for the entry (ID is made of it)
	Adult                                bool   `json:",omitempty"` // from MetaTube, which knows nothing else
	Own                                  bool   `json:",omitempty"` // read from an NFO this app wrote (beside.go)
}

type Candidate struct {
	Source        string  `json:"source"`
	SourceName    string  `json:"sourceName,omitempty"` // the user's own source: what they call it
	ID            int     `json:"id"`
	Kind          string  `json:"kind"`
	Title         string  `json:"title"`
	OriginalTitle string  `json:"originalTitle"`
	Year          int     `json:"year"`
	Overview      string  `json:"overview"`
	PosterURL     string  `json:"posterUrl"` // remote thumbnail URL for a picker UI
	Score         float64 `json:"score"`
}

var (
	ErrNoKey      error = i18n.Error("scrape.err.noKey")
	ErrNoMatch    error = i18n.Error("scrape.err.noMatch")
	ErrNoProvider error = i18n.Error("scrape.err.noProvider")
)

const (
	failTTL      = 24 * time.Hour   // a key that found no match is not retried for this long
	transientTTL = 10 * time.Minute // backoff after network/server errors (memory only)
	detailTTL    = 7 * 24 * time.Hour
	maxCast      = 20
	castPhotos   = 12
	jobTimeout   = 2 * time.Minute
)

type Scraper struct {
	OnUpdate func(key string, m Meta) // called (from a worker goroutine) when a queued key was matched
	OnStatus func(Status)             // called (throttled) when the queue's progress changes
	OnDrop   func(key string)         // called when a re-scrape found nothing and dropped key's match
	// Locate finds a key's folder for NFOs and local artwork; nil = none.
	Locate Locator
	// PolicyFor resolves per-file scraping overrides (e.g. local media libraries).
	PolicyFor PolicyResolver

	store *Store
	cfg   func() Config
	hc    *http.Client
	ownHC *http.Client // for the user's own sources
	now   func() time.Time
	memo  sync.Map // small per-process lookups (iTunes stores and seasons)

	ownMem ownMemory

	mu        sync.Mutex
	transient map[string]transientFail
	flight    map[string]*flightCall
	limits    map[string]*limiter
	dirs      map[string]dirCache
	partial    map[string]Meta // unmatched files with artwork of their own (see Partial)
	partialRev atomic.Uint64
	locals     map[string]bool // keys ReadLocal is on
	discarded map[string]bool // keys whose files of ours don't count (Discard)
	localSem  chan struct{}
	q         queueState
	cond      *sync.Cond
}

type transientFail struct {
	until time.Time
	err   error
}

type flightCall struct {
	done chan struct{}
	m    Meta
	err  error
}

// UseClient makes hc fetch the data and pictures, before the first lookup.
func (sc *Scraper) UseClient(hc *http.Client) { sc.hc = withFallback(hc) }

func New(store *Store, cfg func() Config) *Scraper {
	sc := &Scraper{
		store:     store,
		cfg:       cfg,
		hc:        withFallback(&http.Client{Timeout: 15 * time.Second}),
		ownHC:     ownClient(nil),
		now:       time.Now,
		transient: map[string]transientFail{},
		flight:    map[string]*flightCall{},
		limits:    map[string]*limiter{},
		dirs:      map[string]dirCache{},
		partial:   map[string]Meta{},
		locals:    map[string]bool{},
		discarded: map[string]bool{},
		localSem:  make(chan struct{}, localReaders),
	}
	sc.q.pending = map[string]*queued{}
	sc.q.active = map[string]*queued{}
	sc.cond = sync.NewCond(&sc.mu)
	return sc
}

func (sc *Scraper) config() Config {
	var c Config
	if sc.cfg != nil {
		c = sc.cfg()
	}
	c.TMDBKey = strings.TrimSpace(c.TMDBKey)
	if c.TMDBKey == "" && officialTMDB(c.TMDBBase) {
		c.TMDBKey = strings.TrimSpace(BuiltinTMDBKey)
	}
	c.Providers = normProviders(c.Providers)
	def := func(s *string, v string) {
		if *s == "" {
			*s = v
		}
	}
	def(&c.TMDBBase, "https://api.themoviedb.org/3")
	def(&c.ImageBase, "https://image.tmdb.org/t/p")
	def(&c.Language, "zh-CN")
	def(&c.BangumiBase, "https://api.bgm.tv")
	def(&c.TVmazeBase, "https://api.tvmaze.com")
	def(&c.ITunesBase, "https://itunes.apple.com")
	return c
}

// Usable reports whether automatic matching can run: some enabled source
// works without a key, or a TMDB key is available.
func (sc *Scraper) Usable() bool {
	c := sc.config()
	_, err := sc.sources(c)
	return err == nil || len(c.Own) > 0
}

func (sc *Scraper) nowMs() int64 { return sc.now().UnixMilli() }

// Search lists candidates for query; kind "" searches both movies and
// series, source "" every enabled source (concurrently), AllSources the
// user's own too: for a number, or when the others know nothing. Results
// are sorted by Score, best first; a source that fails is left out unless
// all fail.
func (sc *Scraper) Search(ctx context.Context, query string, year int, kind, source string) ([]Candidate, error) {
	if kind != "" && kind != "movie" && kind != "tv" {
		return nil, errors.New(i18n.T("scrape.err.unknownKind", kind))
	}
	c := sc.config()
	var ps []provider
	if source == AllSources && len(c.Own) > 0 {
		return sc.searchAll(ctx, c, query, year, kind)
	}
	if source == "" || source == AllSources {
		var err error
		if ps, err = sc.sources(c); err != nil {
			return nil, err
		}
	} else {
		p, err := sc.provider(c, source)
		if err != nil {
			return nil, err
		}
		ps = []provider{p}
	}
	return searchIn(ctx, ps, query, year, kind)
}

func searchIn(ctx context.Context, ps []provider, query string, year int, kind string) ([]Candidate, error) {
	query = strings.TrimSpace(query)
	if query == "" {
		return nil, nil
	}
	res := make([][]*cand, len(ps))
	errs := make([]error, len(ps))
	var wg sync.WaitGroup
	for i, p := range ps {
		wg.Add(1)
		go func() {
			defer wg.Done()
			res[i], errs[i] = p.search(ctx, kind, query, year)
		}()
	}
	wg.Wait()
	var all []*cand
	var firstErr error
	ok := false
	for i := range ps {
		if errs[i] != nil {
			if firstErr == nil {
				firstErr = errs[i]
			}
			continue
		}
		ok = true
		for _, cd := range res[i] {
			if kind == "" || cd.Kind == kind {
				all = append(all, cd)
			}
		}
	}
	if !ok {
		return nil, firstErr
	}
	scoreAll(Guess{Title: query, Year: year, Kind: kind, KindSure: kind != ""}, all)
	out := make([]Candidate, len(all))
	for i, cd := range all {
		out[i] = cd.Candidate
	}
	return out, nil
}

// searchAll is Search with the user's own sources: they are asked for a
// number with the usual ones, and for a title after them.
func (sc *Scraper) searchAll(ctx context.Context, c Config, query string, year int, kind string) ([]Candidate, error) {
	ps, err := sc.sources(c)
	var owns []provider
	for _, o := range sc.ownSources(c) {
		owns = append(owns, o)
	}
	if _, number := numberOf(query); number || err != nil {
		return searchIn(ctx, append(ps, owns...), query, year, kind)
	}
	out, err := searchIn(ctx, ps, query, year, kind)
	if err != nil || len(out) > 0 {
		return out, err
	}
	return searchIn(ctx, owns, query, year, kind)
}

// Fetch loads details, cast and artwork of an item of source ("" = TMDB);
// for a series with an episode number it also fills the Episode* fields.
func (sc *Scraper) Fetch(ctx context.Context, source, kind string, id, season, episode int) (Meta, error) {
	return sc.fetchWith(ctx, sc.config(), source, kind, id, season, episode)
}

func (sc *Scraper) fetchWith(ctx context.Context, c Config, source, kind string, id, season, episode int) (Meta, error) {
	p, err := sc.provider(c, source)
	if err != nil {
		return Meta{}, err
	}
	return sc.fetch(ctx, p, kind, id, season, episode)
}

func (sc *Scraper) fetch(ctx context.Context, p provider, kind string, id, season, episode int) (Meta, error) {
	if kind != "movie" && kind != "tv" {
		return Meta{}, errors.New(i18n.T("scrape.err.unknownKind", kind))
	}
	if id <= 0 {
		return Meta{}, errNotFound
	}
	base, err := sc.details(ctx, p, kind, id)
	if err != nil {
		return Meta{}, err
	}
	m := base
	m.Genres = append([]string(nil), base.Genres...)
	m.Cast = append([]Person(nil), base.Cast...)
	m.Locked = false
	if kind == "tv" && episode > 0 {
		m.Season, m.Episode = season, episode
		ep, err := p.episode(ctx, id, season, episode)
		switch {
		case err == nil:
			m.EpisodeTitle, m.EpisodeOverview, m.Still = ep.Title, ep.Overview, ep.Still
			if ep.RuntimeMin > 0 {
				m.RuntimeMin = ep.RuntimeMin
			}
		case errors.Is(err, errNotFound):
			// Numbering the source doesn't know (e.g. absolute anime numbers): keep the show.
		default:
			return Meta{}, err
		}
	}
	m.FetchedAt = sc.nowMs()
	return m, nil
}

// details returns show-level metadata, cached per source/kind/id so many
// episodes of a show cost one fetch; concurrent callers share one request.
func (sc *Scraper) details(ctx context.Context, p provider, kind string, id int) (Meta, error) {
	src := p.id()
	notBefore := sc.now().Add(-detailTTL).UnixMilli()
	if t, ok := ctx.Value(freshKey{}).(time.Time); ok {
		notBefore = max(notBefore, t.UnixMilli()) // re-scraping: fetched since it started
	}
	if m, ok := sc.store.getDetail(src, kind, id, notBefore); ok {
		return m, nil
	}
	fk := detailFile(src, kind, id)
	sc.mu.Lock()
	if f, ok := sc.flight[fk]; ok {
		sc.mu.Unlock()
		select {
		case <-f.done:
			return f.m, f.err
		case <-ctx.Done():
			return Meta{}, ctx.Err()
		}
	}
	f := &flightCall{done: make(chan struct{})}
	sc.flight[fk] = f
	sc.mu.Unlock()

	f.m, f.err = p.details(ctx, kind, id)
	if f.err == nil {
		if err := ctx.Err(); err != nil {
			f.err = err // artwork downloads were cut short
		}
	}
	if f.err == nil {
		f.m.Source, f.m.ID, f.m.Kind, f.m.FetchedAt = src, id, kind, sc.nowMs()
		_ = sc.store.putDetail(f.m)
	}
	sc.mu.Lock()
	delete(sc.flight, fk)
	sc.mu.Unlock()
	close(f.done)
	return f.m, f.err
}

// freshKey marks a re-scrape: cached details and folder listings older
// than the time it carries are fetched again.
type freshKey struct{}

// Auto matches fileName and caches the result under key. A Kodi NFO next
// to the file wins; otherwise the enabled sources are tried in turn (see
// order) and the first confident match wins. Local artwork is laid over
// the result. A cached key is returned without network; a key nothing
// could match returns ErrNoMatch for 24h.
func (sc *Scraper) Auto(ctx context.Context, key, fileName string) (Meta, error) {
	return sc.auto(ctx, Job{Key: key, Name: fileName})
}

// guessFor parses a key's path ("<server>|<path>") with its folders, or
// the bare file name for keys without a path.
func guessFor(key, fileName string) Guess {
	if _, p, ok := strings.Cut(key, "|"); ok && p != "" {
		return ParsePath(p)
	}
	return ParseName(fileName)
}

// guessBeside is guessFor with the names of the other videos in the file's
// folder, which tell some episodes from films.
func (sc *Scraper) guessBeside(key, fileName string, since time.Time) Guess {
	g := guessFor(key, fileName)
	_, p, ok := strings.Cut(key, "|")
	if !ok || p == "" || sc.Locate == nil || g.Junk || g.Episode > 0 {
		return g
	}
	file, dirs := splitPath(p)
	if len(dirs) == 0 {
		return g
	}
	if n := readNumber(file, placeOf(dirs).show); n.form == formNone || n.film {
		return g
	}
	dir, name, ok := sc.Locate(key)
	if !ok || dir == nil || name == "" {
		return g
	}
	es, err := sc.list(dir, since)
	if err != nil {
		return g
	}
	return parseBeside(p, indexNames(es).films())
}

// auto is Auto; force re-matches a cached key (re-scraping). A file the
// user edited (Custom) is never touched; one matched by hand (Locked) is
// refreshed from the same entry.
func (sc *Scraper) auto(ctx context.Context, job Job) (Meta, error) {
	key, fileName, force := job.Key, job.Name, job.Force
	old, had := sc.store.Get(key)
	if had && (old.Custom || !force) {
		return old, nil
	}
	pol := sc.policyFor(key)
	if pol.Mode == "off" && !force {
		return Meta{}, ErrNoMatch
	}
	localOnly := pol.Mode == "local_only"
	c := sc.configFor(pol)

	var since time.Time
	var failed error // it failed lately: only what lies next to the file is read
	if force {
		if t, ok := ctx.Value(freshKey{}).(time.Time); ok {
			since = t
		} else {
			since = sc.now()
			ctx = context.WithValue(ctx, freshKey{}, since)
		}
	} else {
		if t := sc.store.failedSince(key); t > 0 && sc.nowMs()-t < failTTL.Milliseconds() {
			failed = ErrNoMatch
		}
		sc.mu.Lock()
		tf, ok := sc.transient[key]
		sc.mu.Unlock()
		if ok && sc.now().Before(tf.until) {
			failed = tf.err
		}
	}
	g := sc.guessBeside(key, fileName, since)
	applyPolicyGuess(&g, pol)
	li := sc.local(key, g, since, besideUse{rematch: force, offline: failed != nil || localOnly})

	put := func(m Meta) (Meta, error) {
		if err := sc.store.Put(key, m); err != nil {
			return m, err
		}
		sc.mu.Lock()
		delete(sc.transient, key)
		delete(sc.partial, key)
		sc.mu.Unlock()
		return m, nil
	}

	if had && old.Locked && ValidOwnID(old.Source) {
		if !sc.HasOwn(old.Source) {
			return old, nil // its source is gone or switched off
		}
		sc.ownMem.remember(old.Source, old.ID, old.Ref)
	}
	if had && old.Locked && old.Source != "nfo" && old.ID > 0 {
		if localOnly {
			m := old
			li.applyArt(&m)
			return put(m)
		}
		m, err := sc.fetchWith(ctx, c, old.Source, old.Kind, old.ID, old.Season, old.Episode)
		if err != nil {
			return Meta{}, err
		}
		m.Locked = true
		li.applyArt(&m)
		return put(m)
	}
	if li.chosen != nil && !job.Reset && !job.UseName && !sc.unwanted(key) && !localOnly {
		if m, ok, err := sc.keepChosen(ctx, key, g, li, since); err != nil {
			return Meta{}, err
		} else if ok {
			return put(m)
		}
	}
	if m, ok := sc.fromNFOWith(ctx, c, &li, g, failed != nil || localOnly); ok {
		li.applyArt(&m)
		return put(m)
	}
	guesses := []Guess{g}
	if job.UseName {
		guesses = namedGuesses(fileName, g)
		for i := range guesses {
			applyPolicyGuess(&guesses[i], pol)
		}
		g = guesses[0]
	} else if _, p, ok := strings.Cut(key, "|"); ok {
		if up, ok := upperGuess(p, g); ok {
			applyPolicyGuess(&up, pol)
			guesses = append(guesses, up)
		}
	}
	sc.setPartial(key, &li, g)
	if localOnly || pol.Mode == "off" {
		return Meta{}, ErrNoMatch
	}
	if failed != nil {
		return Meta{}, failed
	}
	// An explicit ID takes precedence over title matching, but never over
	// local metadata, a manual match or the user's choice of providers.
	if g.tmdbID > 0 && c.TMDBKey != "" && slices.Contains(c.Providers, "tmdb") {
		m, err := sc.byMarkerWith(ctx, c, g)
		switch {
		case err == nil:
			li.overlayEpisode(&m)
			li.applyArt(&m)
			return put(m)
		case ctx.Err() != nil:
			return Meta{}, ctx.Err()
		case !errors.Is(err, errNotFound):
			sc.fail(key, err)
			return Meta{}, err
		}
		// The id leads nowhere: the title decides, as without one.
	}
	owns := sc.ownSources(c)
	number, sure := "", false
	if len(owns) > 0 {
		if number, sure = fileNumber(key, fileName); job.UseName {
			number, sure = numberOf(fileName)
		}
	}
	guesses = slices.DeleteFunc(guesses, func(g Guess) bool { return !g.Matchable() })
	if len(guesses) == 0 && !sure {
		return Meta{}, sc.noMatch(key, had && force && !job.Keep && !old.Own)
	}
	ps, err := sc.sources(c)
	if err != nil && len(owns) == 0 {
		return Meta{}, err
	}

	var firstErr error
	// tryOwn asks the user's own sources in their order.
	tryOwn := func(ask func(o *own) (Meta, error)) (Meta, bool) {
		for _, o := range owns {
			m, err := ask(o)
			if err == nil {
				li.applyArt(&m)
				return m, true
			}
			if ctx.Err() != nil {
				return Meta{}, false
			}
			if !errors.Is(err, ErrNoMatch) && !errors.Is(err, errNotFound) && firstErr == nil {
				firstErr = err
			}
		}
		return Meta{}, false
	}
	if sure {
		if m, ok := tryOwn(func(o *own) (Meta, error) { return sc.byNumber(ctx, o, number) }); ok {
			return put(m)
		}
		if ctx.Err() != nil {
			return Meta{}, ctx.Err()
		}
	}
	for _, g := range guesses {
		for _, p := range sortSourcesWithPolicy(ps, g, fileName, pol) {
			m, err := sc.autoWith(ctx, p, g)
			if err == nil && sure && !holdsNumber(number, m.Title, m.OriginalTitle) {
				err = ErrNoMatch // "ABCDEF-123" isn't the film "Abcdef"
			}
			if err == nil {
				li.overlayEpisode(&m)
				li.applyArt(&m)
				return put(m)
			}
			if ctx.Err() != nil {
				return Meta{}, ctx.Err()
			}
			if !errors.Is(err, ErrNoMatch) && firstErr == nil {
				firstErr = err // a source failing doesn't stop the others
			}
		}
	}
	// The usual sources all answered, and none knows it.
	if firstErr == nil && !sure {
		for _, g := range guesses {
			m, ok := tryOwn(func(o *own) (Meta, error) { return sc.lastResort(ctx, o, g, number) })
			if ok {
				li.overlayEpisode(&m)
				return put(m)
			}
			if ctx.Err() != nil {
				return Meta{}, ctx.Err()
			}
		}
	}
	if firstErr == nil {
		return Meta{}, sc.noMatch(key, had && force && !job.Keep && !old.Own)
	}
	sc.fail(key, firstErr)
	return Meta{}, firstErr
}

// namedGuesses reads a title the caller gave for a file. A title without
// numbering keeps the file's own: "一吻爆炸" for "韩剧.一吻爆炸.01.mkv" is its
// first episode. Where that finds no show, the title is taken as it stands.
func namedGuesses(name string, file Guess) []Guess {
	n := ParseName(name)
	if n.Kind != "movie" || n.KindSure || file.Kind != "tv" || file.Episode == 0 {
		return []Guess{n}
	}
	ep := n
	ep.Kind, ep.KindSure, ep.Season, ep.Episode = "tv", true, file.Season, file.Episode
	return []Guess{ep, n}
}

// byMarker fetches the TMDB entry a file or folder name states; errNotFound
// when there is none, or when it isn't this file's. Films and shows count
// their ids apart, so the wrong kind is some other title altogether.
func (sc *Scraper) byMarker(ctx context.Context, g Guess) (Meta, error) {
	return sc.byMarkerWith(ctx, sc.config(), g)
}

func (sc *Scraper) byMarkerWith(ctx context.Context, c Config, g Guess) (Meta, error) {
	film := g.Kind == "movie"
	if g.tmdbDir != "" && (g.Junk || film && !g.tmdbOwn) {
		return Meta{}, errNotFound // a trailer, or an extra in a show's folder
	}
	m, err := sc.fetchWith(ctx, c, "tmdb", g.Kind, g.tmdbID, g.Season, g.Episode)
	if err != nil {
		if errors.Is(err, errNotFound) && film && !g.KindSure && g.tmdbDir == "" {
			return sc.fetchWith(ctx, c, "tmdb", "tv", g.tmdbID, 0, 0)
		}
		return m, err
	}
	if film && g.tmdbDir != "" {
		// "剧场版.mkv" in a show's folder: the folder's id is the show's.
		dir := ParseName(g.tmdbDir)
		if dir.Year > 0 && m.Year > 0 {
			if d := dir.Year - m.Year; d < -1 || d > 1 {
				return Meta{}, errNotFound
			}
		} else if !related(dir, Guess{Title: m.Title, AltTitle: m.OriginalTitle}) {
			return Meta{}, errNotFound
		}
	}
	return m, nil
}

// noMatch records that key matched nothing; a re-scrape also drops the
// match it had (it was wrong, or the file changed), but not one another
// computer left next to the file: that one may have asked other sources.
func (sc *Scraper) noMatch(key string, drop bool) error {
	if drop {
		_ = sc.store.Forget(key)
		if sc.OnDrop != nil {
			sc.OnDrop(key)
		}
	}
	sc.fail(key, ErrNoMatch)
	return ErrNoMatch
}

// autoWith matches and fetches g with one source.
func (sc *Scraper) autoWith(ctx context.Context, p provider, g Guess) (Meta, error) {
	best, exact, err := sc.matchSeason(ctx, p, g)
	if err != nil {
		return Meta{}, err
	}
	season, episode := 0, 0
	if best.Kind == "tv" && exact {
		season, episode = g.Season, g.Episode
	}
	m, err := sc.fetch(ctx, p, best.Kind, best.ID, season, episode)
	if err != nil {
		return Meta{}, err
	}
	if best.Kind == "tv" && !exact && g.Episode > 0 {
		m.Season, m.Episode = g.Season, g.Episode
	}
	return m, nil
}

// sortSources applies order to the providers.
func sortSources(ps []provider, g Guess, fileName string) []provider {
	ids := make([]string, len(ps))
	for i, p := range ps {
		ids[i] = p.id()
	}
	out := make([]provider, 0, len(ps))
	for _, id := range order(ids, g, fileName) {
		out = append(out, ps[slices.Index(ids, id)])
	}
	return out
}

// matchSeason handles sources that keep each season as its own entry
// (Bangumi): a later season is searched by its own name first. exact is
// false when only the show (not that season) was found, so its episode
// numbers don't apply.
func (sc *Scraper) matchSeason(ctx context.Context, p provider, g Guess) (best *cand, exact bool, err error) {
	if p.id() == "bangumi" && g.Season > 1 {
		best, err := sc.match(ctx, p, seasonGuess(g))
		if err == nil {
			return best, true, nil
		}
		if !errors.Is(err, ErrNoMatch) {
			return nil, false, err
		}
		best, err = sc.match(ctx, p, g)
		return best, false, err
	}
	best, err = sc.match(ctx, p, g)
	// Its entry for the show counts from the first regular episode: a
	// special's number doesn't apply.
	return best, p.id() != "bangumi" || g.Season > 0 || g.Episode == 0, err
}

// seasonGuess names season N the way Bangumi does: "X Season 2", "X 第二季".
func seasonGuess(g Guess) Guess {
	suffix := func(t string) string {
		if t == "" {
			return ""
		}
		if hasCJK(t) {
			return t + " 第" + cnDigit(g.Season) + "季"
		}
		return t + " Season " + strconv.Itoa(g.Season)
	}
	g.Title, g.AltTitle = suffix(g.Title), suffix(g.AltTitle)
	return g
}

func cnDigit(n int) string {
	digits := []string{"零", "一", "二", "三", "四", "五", "六", "七", "八", "九", "十"}
	if n >= 0 && n <= 10 {
		return digits[n]
	}
	if n < 20 {
		return "十" + digits[n-10]
	}
	return strconv.Itoa(n)
}

// match searches the guess's titles, with and without the year, stopping
// as soon as a confident candidate emerges.
func (sc *Scraper) match(ctx context.Context, p provider, g Guess) (*cand, error) {
	type query struct {
		q    string
		year int
	}
	var qs []query
	seen := map[query]bool{}
	add := func(q string, y int) {
		if !p.honorsYear() {
			y = 0
		}
		k := query{strings.TrimSpace(q), y}
		if k.q != "" && !seen[k] {
			seen[k] = true
			qs = append(qs, k)
		}
	}
	add(g.Title, g.Year)
	add(g.AltTitle, g.Year)
	add(g.Title, 0)
	add(g.AltTitle, 0)
	// Film markers stripped: "Chainsaw Man The Movie Reze Arc" -> "Chainsaw Man Reze Arc".
	for _, t := range []string{g.Title, g.AltTitle} {
		if st := strings.Join(strings.Fields(reSimStrip.ReplaceAllString(t, " ")), " "); st != t && len([]rune(st)) >= 2 {
			add(st, 0)
		}
	}

	byID := map[string]*cand{}
	var all []*cand
	kinds := []string{g.Kind}
	if !g.KindSure && p.id() == "tmdb" {
		// "No episode number" doesn't make a file a film: try the other kind
		// when nothing confident turned up (TMDB only: the others ignore the
		// kind or are too sparse to trust a guess against it).
		kinds = append(kinds, map[string]string{"movie": "tv", "tv": "movie"}[g.Kind])
	}
	for _, kind := range kinds {
		for _, q := range qs {
			res, err := p.search(ctx, kind, q.q, q.year)
			if err != nil {
				return nil, err
			}
			nq := string(normTitle(q.q))
			for i, r := range res {
				k := r.Kind + "/" + strconv.Itoa(r.ID)
				cd, ok := byID[k]
				if !ok {
					cd = r
					byID[k] = cd
					all = append(all, cd)
				}
				if i == 0 {
					cd.firstFor[nq] = true
				}
			}
			scoreAll(g, all)
			if best, ok := pick(all); ok {
				return best, nil
			}
		}
	}
	return nil, ErrNoMatch
}

// fail remembers a failed key: no match for 24h (persisted), network and
// server errors briefly in memory; key and cancellation errors not at all.
func (sc *Scraper) fail(key string, err error) {
	switch {
	case errors.Is(err, ErrNoMatch):
		_ = sc.store.markFailed(key, sc.nowMs())
	case errors.Is(err, ErrNoKey), errors.Is(err, errBadKey),
		errors.Is(err, context.Canceled), errors.Is(err, context.DeadlineExceeded):
	default:
		sc.mu.Lock()
		sc.transient[key] = transientFail{until: sc.now().Add(transientTTL), err: err}
		sc.mu.Unlock()
	}
}

// Apply records a manual choice: fetches it and stores it Locked.
func (sc *Scraper) Apply(ctx context.Context, key, source, kind string, id, season, episode int) (Meta, error) {
	m, err := sc.Fetch(ctx, source, kind, id, season, episode)
	if err != nil {
		return Meta{}, err
	}
	m.Locked = true
	li := sc.local(key, Guess{Season: season, Episode: episode}, time.Time{}, besideUse{rematch: true})
	li.applyArt(&m)
	if err := sc.store.Put(key, m); err != nil {
		return m, err
	}
	sc.mu.Lock()
	delete(sc.transient, key)
	sc.mu.Unlock()
	return m, nil
}
