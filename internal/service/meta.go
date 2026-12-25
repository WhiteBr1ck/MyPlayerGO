package service

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// Scraping: films and series on the user's own shares (SMB, WebDAV, this
// PC) get their title, artwork, story and cast from the enabled sources
// (TMDB, Bangumi, TVmaze, iTunes; only TMDB needs a key, and a built-in one
// may be compiled in). A file is matched from its name, automatically when
// the match is certain; anything else is one search away (修正匹配). Media
// servers (Jellyfin/Emby) bring their own.

// MetaReq names a file to look up: Key is "<serverId>|<path>", Name its
// file name (what is parsed).
type MetaReq struct {
	Key  string `json:"key"`
	Name string `json:"name"`
}

// MetaPerson is a cast member with a servable picture.
type MetaPerson struct {
	Name     string `json:"name"`
	Role     string `json:"role"`
	ImageURL string `json:"imageUrl,omitempty"`
}

// MetaView is a match as the pages use it: images as gateway URLs.
type MetaView struct {
	Key             string       `json:"key"`
	Source          string       `json:"source"`
	ID              int          `json:"id"`
	Kind            string       `json:"kind"`
	Title           string       `json:"title"`
	OriginalTitle   string       `json:"originalTitle"`
	Year            int          `json:"year"`
	Overview        string       `json:"overview"`
	Tagline         string       `json:"tagline"`
	Genres          []string     `json:"genres"`
	Rating          float64      `json:"rating"`
	RuntimeMin      int          `json:"runtimeMin"`
	PosterURL       string       `json:"posterUrl,omitempty"`
	BackdropURL     string       `json:"backdropUrl,omitempty"`
	LogoURL         string       `json:"logoUrl,omitempty"`
	Cast            []MetaPerson `json:"cast"`
	Season          int          `json:"season,omitempty"`
	Episode         int          `json:"episode,omitempty"`
	EpisodeTitle    string       `json:"episodeTitle,omitempty"`
	EpisodeOverview string       `json:"episodeOverview,omitempty"`
	StillURL        string       `json:"stillUrl,omitempty"`
	Locked          bool         `json:"locked"`
	Studios         []string     `json:"studios,omitempty"`
	Directors       []string     `json:"directors,omitempty"`
	OfficialRating  string       `json:"officialRating,omitempty"`
	Local           bool         `json:"local,omitempty"`  // an NFO or artwork next to the file was used
	Custom          bool         `json:"custom,omitempty"` // the user's own data (自定义信息)
}

// MetaChange tells the pages a key was matched (Meta) or forgotten (nil).
type MetaChange struct {
	Key  string    `json:"key"`
	Meta *MetaView `json:"meta"`
}

var MetaEvent = mygo.NewEvent[MetaChange]("myplayergo:meta")

type metaService struct {
	store *scrape.Store
	sc    *scrape.Scraper
}

var (
	metaOnce sync.Once
	metaSvc  *metaService
)

// metaLanguage is the language of titles and overviews: the one chosen, else
// Traditional Chinese with the interface in it, Simplified with any other.
func metaLanguage(s store.SoftwareSettings) string {
	switch {
	case s.ScrapeLanguage != "":
		return s.ScrapeLanguage
	case s.Language == i18n.ZhTW:
		return "zh-TW"
	}
	return "zh-CN"
}

// meta starts the scraper on first use: its cache lives in data/meta.
func (a *AppAPI) meta() *metaService {
	metaOnce.Do(func() {
		st := scrape.NewStore(filepath.Join(a.store.DataDir, "meta"))
		sc := scrape.New(st, func() scrape.Config {
			s := a.store.Snapshot().Settings
			return scrape.Config{TMDBKey: s.TmdbKey, Language: metaLanguage(s), Region: s.ScrapeRegion, Providers: s.ScrapeProviders, NFOOnline: s.ScrapeNFOOnline,
				TMDBBase: s.TMDBAPIURL, ImageBase: s.TMDBImageURL, BangumiBase: s.BangumiAPIURL, BangumiImageBase: s.BangumiImageURL}
		})
		sc.UseClient(onlineClient(15 * time.Second))
		ms := &metaService{store: st, sc: sc}
		sc.OnUpdate = func(key string, m scrape.Meta) {
			v := ms.view(a, key, m)
			MetaEvent.Broadcast(MetaChange{Key: key, Meta: &v})
		}
		sc.OnStatus = func(s scrape.Status) { ScrapeEvent.Broadcast(s) }
		sc.OnDrop = func(key string) { MetaEvent.Broadcast(MetaChange{Key: key}) }
		sc.Locate = a.locateMeta
		a.gateway.HandleFunc("/meta/img/", func(w http.ResponseWriter, r *http.Request) {
			name := strings.TrimPrefix(r.URL.Path, "/meta/img/")
			p := st.ImagePath(name)
			if p == "" {
				http.NotFound(w, r)
				return
			}
			w.Header().Set("Cache-Control", "public, max-age=604800")
			http.ServeFile(w, r, p)
		})
		a.gateway.HandleFunc("/meta/still/", a.handleStill)
		metaSvc = ms
		// The corrections in the cache are the active account's.
		a.claimCorrections(ms)
	})
	return metaSvc
}

func (ms *metaService) img(a *AppAPI, name string) string {
	if name == "" {
		return ""
	}
	return a.gateway.BaseURL + "/meta/img/" + url.PathEscape(name)
}

func (ms *metaService) view(a *AppAPI, key string, m scrape.Meta) MetaView {
	v := MetaView{
		Key: key, Source: m.Source, ID: m.ID, Kind: m.Kind, Title: m.Title, OriginalTitle: m.OriginalTitle,
		Year: m.Year, Overview: m.Overview, Tagline: m.Tagline, Genres: m.Genres, Rating: m.Rating,
		RuntimeMin: m.RuntimeMin, PosterURL: ms.img(a, m.Poster), BackdropURL: ms.img(a, m.Backdrop),
		LogoURL: ms.img(a, m.Logo), Season: m.Season, Episode: m.Episode, EpisodeTitle: m.EpisodeTitle,
		EpisodeOverview: m.EpisodeOverview, StillURL: ms.img(a, m.Still), Locked: m.Locked,
		Cast: []MetaPerson{}, Studios: m.Studios, Directors: m.Directors, OfficialRating: m.OfficialRating,
		Local: m.Local, Custom: m.Custom,
	}
	if v.Genres == nil {
		v.Genres = []string{}
	}
	for _, p := range m.Cast {
		v.Cast = append(v.Cast, MetaPerson{Name: p.Name, Role: p.Role, ImageURL: ms.img(a, p.Profile)})
	}
	return v
}

// scrapeOn reports whether automatic matching runs: the switch is on and
// some enabled source is usable (the keyless ones always are).
func (a *AppAPI) scrapeOn() bool {
	return a.store.Snapshot().Settings.ScrapeEnabled && a.meta().sc.Usable()
}

// MetaLookup returns what is known about the files, and queues the rest
// for matching in the background (myplayergo:meta tells when they land).
// With 自动刮削 off only the NFOs and artwork next to them are read.
func (a *AppAPI) MetaLookup(reqs []MetaReq) map[string]MetaView {
	ms := a.meta()
	out := map[string]MetaView{}
	s := a.store.Snapshot().Settings
	auto := a.scrapeOn() && s.ScrapeAuto
	for _, r := range reqs {
		if r.Key == "" {
			continue
		}
		if m, ok := ms.store.Get(r.Key); ok {
			out[r.Key] = ms.view(a, r.Key, m)
			continue
		}
		if ms.store.Blocked(r.Key) {
			continue
		}
		if m, ok := ms.sc.Partial(r.Key); ok {
			out[r.Key] = ms.view(a, r.Key, m)
		}
		name := r.Name
		if name == "" {
			name = path.Base(strings.ReplaceAll(r.Key, `\`, "/"))
		}
		if auto {
			ms.sc.Enqueue(r.Key, name)
		} else if s.ScrapeEnabled {
			ms.sc.ReadLocal(r.Key, name)
		}
	}
	return out
}

// MetaSearch searches for the match picker. kind: "", "movie" or "tv";
// source: "" (every enabled source, merged by score) or one source id.
func (a *AppAPI) MetaSearch(query string, year int, kind string, source string) ([]scrape.Candidate, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	c, err := a.meta().sc.Search(ctx, strings.TrimSpace(query), year, kind, source)
	if c == nil {
		c = []scrape.Candidate{}
	}
	return c, err
}

// MetaBackdrop is the address of a match's backdrop at its original size
// (fetched on the first call), or "" when there is none better.
func (a *AppAPI) MetaBackdrop(key string) string {
	ms := a.meta()
	return ms.img(a, ms.sc.FullBackdrop(context.Background(), key))
}

// MetaGuess is what a file name says, to fill the picker's search box.
func (a *AppAPI) MetaGuess(name string) scrape.Guess { return scrape.ParseName(name) }

// MetaApply matches a file by hand (kept: never re-matched automatically).
// source is the candidate's source ("" = TMDB).
func (a *AppAPI) MetaApply(key, source, kind string, id, season, episode int) (MetaView, error) {
	ms := a.meta()
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	m, err := ms.sc.Apply(ctx, key, source, kind, id, season, episode)
	if err != nil {
		return MetaView{}, err
	}
	v := ms.view(a, key, m)
	MetaEvent.Broadcast(MetaChange{Key: key, Meta: &v})
	return v, nil
}

// MetaForget drops a file's match (it is matched again automatically
// when 自动刮削 is on).
func (a *AppAPI) MetaForget(key string) error {
	err := a.meta().store.Forget(key)
	MetaEvent.Broadcast(MetaChange{Key: key})
	return err
}

// MetaCancel takes a file's match away and leaves it unmatched (取消匹配).
func (a *AppAPI) MetaCancel(key string) error {
	err := a.meta().store.Block(key, time.Now().UnixMilli())
	MetaEvent.Broadcast(MetaChange{Key: key})
	return err
}

// MetaProviders lists the metadata sources for the settings page: what
// each is good for, whether it needs a key and is ready, and whether a
// TMDB key is built in (never the key itself).
func (a *AppAPI) MetaProviders() []scrape.ProviderInfo { return a.meta().sc.Providers() }

// MetaTestKey checks a TMDB key with one search, without saving it.
func (a *AppAPI) MetaTestKey(key string) error {
	if strings.TrimSpace(key) == "" {
		return scrape.ErrNoKey
	}
	sc := scrape.New(scrape.NewStore(filepath.Join(a.store.DataDir, "meta")), func() scrape.Config {
		return scrape.Config{TMDBKey: key, Language: "zh-CN", Providers: []string{"tmdb"}, TMDBBase: a.store.Snapshot().Settings.TMDBAPIURL}
	})
	sc.UseClient(onlineClient(15 * time.Second))
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	c, err := sc.Search(ctx, "Inception", 2010, "movie", "tmdb")
	if err != nil {
		return err
	}
	if len(c) == 0 {
		return errors.New(i18n.T("svc.err.tmdbEmpty"))
	}
	return nil
}

// MetaMirrors are the addresses the film data comes from instead of the
// sources' own ("" = those).
type MetaMirrors struct {
	TMDBAPI      string `json:"tmdbApi"`
	TMDBImage    string `json:"tmdbImage"`
	BangumiAPI   string `json:"bangumiApi"`
	BangumiImage string `json:"bangumiImage"`
}

// MetaSetMirrors checks the addresses given and keeps them all, or none:
// the errors say which don't work (by field).
func (a *AppAPI) MetaSetMirrors(m MetaMirrors) (map[string]string, error) {
	errs := map[string]string{}
	clean := func(what, s string) string {
		out := scrape.CleanMirror(what, s)
		if strings.TrimSpace(s) != "" && out == "" {
			errs[what] = i18n.T("svc.err.mirrorAddress")
		}
		return out
	}
	m = MetaMirrors{clean("tmdbApi", m.TMDBAPI), clean("tmdbImage", m.TMDBImage), clean("bangumiApi", m.BangumiAPI), clean("bangumiImage", m.BangumiImage)}
	if len(errs) > 0 {
		return errs, nil
	}
	s := a.store.Snapshot().Settings
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	c := scrape.Config{TMDBKey: s.TmdbKey, Language: "zh-CN", TMDBBase: m.TMDBAPI, ImageBase: m.TMDBImage, BangumiBase: m.BangumiAPI, BangumiImageBase: m.BangumiImage}
	for what, err := range scrape.TestMirrors(ctx, onlineClient(15*time.Second), c) {
		errs[what] = err.Error()
	}
	if len(errs) > 0 {
		return errs, nil
	}
	err := a.store.Update(func(st *store.State) {
		st.Settings.TMDBAPIURL, st.Settings.TMDBImageURL = m.TMDBAPI, m.TMDBImage
		st.Settings.BangumiAPIURL, st.Settings.BangumiImageURL = m.BangumiAPI, m.BangumiImage
	})
	a.settingsChanged("")
	return errs, err
}

// MetaCacheInfo reports the scraped data's size on disk.
func (a *AppAPI) MetaCacheInfo() map[string]int64 {
	b, n := a.meta().store.Size()
	return map[string]int64{"bytes": b, "files": int64(n)}
}

// MetaClear deletes every match and cached picture.
func (a *AppAPI) MetaClear() error {
	a.meta().sc.ClearPartial()
	return a.meta().store.Clear()
}
