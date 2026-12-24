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
