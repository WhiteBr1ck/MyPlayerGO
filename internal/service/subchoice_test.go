package service

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
)

func TestFileSubKey(t *testing.T) {
	same := func(a, b string, want bool) {
		t.Helper()
		if (fileSubKey(a) == fileSubKey(b)) != want {
			t.Errorf("%s / %s: %q %q", a, b, fileSubKey(a), fileSubKey(b))
		}
	}
	same(`Z:\剧集\Show\Season 1\Show.S01E01.mkv`, `Z:\剧集\Show\Season 2\Show.S02E05.mkv`, true)
	same("smb://nas/tv/Show/Show.S01E01.mkv", "smb://nas/tv/Show/Show.S01E02.mkv", true)
	same("http://nas/dav/%E5%89%A7/Show.S01E01.mkv", "http://nas/dav/剧/Show.S01E02.mkv", true)
	same("smb://nas/tv/One.S01E01.mkv", "smb://nas/tv/Two.S01E01.mkv", false)
	same("smb://nas/film/Heat.1995.mkv", "smb://nas/film/Ran.1985.mkv", false)
}

func TestSubPick(t *testing.T) {
	sub := func(id int, title, lang string, ext bool) mpv.TrackInfo {
		return mpv.TrackInfo{ID: id, Type: "sub", Title: title, Lang: lang, External: ext, Codec: "subrip"}
	}
	keep := func(tr mpv.TrackInfo, film string) subChoice {
		return subChoice{External: tr.External, Lang: tr.Lang, Title: subTitleOf(tr, film), Codec: tr.Codec, Forced: tr.Forced}
	}
	ep1 := []mpv.TrackInfo{sub(1, "English", "eng", false), sub(2, "简体", "chi", false), sub(3, "繁體", "chi", false), sub(4, "Show.S01E01.chs.ass", "", true), sub(5, "Show.S01E01.eng.ass", "", true)}
	// Another order, another episode, one of ours in front.
	made := sub(1, "简体", "chi", true)
	made.Made = "translate"
	ep2 := []mpv.TrackInfo{made, sub(2, "Show.S01E02.eng.ass", "", true), sub(3, "Show.S01E02.chs.ass", "", true), sub(4, "繁體", "chi", false), sub(5, "简体", "chi", false), sub(6, "English", "eng", false)}
	for from, to := range map[int]int{0: 6, 1: 5, 2: 4, 3: 3, 4: 2} {
		if got := subPick(keep(ep1[from], "Show.S01E01"), ep2, "Show.S01E02"); got != to {
			t.Errorf("%s: track %d, want %d", ep1[from].Title, got, to)
		}
	}
	// 繁體 was picked and there is only 简体: left alone.
	if got := subPick(keep(ep1[2], ""), []mpv.TrackInfo{sub(1, "简体", "chi", false)}, ""); got != -1 {
		t.Error("another script:", got)
	}
	if got := subPick(subChoice{Off: true}, ep2, ""); got != 0 {
		t.Error("off:", got)
	}
	// Nameless tracks without a language can't be told apart by words.
	if got := subPick(subChoice{Lang: "jpn"}, ep2, ""); got != -1 {
		t.Error("no such language:", got)
	}
}
