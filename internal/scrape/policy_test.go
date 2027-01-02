package scrape

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
)

type policyTestFolder struct {
	dir string
}

func (f policyTestFolder) ID() string   { return "mem|" + f.dir }
func (f policyTestFolder) Name() string { return filepath.Base(f.dir) }
func (f policyTestFolder) Parent() Folder {
	p := filepath.Dir(f.dir)
	if p == f.dir {
		return nil
	}
	return policyTestFolder{p}
}
func (f policyTestFolder) Sub(name string) Folder { return policyTestFolder{filepath.Join(f.dir, name)} }
func (f policyTestFolder) List() ([]DirEntry, error) {
	es, err := os.ReadDir(f.dir)
	if err != nil {
		return nil, err
	}
	out := make([]DirEntry, 0, len(es))
	for _, e := range es {
		var sz int64
		if fi, err := e.Info(); err == nil {
			sz = fi.Size()
		}
		out = append(out, DirEntry{Name: e.Name(), Dir: e.IsDir(), Size: sz})
	}
	return out, nil
}
func (f policyTestFolder) Read(name string) ([]byte, error) {
	return os.ReadFile(filepath.Join(f.dir, name))
}

func TestPolicyLocalOnlyNeverTouchesNetwork(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer srv.Close()

	mediaDir := t.TempDir()
	strmPath := filepath.Join(mediaDir, "Dune.2021.strm")
	if err := os.WriteFile(strmPath, []byte("https://example.com/dune.mkv"), 0o644); err != nil {
		t.Fatal(err)
	}
	nfo := `<movie><title>沙丘</title><year>2021</year><tmdbid>438631</tmdbid><genre>科幻</genre></movie>`
	if err := os.WriteFile(filepath.Join(mediaDir, "Dune.2021.nfo"), []byte(nfo), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(mediaDir, "Dune.2021-poster.jpg"), []byte("jpeg-bytes"), 0o644); err != nil {
		t.Fatal(err)
	}

	st := NewStore(t.TempDir())
	sc := New(st, func() Config {
		return Config{
			TMDBKey:   "fake-key",
			TMDBBase:  srv.URL,
			NFOOnline: true, // global online NFO fill is ON, policy must override it
			Providers: []string{"tmdb"},
		}
	})
	sc.Locate = func(key string) (Folder, string, bool) {
		return policyTestFolder{mediaDir}, "Dune.2021.strm", true
	}
	sc.PolicyFor = func(key string) Policy {
		return Policy{Mode: "local_only", ForceKind: "movie"}
	}

	key := "local|" + strmPath
	m, err := sc.Auto(context.Background(), key, "Dune.2021.strm")
	if err != nil {
		t.Fatalf("Auto with local_only failed: %v", err)
	}
	if hits.Load() != 0 {
		t.Fatalf("expected 0 network hits under local_only, got %d", hits.Load())
	}
	if m.Title != "沙丘" || m.Year != 2021 || m.Poster == "" || m.Source != "nfo" {
		t.Fatalf("unexpected local_only meta: %+v", m)
	}
}

func TestPolicyOffSkipsScraping(t *testing.T) {
	mediaDir := t.TempDir()
	vidPath := filepath.Join(mediaDir, "VR-001.mp4")
	_ = os.WriteFile(vidPath, []byte("v"), 0o644)
	_ = os.WriteFile(filepath.Join(mediaDir, "VR-001.nfo"), []byte("<movie><title>Ignored</title></movie>"), 0o644)

	sc := New(NewStore(t.TempDir()), func() Config { return Config{} })
	sc.Locate = func(key string) (Folder, string, bool) { return policyTestFolder{mediaDir}, "VR-001.mp4", true }
	sc.PolicyFor = func(key string) Policy { return Policy{Mode: "off"} }

	if _, err := sc.Auto(context.Background(), "local|"+vidPath, "VR-001.mp4"); err != ErrNoMatch {
		t.Fatalf("expected ErrNoMatch under mode=off, got %v", err)
	}
	if _, ok := sc.ReadLocalSync(context.Background(), "local|"+vidPath, "VR-001.mp4", false); ok {
		t.Fatalf("ReadLocalSync should skip when mode=off")
	}
}

func TestMultiPartMovieSharesNFOAndPoster(t *testing.T) {
	root := t.TempDir()
	filmDir := filepath.Join(root, "SAMPLEFILM-900")
	if err := os.MkdirAll(filmDir, 0o755); err != nil {
		t.Fatal(err)
	}
	parts := []string{"SAMPLEFILM-900-CD1.strm", "SAMPLEFILM-900-CD2.strm", "SAMPLEFILM-900-CD3.strm"}
	for _, p := range parts {
		if err := os.WriteFile(filepath.Join(filmDir, p), []byte("https://example.com/"+p), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	nfo := `<movie><title>分集测试影片</title><premiered>2025-02-20</premiered><year>2025</year><genre>剧情</genre><tag>标签A</tag><tag>标签B</tag><studio>FALENO</studio></movie>`
	if err := os.WriteFile(filepath.Join(filmDir, "SAMPLEFILM-900-CD1.nfo"), []byte(nfo), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(filmDir, "poster.jpg"), []byte("jpeg-poster"), 0o644); err != nil {
		t.Fatal(err)
	}

	st := NewStore(t.TempDir())
	sc := New(st, func() Config { return Config{} })
	sc.Locate = func(key string) (Folder, string, bool) {
		p := key[len("local|"):]
		return policyTestFolder{filepath.Dir(p)}, filepath.Base(p), true
	}
	sc.PolicyFor = func(key string) Policy { return Policy{Mode: "local_only", ForceKind: "movie"} }

	for _, name := range parts {
		key := "local|" + filepath.Join(filmDir, name)
		m, ok := sc.ReadLocalBulk(context.Background(), key, name, false)
		if !ok {
			t.Fatalf("expected %s to match shared NFO and poster", name)
		}
		if m.Source != "nfo" || m.Title != "分集测试影片" || m.ReleaseDate != "2025-02-20" || m.Poster == "" {
			t.Fatalf("unexpected meta for %s: %+v", name, m)
		}
		if len(m.Tags) != 2 || m.Tags[0] != "标签A" || m.Tags[1] != "标签B" {
			t.Fatalf("unexpected tags for %s: %+v", name, m.Tags)
		}
	}
	if err := st.FlushIndex(); err != nil {
		t.Fatalf("FlushIndex failed: %v", err)
	}

	// Multi-version folder: DEMO-401.strm + DEMO-401 - Original-2.strm sharing poster.jpg.
	verDir := filepath.Join(root, "DEMO-401")
	if err := os.MkdirAll(verDir, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"DEMO-401.strm", "DEMO-401 - Original-2.strm"} {
		_ = os.WriteFile(filepath.Join(verDir, name), []byte("https://example.com/v"), 0o644)
	}
	_ = os.WriteFile(filepath.Join(verDir, "DEMO-401.nfo"), []byte(`<movie><title>多版本影片</title><releasedate>2024-11-05</releasedate></movie>`), 0o644)
	_ = os.WriteFile(filepath.Join(verDir, "poster.jpg"), []byte("jpeg-ver"), 0o644)

	key2 := "local|" + filepath.Join(verDir, "DEMO-401 - Original-2.strm")
	m2, ok := sc.ReadLocalBulk(context.Background(), key2, "DEMO-401 - Original-2.strm", false)
	if !ok || m2.Title != "多版本影片" || m2.ReleaseDate != "2024-11-05" || m2.Poster == "" {
		t.Fatalf("multi-version fallback failed: ok=%v meta=%+v", ok, m2)
	}
}
