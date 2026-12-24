package scrape

import (
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
)

func TestCleanMirror(t *testing.T) {
	for _, c := range [][3]string{
		{"tmdbApi", "tmdb.example.com", "https://tmdb.example.com/3"},
		{"tmdbApi", " https://x.dev/tmdb/3/ ", "https://x.dev/tmdb/3"},
		{"tmdbImage", "http://img.example.com/", "http://img.example.com/t/p"},
		{"tmdbImage", "https://img.example.com/t/p", "https://img.example.com/t/p"},
		{"bangumiApi", "https://b.example.com/v0", "https://b.example.com"},
		{"bangumiImage", "b.example.com?x=1#y", "https://b.example.com"},
		{"tmdbApi", "ftp://x", ""}, {"tmdbApi", "https://", ""}, {"tmdbApi", "https://u:p@x.dev", ""}, {"tmdbApi", "", ""},
	} {
		if got := CleanMirror(c[0], c[1]); got != c[2] {
			t.Errorf("%s %q = %q, want %q", c[0], c[1], got, c[2])
		}
	}
}

// The key that is built in goes to TMDB alone.
func TestBuiltinKeyStaysOfficial(t *testing.T) {
	old := BuiltinTMDBKey
	BuiltinTMDBKey = "builtin"
	defer func() { BuiltinTMDBKey = old }()
	for base, want := range map[string]string{"": "builtin", "api.tmdb.org": "builtin", "https://api.themoviedb.org/3": "builtin", "http://api.tmdb.org": "", "tmdb.example.com": "", "api.tmdb.org.example.com": ""} {
		sc := New(NewStore(t.TempDir()), func() Config { return Config{TMDBBase: CleanMirror("tmdbApi", base)} })
		if got := sc.config().TMDBKey; got != want {
			t.Errorf("%q gets %q", base, got)
		}
	}
	sc := New(NewStore(t.TempDir()), func() Config { return Config{TMDBBase: "https://tmdb.example.com/3", TMDBKey: "own"} })
	if got := sc.config().TMDBKey; got != "own" {
		t.Errorf("own key: %q", got)
	}
}

type rtFunc func(*http.Request) (*http.Response, error)

func (f rtFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestFallbackHost(t *testing.T) {
	var asked []string
	down := map[string]bool{"api.themoviedb.org": true}
	hc := withFallback(&http.Client{Transport: rtFunc(func(r *http.Request) (*http.Response, error) {
		asked = append(asked, r.URL.Host)
		if down[r.URL.Host] {
			return nil, errors.New("refused")
		}
		return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader("ok")), Request: r}, nil
	})})
	get := func(u, want string) {
		t.Helper()
		asked = nil
		resp, err := hc.Get(u)
		if err == nil {
			b, _ := io.ReadAll(resp.Body)
			resp.Body.Close()
			if string(b) != "ok" {
				t.Errorf("body %q", b)
			}
		}
		if got := strings.Join(asked, " "); got != want {
			t.Errorf("%s asked %q, want %q (%v)", u, got, want, err)
		}
	}
	get("https://api.themoviedb.org/3/x", "api.themoviedb.org api.tmdb.org")
	get("https://api.themoviedb.org/3/x", "api.tmdb.org") // stays with it
	get("https://image.tmdb.org/t/p/x", "image.tmdb.org")
	get("https://api.bgm.tv/x", "api.bgm.tv")
	down["api.tmdb.org"], down["api.themoviedb.org"] = true, false
	get("https://api.themoviedb.org/3/x", "api.tmdb.org api.themoviedb.org")
	get("https://api.themoviedb.org/3/x", "api.themoviedb.org") // and back
}

func TestBlocked(t *testing.T) {
	st := NewStore(t.TempDir())
	sc := New(st, func() Config { return Config{Providers: []string{"tvmaze"}} })
	if err := st.Put("s|a.mkv", Meta{Source: "tvmaze", ID: 1, Title: "A"}); err != nil {
		t.Fatal(err)
	}
	if err := st.Block("s|a.mkv", 5); err != nil {
		t.Fatal(err)
	}
	if _, ok := st.Get("s|a.mkv"); ok || !st.Blocked("s|a.mkv") {
		t.Fatal("still matched")
	}
	if n := sc.Add([]Job{{Key: "s|a.mkv", Name: "a.mkv"}, {Key: "s|a.mkv", Name: "a.mkv", Force: true}}); n != 0 {
		t.Fatalf("queued %d", n)
	}
	if st = NewStore(st.dir); !st.Blocked("s|a.mkv") {
		t.Fatal("forgotten")
	}
	if err := st.Put("s|a.mkv", Meta{Source: "tvmaze", ID: 1}); err != nil || st.Blocked("s|a.mkv") {
		t.Fatal("a match by hand leaves it blocked")
	}
}
