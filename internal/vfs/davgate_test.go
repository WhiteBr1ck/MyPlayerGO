package vfs

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestDavLimits(t *testing.T) {
	dav := func(host string) store.MountServer {
		return store.MountServer{Protocol: "WebDAV", Scheme: "http", Host: host}
	}
	with := func(s store.MountServer, rate float64, parallel int) store.MountServer {
		s.ReqRate, s.ReqParallel = rate, parallel
		return s
	}
	d115, quark, nas := dav("115-00112233aa.drive.invalid"), dav("quark-00112233aa.drive.invalid"), dav("nas.lan")
	for _, c := range []struct {
		srv      store.MountServer
		rate     float64
		parallel int
	}{
		{d115, 2, 2}, {quark, 5, 2}, {nas, 0, 0},
		{with(quark, 0.5, 1), 0.5, 1}, {with(quark, -1, -1), 0, 0}, {with(nas, 1, 4), 1, 4},
	} {
		if r, p := davLimits(c.srv); r != c.rate || p != c.parallel {
			t.Errorf("%s %v/%d: %v a second, %d at once", c.srv.Host, c.srv.ReqRate, c.srv.ReqParallel, r, p)
		}
	}
}

// davFake is a WebDAV server of folders /a../e under /, each with one film.
func davFake(t *testing.T, before func(p string) int) store.MountServer {
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if code := before(r.URL.Path); code != 0 {
			w.WriteHeader(code)
			return
		}
		one := func(p string, dir bool) string {
			kind := ""
			if dir {
				kind = "<d:collection/>"
			}
			return fmt.Sprintf("<d:response><d:href>%s</d:href><d:propstat><d:prop><d:resourcetype>%s</d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>", p, kind)
		}
		body := one(r.URL.Path, true)
		if r.URL.Path == "/" {
			for _, d := range []string{"a", "b", "c", "d", "e"} {
				body += one("/"+d+"/", true)
			}
		} else {
			body += one(strings.TrimRight(r.URL.Path, "/")+"/film.mkv", false)
		}
		w.WriteHeader(207)
		fmt.Fprint(w, `<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">`+body+`</d:multistatus>`)
	}))
	t.Cleanup(ts.Close)
	u, _ := url.Parse(ts.URL)
	port, _ := strconv.Atoi(u.Port())
	return store.MountServer{ID: "w", Name: "w", Protocol: "WebDAV", Scheme: "http", Host: u.Hostname(), Port: port, LibraryPaths: []string{"/"}}
}

func TestDavGate(t *testing.T) {
	var live, most atomic.Int32
	srv := davFake(t, func(string) int {
		if n := live.Add(1); n > most.Load() {
			most.Store(n)
		}
		time.Sleep(20 * time.Millisecond)
		live.Add(-1)
		return 0
	})
	srv.ReqRate, srv.ReqParallel = 20, 2
	at := time.Now()
	var wg sync.WaitGroup
	for range 9 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := ListDir(srv, "", "/a"); err != nil {
				t.Error(err)
			}
		}()
	}
	wg.Wait()
	if d := time.Since(at); d < 390*time.Millisecond {
		t.Errorf("nine requests at 20 a second took %v", d)
	}
	if most.Load() > 2 {
		t.Errorf("%d at the same time", most.Load())
	}
}

func TestScanRests(t *testing.T) {
	defer func(d time.Duration) { davPause = d }(davPause)
	davPause = 10 * time.Millisecond

	// Refused once: it rests and goes on.
	var asked atomic.Int32
	once := davFake(t, func(p string) int {
		if p == "/b/" && asked.Add(1) == 1 {
			return 429
		}
		return 0
	})
	if items, gaps, err := ScanGaps(once, "", 100); err != nil || len(items) != 5 || len(gaps) != 0 {
		t.Errorf("refused once: %d films, gaps %v, %v", len(items), gaps, err)
	}

	// Refused for good after the first folder: it gives up, the rest are gaps.
	var n atomic.Int32
	shut := davFake(t, func(p string) int {
		n.Add(1)
		if p != "/" && p != "/a/" {
			return 429
		}
		return 0
	})
	items, gaps, err := ScanGaps(shut, "", 100)
	if err != nil || len(items) != 1 || len(gaps) != 4 {
		t.Errorf("shut: %d films, gaps %v, %v", len(items), gaps, err)
	}
	// Five looks for a Blu-ray among the folders come on top.
	if n.Load() != 5+2+2*refusals {
		t.Errorf("shut: asked %d times", n.Load())
	}
}
