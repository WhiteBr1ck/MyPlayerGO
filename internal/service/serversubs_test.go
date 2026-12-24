package service

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func TestBestServerSub(t *testing.T) {
	langs := []string{"zh-Hans", "zh-Hant", "en"}
	list := []vfs.ServerSub{{Lang: "eng", Suffix: ".en.srt"}, {Lang: "chi", Suffix: ".tc.ass"}, {Lang: "chi", Suffix: ".sc.forced.ass", Forced: true}, {Lang: "chi", Suffix: ".sc.ass"}}
	snap := func(lang, title string) mpv.LiveSnapshot {
		if lang == "" {
			return mpv.LiveSnapshot{}
		}
		return mpv.LiveSnapshot{SubID: 1, Tracks: []mpv.TrackInfo{{ID: 1, Type: "sub", Lang: lang, Title: title}}}
	}
	for _, c := range []struct {
		name string
		list []vfs.ServerSub
		s    mpv.LiveSnapshot
		want int
	}{
		{"none of its own", list, snap("", ""), 3},
		{"its own is English", list, snap("eng", ""), 3},
		{"the same language: the file", list, snap("chi", "简体"), 3},
		{"its own is preferred", list[:2], snap("chi", "简体中文"), -1},
		{"only an unknown one", []vfs.ServerSub{{Suffix: ".ass"}}, snap("", ""), 0},
		{"unknown against Chinese", []vfs.ServerSub{{Suffix: ".ass"}}, snap("chi", ""), -1},
		{"nothing", nil, snap("eng", ""), -1},
	} {
		if got := bestServerSub(c.list, c.s, langs); got != c.want {
			t.Errorf("%s: %d, want %d", c.name, got, c.want)
		}
	}
	if f := serverSubFiles([]vfs.ServerSub{{Suffix: ".sc.ass"}, {Suffix: ".sc.ass"}, {Suffix: ".1.eng.srt"}}, "Film (2020).mkv"); len(f) != 2 || f[0].Rel != "Film (2020).sc.ass" || !f[1].Optional {
		t.Errorf("%+v", f)
	}
}
