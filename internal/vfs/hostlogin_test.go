//go:build ios || hosttest

package vfs

import (
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// Who waited for a sign-in that failed takes its answer; who comes later
// tries again.
func TestWaitersTakeAFailedSignIn(t *testing.T) {
	var n atomic.Int32
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/Users/AuthenticateByName" {
			n.Add(1)
			time.Sleep(200 * time.Millisecond)
		}
		w.WriteHeader(http.StatusUnauthorized)
	}))
	defer ts.Close()
	srv := serverFor("Jellyfin", ts.URL)
	srv.ID, srv.Username, srv.Password = "failed-sign-in", "alice", "wrong"
	ask := func(many int, want int32) {
		t.Helper()
		var wg sync.WaitGroup
		for range many {
			wg.Add(1)
			go func() {
				defer wg.Done()
				if _, err := MediaServerItems(srv, "http://gw", MSQuery{}); err == nil {
					t.Error("no error")
				}
			}()
		}
		wg.Wait()
		if got := n.Load(); got != want {
			t.Errorf("%d sign-ins, want %d", got, want)
		}
	}
	ask(12, 1)
	ask(1, 2)
}
