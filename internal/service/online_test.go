package service

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync/atomic"
	"testing"

	"golang.org/x/net/webdav"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// The scraper's requests go through the proxy.
func TestScraperClientUsesProxy(t *testing.T) {
	defer proxy.Set(proxy.System, "")
	var asked atomic.Value
	ps := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { asked.Store(r.URL.Host) }))
	defer ps.Close()
	proxy.Set(proxy.Custom, ps.URL)
	resp, err := onlineClient(0).Get("http://api.example.org/3")
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if asked.Load() != "api.example.org" {
		t.Fatalf("proxy saw %v", asked.Load())
	}
}

// A server that is off keeps its films in the library; a folder that can't
// be read keeps its own; what is really gone goes.
func TestOfflineServerKeepsItsFilms(t *testing.T) {
	fs := webdav.NewMemFS()
	put := func(p string) {
		f, err := fs.OpenFile(t.Context(), p, os.O_RDWR|os.O_CREATE|os.O_TRUNC, 0o644)
		if err != nil {
			t.Fatal(err)
		}
		_, _ = f.Write([]byte("x"))
		_ = f.Close()
	}
	for _, d := range []string{"/films", "/films/a", "/films/b", "/shows"} {
		_ = fs.Mkdir(t.Context(), d, 0o755)
	}
	put("/films/a/One.mkv")
	put("/films/b/Two.mkv")
	put("/shows/Three.mkv")
	var broken atomic.Value // the path that answers 503, "*" for all
	broken.Store("")
	dav := &webdav.Handler{FileSystem: fs, LockSystem: webdav.NewMemLS()}
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if b := broken.Load().(string); b == "*" || b != "" && strings.HasPrefix(r.URL.Path, b) {
			w.WriteHeader(503)
			return
		}
		dav.ServeHTTP(w, r)
	}))
	defer ts.Close()
	u, _ := url.Parse(ts.URL)
	port := 0
	for _, c := range u.Port() {
		port = port*10 + int(c-'0')
	}
	a := newTestAPI(t)
	a.gateway = &vfs.Gateway{BaseURL: "http://127.0.0.1:1"}
	_ = a.store.Update(func(st *store.State) {
		st.Settings.SearchIndexOff = true
		st.Servers = []store.MountServer{{ID: "w", Name: "w", Protocol: "WebDAV", Scheme: "http", Host: "127.0.0.1", Port: port, LibraryPaths: []string{"/films", "/shows"}}}
	})
	scan := func() string {
		var out []string
		for _, m := range a.ScanAllSources() {
			out = append(out, strings.TrimSuffix(filepath.Base(m.Path), ".mkv"))
		}
		sort.Strings(out)
		return strings.Join(out, " ")
	}
	expect := func(step, want string) {
		t.Helper()
		if got := scan(); got != want {
			t.Fatalf("%s: %q, want %q (%+v)", step, got, want, statusOf(a, "w"))
		}
	}
	expect("online", "One Three Two")
	broken.Store("*")
	expect("off", "One Three Two")
	expect("still off", "One Three Two")
	if s := statusOf(a, "w"); s.Status != "error" || s.ItemCount != 3 {
		t.Fatalf("status %s, %d items", s.Status, s.ItemCount)
	}
	broken.Store("/films/a")
	expect("one folder unreadable", "One Three Two")
	broken.Store("/films")
	expect("one library unreadable", "One Three Two")
	broken.Store("")
	_ = fs.RemoveAll(t.Context(), "/films/a")
	expect("a film deleted", "Three Two")
	_ = fs.RemoveAll(t.Context(), "/shows")
	expect("a library deleted", "Two")
	broken.Store("*")
	_ = a.store.Update(func(st *store.State) { st.Servers[0].LibraryPaths = []string{"/shows"} })
	expect("taken out of the library while off", "")
}
