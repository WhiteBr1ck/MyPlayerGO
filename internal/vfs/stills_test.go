package vfs

import (
	"slices"
	"testing"
)

func TestFilmStills(t *testing.T) {
	for _, c := range []struct {
		film  string
		names []string
		want  []string
	}{
		{"Heat.mkv", []string{"Heat.mkv", "Heat-trailer.mp4", "Heat.jpg", "poster.jpg", "fanart.jpg", "fanart2.jpg", "logo.png", "IMG_01.png", "Heat-backdrop3.webp", "disc.png"},
			[]string{"fanart.jpg", "fanart2.jpg", "IMG_01.png", "Heat-backdrop3.webp"}},
		{"Heat.mkv", []string{"Heat.mkv", "Heat 2.mkv", "Heat-fanart.jpg", "Heat-poster.jpg", "Heat 剧照1.jpg", "Heat 2-fanart.jpg", "fanart.jpg", "holiday.jpg"},
			[]string{"Heat-fanart.jpg", "Heat 剧照1.jpg"}},
	} {
		if got := FilmStills(c.names, c.film); !slices.Equal(got, c.want) {
			t.Errorf("%v\n want %v", got, c.want)
		}
	}
	if !IsStillFolder("extrafanart") || !IsStillFolder("剧照") || IsStillFolder("Season 1") {
		t.Error("folders")
	}
}
