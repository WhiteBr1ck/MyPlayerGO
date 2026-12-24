package mpv

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestLevelingFor(t *testing.T) {
	on := store.SoftwareSettings{AudioLeveling: "strong"}
	for _, c := range []struct {
		s    store.SoftwareSettings
		req  PlayRequest
		want string
	}{
		{on, PlayRequest{Path: `D:\films\a.mkv`}, "strong"},
		{on, PlayRequest{Path: "http://127.0.0.1/stream?x", DisplayPath: "smb://nas/a/b.mkv"}, "strong"},
		{on, PlayRequest{Path: `D:\music\a.flac`}, ""},
		{store.SoftwareSettings{}, PlayRequest{Path: "a.mkv"}, ""},
		{store.SoftwareSettings{AudioLeveling: "?"}, PlayRequest{Path: "a.mkv"}, ""},
	} {
		if got := levelingFor(c.s, c.req); got != c.want {
			t.Errorf("%+v: %q", c.req, got)
		}
	}
	for v, want := range map[int]int{0: 100, 35: 35, 150: 150, 151: 100, -3: 100} {
		if got := startVolume(store.SoftwareSettings{PlayerVolume: v}); got != want {
			t.Errorf("volume %d: %d", v, got)
		}
	}
}

// Every option has to be one libmpv takes: no "-append" but the shaders',
// which libmpv_darwin.go joins.
func TestAudioFilters(t *testing.T) {
	if got := audioFilters(""); got != "--af="+levelFilter {
		t.Errorf("off: %s", got)
	}
	want := "--af=" + levelFilter + ",@mpgleveling:lavfi=[" + levelings["strong"] + "]"
	if got := audioFilters("strong"); got != want {
		t.Errorf("strong: %s", got)
	}
}

func TestNextSub(t *testing.T) {
	langs := []string{"zh-Hans", "en"}
	ass := TrackInfo{ID: 1, Type: "sub", External: true, Title: "ass", Selected: true}
	for name, c := range map[string]struct {
		more []TrackInfo
		want int
	}{
		"none":             {nil, 0},
		"the file's":       {[]TrackInfo{{ID: 2, Type: "sub", Title: "srt", External: true}}, 2},
		"language first":   {[]TrackInfo{{ID: 2, Type: "sub", Lang: "en", External: true}, {ID: 3, Type: "sub", Lang: "chi"}}, 3},
		"file before film": {[]TrackInfo{{ID: 2, Type: "sub", Lang: "eng"}, {ID: 3, Type: "sub", Lang: "eng", External: true}}, 3},
		"forced last":      {[]TrackInfo{{ID: 2, Type: "sub", Lang: "eng", Forced: true}, {ID: 3, Type: "sub", Lang: "eng"}}, 3},
		"no audio":         {[]TrackInfo{{ID: 5, Type: "audio"}}, 0},
	} {
		if got := nextSub(append([]TrackInfo{ass}, c.more...), 1, langs); got != c.want {
			t.Errorf("%s: %d, want %d", name, got, c.want)
		}
	}
}
