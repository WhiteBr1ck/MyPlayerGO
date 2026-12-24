package vfs

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// Many requests at once sign in once, and once more when the server has ended
// the session. The server keeps the newest token only, as Jellyfin does.
func TestOneSignInForAll(t *testing.T) {
	var signIns atomic.Int32
	var valid atomic.Value
	valid.Store("")
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		time.Sleep(5 * time.Millisecond)
		if r.URL.Path == "/Users/AuthenticateByName" {
			tok := fmt.Sprint("t", signIns.Add(1))
			valid.Store(tok)
			fmt.Fprintf(w, `{"AccessToken":%q,"User":{"Id":"u1"}}`, tok)
			return
		}
		if r.Header.Get("X-Emby-Token") != valid.Load() {
			w.WriteHeader(401)
			return
		}
		fmt.Fprint(w, `{"Items":[]}`)
	}))
	defer ts.Close()
	srv := serverFor("Jellyfin", ts.URL)
	srv.ID, srv.Username, srv.Password = "one-sign-in", "alice", "secret"
	all := func(want int32) {
		t.Helper()
		var wg sync.WaitGroup
		for range 20 {
			wg.Add(1)
			go func() {
				defer wg.Done()
				if _, err := MediaServerItems(srv, "http://gw", MSQuery{}); err != nil {
					t.Error(err)
				}
			}()
		}
		wg.Wait()
		if n := signIns.Load(); n != want {
			t.Errorf("%d sign-ins, want %d", n, want)
		}
	}
	all(1)
	valid.Store("ended by the server")
	all(2)
	if _, err := mbAuth(srv, true); err != nil || signIns.Load() != 3 {
		t.Errorf("a forced sign-in: %v, %d", err, signIns.Load())
	}
}
