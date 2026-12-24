package scrape

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

// Where a source can't be reached, the user names another address for it (a
// mirror), and TMDB's own second addresses are tried by themselves.

// CleanMirror makes a typed address usable as the base of what: "tmdbApi",
// "tmdbImage", "bangumiApi" or "bangumiImage". "" when it isn't one.
func CleanMirror(what, s string) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return ""
	}
	if !strings.Contains(s, "://") {
		s = "https://" + s
	}
	u, err := url.Parse(s)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" || u.User != nil {
		return ""
	}
	u.RawQuery, u.Fragment = "", ""
	out := strings.TrimRight(u.String(), "/")
	// The mirrors people pass around are named by their host alone.
	path := strings.TrimRight(u.Path, "/")
	switch {
	case what == "tmdbApi" && path == "":
		out += "/3"
	case what == "tmdbImage" && path == "":
		out += "/t/p"
	case what == "bangumiApi":
		out = strings.TrimSuffix(out, "/v0")
	}
	return out
}

// A film and its poster that every copy of TMDB has, and one of Bangumi's.
const (
	testPoster = "/w92/qJ2tW6WMUDux911r6m7haRef0WH.jpg"
	testCover  = "/r/200/pic/cover/l/c2/0a/12_q23bZ.jpg"
)

// TestMirrors asks each address c names (clean) for something it must have, and
// returns what went wrong by CleanMirror's names.
func TestMirrors(ctx context.Context, hc *http.Client, c Config) map[string]error {
	sc := New(nil, func() Config { return c })
	sc.hc = hc // the address itself, no second one
	full := sc.config()
	tests := map[string]func() error{}
	if c.TMDBBase != "" {
		tests["tmdbApi"] = func() error {
			p, err := sc.provider(full, "tmdb")
			if err != nil {
				return i18n.Error("scrape.err.mirrorNeedsKey")
			}
			return found(p.search(ctx, "movie", "Inception", 2010))
		}
	}
	if c.BangumiBase != "" {
		tests["bangumiApi"] = func() error {
			p, err := sc.provider(full, "bangumi")
			if err != nil {
				return err
			}
			return found(p.search(ctx, "", "CLANNAD", 0))
		}
	}
	if c.ImageBase != "" {
		tests["tmdbImage"] = func() error { return picture(ctx, hc, full.ImageBase+testPoster) }
	}
	if c.BangumiImageBase != "" {
		tests["bangumiImage"] = func() error { return picture(ctx, hc, full.BangumiImageBase+testCover) }
	}
	out := map[string]error{}
	var mu sync.Mutex
	var wg sync.WaitGroup
	for what, test := range tests {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if err := test(); err != nil {
				mu.Lock()
				out[what] = err
				mu.Unlock()
			}
		}()
	}
	wg.Wait()
	return out
}

func found(l []*cand, err error) error {
	if err == nil && len(l) == 0 {
		return i18n.Error("scrape.err.mirrorEmpty")
	}
	return err
}

func picture(ctx context.Context, hc *http.Client, u string) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", userAgent)
	resp, err := hc.Do(req)
	if err != nil {
		return netError(ctx, req.URL.Host, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK || !strings.HasPrefix(resp.Header.Get("Content-Type"), "image/") {
		return fmt.Errorf("%s", i18n.T("scrape.err.mirrorNoPicture", resp.StatusCode))
	}
	return nil
}

// officialTMDB says that base is TMDB's own. Only those get the key that is
// built in: it belongs to all users, and whoever runs a mirror sees it.
func officialTMDB(base string) bool {
	if base == "" {
		return true
	}
	u, err := url.Parse(base)
	return err == nil && u.Scheme == "https" && (u.Host == "api.themoviedb.org" || u.Host == "api.tmdb.org")
}

// secondHosts are TMDB's other addresses for the same things.
var secondHosts = map[string]string{"api.themoviedb.org": "api.tmdb.org", "image.tmdb.org": "images.tmdb.org"}

const (
	firstTry   = 6 * time.Second  // for the answer to begin, before the second address
	secondKeep = 10 * time.Minute // it stays with the one that answered
)

// fallback asks a host's second address when the first doesn't answer.
type fallback struct {
	next http.RoundTripper
	mu   sync.Mutex
	// until: the host is asked at its second address first until then.
	until map[string]time.Time
}

func withFallback(hc *http.Client) *http.Client {
	if _, ok := hc.Transport.(*fallback); ok {
		return hc
	}
	own := *hc
	next := hc.Transport
	if next == nil {
		next = http.DefaultTransport
	}
	own.Transport = &fallback{next: next, until: map[string]time.Time{}}
	return &own
}

func (f *fallback) RoundTrip(r *http.Request) (*http.Response, error) {
	second := secondHosts[r.URL.Host]
	if second == "" || r.Body != nil {
		return f.next.RoundTrip(r)
	}
	f.mu.Lock()
	swapped := time.Now().Before(f.until[r.URL.Host])
	f.mu.Unlock()
	hosts := [2]string{r.URL.Host, second}
	if swapped {
		hosts = [2]string{second, r.URL.Host}
	}
	resp, err := f.try(r, hosts[0], firstTry)
	if err == nil || r.Context().Err() != nil {
		return resp, err
	}
	resp, err2 := f.next.RoundTrip(to(r.Context(), r, hosts[1]))
	if err2 != nil {
		return nil, err
	}
	f.mu.Lock()
	if swapped {
		delete(f.until, r.URL.Host)
	} else {
		f.until[r.URL.Host] = time.Now().Add(secondKeep)
	}
	f.mu.Unlock()
	return resp, nil
}

func to(ctx context.Context, r *http.Request, host string) *http.Request {
	c := r.Clone(ctx)
	c.URL.Host, c.Host = host, ""
	return c
}

// try gives the answer d to begin; its body then takes the time it takes.
func (f *fallback) try(r *http.Request, host string, d time.Duration) (*http.Response, error) {
	ctx, cancel := context.WithCancel(r.Context())
	t := time.AfterFunc(d, cancel)
	resp, err := f.next.RoundTrip(to(ctx, r, host))
	if !t.Stop() && err == nil {
		resp.Body.Close()
		err = context.DeadlineExceeded
	}
	if err != nil {
		cancel()
		return nil, err
	}
	resp.Body = &cancelBody{resp.Body, cancel}
	return resp, nil
}

type cancelBody struct {
	io.ReadCloser
	cancel context.CancelFunc
}

func (b *cancelBody) Close() error {
	defer b.cancel()
	return b.ReadCloser.Close()
}
