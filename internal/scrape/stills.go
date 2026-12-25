package scrape

import (
	"context"
	"fmt"
	"net/url"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
)

// 剧照: TMDB's pictures of a film or show, or of one episode. Only their
// names are asked for; each is fetched when it is shown (StillImage).

const maxStills = 24

type stillsEntry struct {
	at   time.Time
	list []string
}

var stillsMemo = struct {
	sync.Mutex
	m map[string]stillsEntry
}{m: map[string]stillsEntry{}}

func (sc *Scraper) tmdb() (*tmdb, error) {
	p, err := sc.provider(sc.config(), "tmdb")
	if err != nil {
		return nil, err
	}
	return p.(*tmdb), nil
}

// StillsOf are the names of TMDB's pictures of a match, best first. An
// episode's own come first, then its show's.
func (sc *Scraper) StillsOf(ctx context.Context, key string) []string {
	m, ok := sc.store.Get(key)
	if !ok || m.Source != "tmdb" || m.ID == 0 {
		return nil
	}
	return sc.Stills(ctx, m.Kind, m.ID, m.Season, m.Episode)
}

// Stills are the names of TMDB's pictures of a film ("movie"), a show
// ("tv") or, with season and episode, an episode.
func (sc *Scraper) Stills(ctx context.Context, kind string, id, season, episode int) []string {
	if id <= 0 || kind != "movie" && kind != "tv" {
		return nil
	}
	k := fmt.Sprintf("%s/%d/%d/%d", kind, id, season, episode)
	stillsMemo.Lock()
	e, ok := stillsMemo.m[k]
	stillsMemo.Unlock()
	if ok && time.Since(e.at) < 6*time.Hour {
		return e.list
	}
	c, err := sc.tmdb()
	if err != nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	var out []string
	add := func(list []tmdbImage) {
		// Without words on them, then by votes.
		slices.SortStableFunc(list, func(a, b tmdbImage) int {
			if (a.Lang == "") != (b.Lang == "") {
				if a.Lang == "" {
					return -1
				}
				return 1
			}
			switch {
			case a.Vote > b.Vote:
				return -1
			case a.Vote < b.Vote:
				return 1
			}
			return b.Width - a.Width
		})
		for _, im := range list {
			n := strings.TrimPrefix(im.FilePath, "/")
			if len(out) < maxStills && im.Lang == "" && reStill.MatchString(n) && !slices.Contains(out, n) {
				out = append(out, n)
			}
		}
	}
	var body struct {
		Stills    []tmdbImage `json:"stills"`
		Backdrops []tmdbImage `json:"backdrops"`
	}
	failed := false
	if kind == "tv" && season > 0 && episode > 0 {
		if c.get(ctx, fmt.Sprintf("/tv/%d/season/%d/episode/%d/images", id, season, episode), url.Values{}, &body) == nil {
			add(body.Stills)
		} else {
			failed = true
		}
	}
	if len(out) < 6 {
		q := url.Values{}
		q.Set("include_image_language", "null")
		if c.get(ctx, fmt.Sprintf("/%s/%d/images", kind, id), q, &body) == nil {
			add(body.Backdrops)
		} else {
			failed = true
		}
	}
	if !failed {
		stillsMemo.Lock()
		stillsMemo.m[k] = stillsEntry{time.Now(), out}
		stillsMemo.Unlock()
	}
	return out
}

var reStill = regexp.MustCompile(`^[A-Za-z0-9_-]{8,64}\.(?:jpg|jpeg|png|webp)$`)

// StillImage is the file of one of them, size "w300", "w780" or
// "original", fetched on the first call; "" when it can't be had.
func (sc *Scraper) StillImage(ctx context.Context, name, size string) string {
	if !reStill.MatchString(name) || size != "w300" && size != "w780" && size != "original" {
		return ""
	}
	c, err := sc.tmdb()
	if err != nil {
		return ""
	}
	ctx, cancel := context.WithTimeout(ctx, time.Minute)
	defer cancel()
	return sc.store.ImagePath(c.download(ctx, sc.store, "/"+name, size))
}
