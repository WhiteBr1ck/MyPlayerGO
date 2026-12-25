package service

import (
	"os"
	"path/filepath"
	"testing"
)

func TestTrailerBeside(t *testing.T) {
	dir := t.TempDir()
	put := func(p string) string {
		p = filepath.Join(dir, filepath.FromSlash(p))
		_ = os.MkdirAll(filepath.Dir(p), 0o755)
		if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}
	for _, c := range []struct{ film, trailer string }{
		{"a/Film.mkv", "a/Film-trailer.mp4"},
		{"b/Film.mkv", "b/trailer.mp4"},
		{"c/Film.mkv", "c/Trailers/one.mkv"},
	} {
		film, want := put(c.film), put(c.trailer)
		if got := trailerBeside(film); got != want {
			t.Errorf("%s: %q, want %q", c.film, got, want)
		}
	}
	// A folder of many films: "trailer.mp4" is nobody's.
	put("d/Other.mkv")
	put("d/trailer.mp4")
	if got := trailerBeside(put("d/Film.mkv")); got != "" {
		t.Errorf("took %q", got)
	}
}

func TestClipLook(t *testing.T) {
	for line, want := range map[string]string{
		"[vd] Decoder format: 2048x858 yuv420p auto/auto/auto/auto/auto":                               clipSDR,
		"[vd] Decoder format: 1920x804 [0:1] yuv420p10 bt.2020-ncl/bt.2020/pq/limited/auto":            clipHDR,
		"[vd] Decoder format: 3840x2160 [0:1] yuv420p10 dolbyvision/bt.2020/pq/full/auto CL=mpeg2":     clipDolby,
		"[vd] Decoder format: 1920x1080 [0:1] yuv420p10 bt.2020-ncl/bt.2020/hlg/limited/display CL=mp": clipHDR,
	} {
		if clipLook(line) != want {
			t.Errorf("%s", line)
		}
	}
}
