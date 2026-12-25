package vfs

import (
	"os"
	"path/filepath"
	"slices"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestImagesInListings(t *testing.T) {
	names := func(es []Entry) (out []string) {
		for _, e := range es {
			out = append(out, e.Name)
		}
		return out
	}
	make := func(files ...string) string {
		dir := t.TempDir()
		for _, f := range files {
			p := filepath.Join(dir, filepath.FromSlash(f))
			_ = os.MkdirAll(filepath.Dir(p), 0o755)
			if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		return dir
	}
	film := make("Film.mkv", "Film.jpg", "Film-poster.jpg", "poster.jpg", "fanart2.png", "season01-poster.jpg", "still 1.jpg", "still 10.jpg", "still 2.jpg", "notes.txt")
	l, err := ListLocalFolder("f", film, "/")
	if err != nil || !slices.Equal(names(l.Entries), []string{"Film.mkv"}) || !slices.Equal(names(l.Images), []string{"still 1.jpg", "still 2.jpg", "still 10.jpg"}) {
		t.Errorf("beside a film: %v, %v, %v", names(l.Entries), names(l.Images), err)
	}
	if m := l.Images[0].Media; m == nil || m.Kind != "image" || m.Container != "JPG" || m.Title != "still 1.jpg" {
		t.Errorf("%+v", l.Images[0].Media)
	}
	is := Artwork([]string{"Film.mkv", "Film.jpg", "poster.jpg", "still 1.jpg"})
	if !is("Film.jpg") || !is("poster.jpg") || is("still 1.jpg") || Artwork([]string{"poster.jpg", "a.jpg"})("poster.jpg") {
		t.Error("artwork by names")
	}
	photos := make("cover.jpg", "IMG_1.HEIC", "b.jxl")
	if l, _ := ListLocalFolder("p", photos, "/"); len(l.Entries) != 0 || len(l.Images) != 3 {
		t.Errorf("a folder of pictures keeps all: %v", names(l.Images))
	}
	// They are no part of a library.
	items, err := Scan(store.MountServer{ID: "x", Protocol: "本地", Path: film, LibraryPaths: []string{"/"}}, "", 100)
	if err != nil || len(items) != 1 {
		t.Errorf("scan: %d items, %v", len(items), err)
	}
}
