package vfs

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// mbFake answers the sign-in and hands every other request to h.
func mbFake(t *testing.T, protocol string, h http.HandlerFunc) store.MountServer {
	t.Helper()
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/Users/AuthenticateByName" {
			fmt.Fprint(w, `{"AccessToken":"tok","User":{"Id":"u1"}}`)
			return
		}
		h(w, r)
	}))
	t.Cleanup(ts.Close)
	srv := serverFor(protocol, ts.URL)
	srv.ID, srv.Username, srv.Password = "shape-"+t.Name(), "alice", "secret"
	return srv
}

// Emby numbers its genres and studios, Jellyfin names them by text; both
// open. An episode's logo is its show's, whatever the episode claims.
func TestDetailNumericIDsAndEpisodeLogo(t *testing.T) {
	for _, id := range []string{`6026711850208452`, `"6026711850208452"`} {
		srv := mbFake(t, "Emby", func(w http.ResponseWriter, r *http.Request) {
			fmt.Fprintf(w, `{"Id":"77","Name":"Pilot","Type":"Episode","GenreItems":[{"Id":%s,"Name":"动作"}],"Studios":[{"Id":%s,"Name":"MMC"},{"Id":null,"Name":"X"}],
				"People":[{"Id":"9","Name":"Ann","Type":"Actor"}],"MediaSources":[{"Id":"a","Name":"4K"},{"Id":"b","Name":"1080p"}],
				"ImageTags":{"Logo":"55"},"ParentLogoItemId":"55","ParentLogoImageTag":"55"}`, id, id)
		})
		d, err := MediaServerDetail(srv, "http://gw", "77")
		if err != nil {
			t.Fatalf("%s: %v", id, err)
		}
		if len(d.Sources) != 2 || len(d.People) != 1 || d.GenreLinks[0].ID != "6026711850208452" || d.StudioLinks[0].ID != "6026711850208452" || d.StudioLinks[1].ID != "" {
			t.Errorf("%s: %+v", id, d)
		}
		if !strings.Contains(d.LogoURL, "/55?") {
			t.Errorf("logo %q", d.LogoURL)
		}
	}
	if got, tag := logoItem("Movie", "1", "tag", "2", "t"); got != "1" || tag != "tag" {
		t.Errorf("a film's own logo: %q", got)
	}
	if got, _ := logoItem("Episode", "1", "tag", "", ""); got != "1" {
		t.Errorf("an episode's own logo without a show's: %q", got)
	}
}

// The top of the home page comes from a query a large library answers, and
// one that hangs doesn't hold the page up.
func TestHomeFeatured(t *testing.T) {
	old := featuredWait
	featuredWait = 400 * time.Millisecond
	defer func() { featuredWait = old }()
	var hang, exact atomic.Bool
	with := 20
	srv := mbFake(t, "Emby", func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if r.URL.Path != "/Users/u1/Items" || q.Get("SortBy") != "Random" {
			fmt.Fprint(w, `{"Items":[]}`)
			return
		}
		if q.Get("ImageTypes") != "" {
			exact.Store(true)
		}
		if hang.Load() || q.Get("ImageTypes") != "" && with > 3 {
			<-r.Context().Done()
			return
		}
		var items []map[string]any
		for i := 0; i < 30; i++ {
			it := map[string]any{"Id": fmt.Sprint(i), "Type": "Movie", "Name": "F"}
			if i < with || q.Get("ImageTypes") != "" {
				it["BackdropImageTags"] = []string{"x"}
			}
			items = append(items, it)
		}
		if q.Get("ImageTypes") != "" {
			items = items[:10]
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"Items": items})
	})
	h, err := MediaServerHome(srv, "http://gw")
	if err != nil || len(h.Featured) != featuredCount || exact.Load() {
		t.Fatalf("featured %d, exact %v, err %v", len(h.Featured), exact.Load(), err)
	}
	hang.Store(true)
	start := time.Now()
	h, err = MediaServerHome(srv, "http://gw")
	if err != nil || h.Featured == nil || len(h.Featured) != 0 || time.Since(start) > 3*time.Second {
		t.Fatalf("hanging: %d, %v, %v", len(h.Featured), err, time.Since(start))
	}
	hang.Store(false)
	with = 1
	if h, _ = MediaServerHome(srv, "http://gw"); len(h.Featured) != 10 {
		t.Fatalf("few backdrops: %d", len(h.Featured))
	}
}
