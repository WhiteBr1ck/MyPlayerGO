package update

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

// quick shortens the waits for the test.
func quick(t *testing.T) {
	idle, ps, win, few := idleTimeout, pauses, slowWindow, slowBytes
	idleTimeout, pauses = 200*time.Millisecond, []time.Duration{time.Millisecond, 2 * time.Millisecond, 4 * time.Millisecond, 8 * time.Millisecond, 8 * time.Millisecond}
	t.Cleanup(func() { idleTimeout, pauses, slowWindow, slowBytes = idle, ps, win, few })
}

func payload(n int) []byte {
	b := make([]byte, n)
	rand.New(rand.NewSource(int64(n))).Read(b)
	return b
}

// line serves data, with Range unless plain, and cuts each answer off after
// run bytes (0: never).
type line struct {
	data  []byte
	run   int
	plain bool
	hits  atomic.Int32
	seen  []string // Range headers
	agent string
}

func (l *line) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	l.hits.Add(1)
	l.seen = append(l.seen, r.Header.Get("Range"))
	l.agent = r.UserAgent()
	from := 0
	if h := r.Header.Get("Range"); h != "" && !l.plain {
		_, _ = fmt.Sscanf(h, "bytes=%d-", &from)
		w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", from, len(l.data)-1, len(l.data)))
	}
	rest := l.data[from:]
	w.Header().Set("Content-Length", fmt.Sprint(len(rest)))
	if from > 0 {
		w.WriteHeader(http.StatusPartialContent)
	}
	if l.run > 0 && len(rest) > l.run {
		_, _ = w.Write(rest[:l.run])
		w.(http.Flusher).Flush()
		panic(http.ErrAbortHandler)
	}
	_, _ = w.Write(rest)
}

func serve(t *testing.T, h http.Handler) string {
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	return srv.URL
}

// stalled takes a request and never answers.
var stalled = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { <-r.Context().Done() })

func job(t *testing.T, data []byte, urls ...string) Job {
	return Job{URLs: urls, Part: filepath.Join(t.TempDir(), "x.part"), Size: int64(len(data)), SHA256: sha(data)}
}

func wantFile(t *testing.T, j Job, data []byte) {
	t.Helper()
	if got, _ := os.ReadFile(j.Part); !bytes.Equal(got, data) {
		t.Fatalf("got %d bytes, want %d the same", len(got), len(data))
	}
}

// Far more breaks than there are pauses: each brings something, so the
// download carries on.
func TestGetBrokenLine(t *testing.T) {
	quick(t)
	data := payload(1_000_000)
	l := &line{data: data, run: 50_000}
	j := job(t, data, serve(t, l))
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if l.hits.Load() < 15 || !strings.HasPrefix(l.agent, "MyPlayerGO/") {
		t.Fatalf("%d tries as %q", l.hits.Load(), l.agent)
	}
}

func TestGetWithoutRange(t *testing.T) {
	quick(t)
	data := payload(300_000)
	l := &line{data: data, plain: true}
	j := job(t, data, serve(t, l))
	_ = os.WriteFile(j.Part, data[:100_000], 0o644)
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)

	// One that also always breaks off at the same place is given up.
	l = &line{data: data, plain: true, run: 100_000}
	j = job(t, data, serve(t, l))
	if err := Get(context.Background(), &http.Client{}, j); err == nil {
		t.Fatal("no progress should end it")
	}
	if n := int(l.hits.Load()); n != len(pauses)+2 {
		t.Fatalf("%d tries", n)
	}
}

func TestGetStalledMovesToMirror(t *testing.T) {
	quick(t)
	data := payload(300_000)
	l := &line{data: data}
	j := job(t, data, serve(t, stalled), serve(t, l))
	_ = os.WriteFile(j.Part, data[:100_000], 0o644)
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if l.seen[0] != "bytes=100000-" || l.hits.Load() != 1 {
		t.Fatalf("mirror asked %q", l.seen)
	}
	if strings.Contains(l.agent, "MyPlayerGO") {
		t.Fatalf("a mirror was told %q", l.agent)
	}
}

// The mirror goes on where the file's own address broke off.
func TestGetMirrorTakesOver(t *testing.T) {
	quick(t)
	data := payload(300_000)
	own := &line{data: data, run: 10_000}
	l := &line{data: data}
	j := job(t, data, serve(t, own), serve(t, l))
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if own.hits.Load() != 2 || l.hits.Load() != 1 || l.seen[0] != "bytes=20000-" {
		t.Fatalf("own %d, mirror %q", own.hits.Load(), l.seen)
	}
}

func TestGetStalledForGood(t *testing.T) {
	quick(t)
	data := payload(1000)
	j := job(t, data, serve(t, stalled))
	if err := Get(context.Background(), &http.Client{}, j); !errors.Is(err, ErrStalled) {
		t.Fatal(err)
	}
}

func TestGetSlowSourceIsLeft(t *testing.T) {
	quick(t)
	idleTimeout, slowWindow, slowBytes = 5*time.Second, 50*time.Millisecond, 100_000
	data := payload(300_000)
	crawl := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", fmt.Sprint(len(data)))
		for i := range data {
			if _, err := w.Write(data[i : i+1]); err != nil {
				return
			}
			w.(http.Flusher).Flush()
			time.Sleep(5 * time.Millisecond)
		}
	})
	l := &line{data: data}
	j := job(t, data, serve(t, crawl), serve(t, l))
	start := time.Now()
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if !strings.HasPrefix(l.seen[0], "bytes=") || time.Since(start) > 3*time.Second {
		t.Fatalf("mirror asked %q after %v", l.seen, time.Since(start))
	}
}

// Error pages, refusals and another file's size never touch what is there.
func TestGetWrongAnswersKeepPart(t *testing.T) {
	quick(t)
	data := payload(300_000)
	page := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html")
		_, _ = w.Write([]byte("<html>blocked</html>"))
	})
	short := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { // 206 of something else
		w.Header().Set("Content-Range", "bytes 0-99/100")
		w.WriteHeader(http.StatusPartialContent)
		_, _ = w.Write(make([]byte, 100))
	})
	changed := &line{data: payload(299_999)}
	j := job(t, data, serve(t, http.NotFoundHandler()), serve(t, page), serve(t, short), serve(t, changed))
	_ = os.WriteFile(j.Part, data[:100_000], 0o644)
	err := Get(context.Background(), &http.Client{}, j)
	var code StatusError
	if !errors.As(err, &code) || code != 404 {
		t.Fatalf("the own address's answer should be told: %v", err)
	}
	wantFile(t, j, data[:100_000])
}

func TestGetWrongHash(t *testing.T) {
	quick(t)
	data := payload(300_000)
	bad := payload(300_000)
	bad[200_000] ^= 1

	// The file changed: refused, nothing kept.
	l := &line{data: bad}
	j := job(t, data, serve(t, l))
	if err := Get(context.Background(), &http.Client{}, j); !errors.Is(err, ErrChecksum) || l.hits.Load() != 1 {
		t.Fatalf("%v after %d tries", err, l.hits.Load())
	}
	if _, err := os.Stat(j.Part); !os.IsNotExist(err) {
		t.Fatal("bad part kept")
	}

	// A spoilt older part: once more from the start.
	j = job(t, data, serve(t, &line{data: data}))
	_ = os.WriteFile(j.Part, make([]byte, 100_000), 0o644)
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)

	// A mirror that serves something else is left out the second time.
	own := &line{data: data, run: 100_000}
	l = &line{data: bad}
	j = job(t, data, serve(t, own), serve(t, l))
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if l.hits.Load() != 1 {
		t.Fatalf("bad mirror asked %d times", l.hits.Load())
	}
}

// A quit mid-way: what arrived is there for the next start.
func TestGetAfterRestart(t *testing.T) {
	quick(t)
	data := payload(1_000_000)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	first := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Length", fmt.Sprint(len(data)))
		_, _ = w.Write(data[:400_000])
		w.(http.Flusher).Flush()
		time.Sleep(50 * time.Millisecond)
		cancel()
		<-r.Context().Done()
	})
	j := job(t, data, serve(t, first))
	if err := Get(ctx, &http.Client{}, j); !errors.Is(err, context.Canceled) {
		t.Fatal(err)
	}
	l := &line{data: data}
	j.URLs = []string{serve(t, l)}
	if err := Get(context.Background(), &http.Client{}, j); err != nil {
		t.Fatal(err)
	}
	wantFile(t, j, data)
	if l.seen[0] != "bytes=400000-" {
		t.Fatalf("asked %q", l.seen)
	}
}
