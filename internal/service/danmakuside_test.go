package service

import (
	"slices"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func TestDanmakuSideFiles(t *testing.T) {
	got := dmSideFiles("Film.2024.mkv", []string{"Film.2024.ass", "film.2024.DANMU.ass", "Film.2024.xml", "Film.2024.弹幕.xml", "Film.2024.nfo.xml", "Film.2024.sc.ass", "Film.2024.mkv", "Other.xml", "Film.2024.danmaku.json"})
	if want := []string{"Film.2024.xml", "Film.2024.弹幕.xml", "film.2024.DANMU.ass"}; !slices.Equal(got, want) {
		t.Fatalf("got %v", got)
	}
	subs := pickSideSubs([]vfs.RemoteFile{{Rel: "Film.sc.ass"}, {Rel: "Film.danmu.ass"}}, "Film.mkv")
	if len(subs) != 1 || subs[0].Rel != "Film.sc.ass" {
		t.Fatalf("subtitles %v", subs)
	}
}
