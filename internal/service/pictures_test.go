package service

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// A picture of the network is copied once, and one given up on while it was
// only prepared ahead is fetched again when it is wanted.
func TestPictureStore(t *testing.T) {
	var asked atomic.Int32
	hold := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if asked.Add(1); strings.HasPrefix(r.URL.Path, "/slow") && asked.Load() == 2 {
			select {
			case <-hold:
			case <-r.Context().Done():
				return
			}
		}
		_, _ = w.Write([]byte("picture"))
	}))
	defer srv.Close()
	defer close(hold)
	s := &pictureStore{dir: t.TempDir(), all: map[string]*readyImage{}}
	for range 2 {
		p, err := s.get(context.Background(), srv.URL+"/a.jpg", false)
		if err != nil {
			t.Fatal(err)
		}
		if b, _ := os.ReadFile(p.file); string(b) != "picture" || !strings.HasSuffix(p.file, ".jpg") {
			t.Errorf("%s: %q", p.file, b)
		}
	}
	if asked.Load() != 1 {
		t.Errorf("asked %d times", asked.Load())
	}
	ahead, stop := context.WithCancel(context.Background())
	go func() { _, _ = s.get(ahead, srv.URL+"/slow.jpg", false) }()
	for asked.Load() < 2 {
		time.Sleep(time.Millisecond)
	}
	time.AfterFunc(20*time.Millisecond, stop)
	if _, err := s.get(context.Background(), srv.URL+"/slow.jpg", false); err != nil || asked.Load() != 3 {
		t.Errorf("wanted after all: %v, asked %d times", err, asked.Load())
	}
}
