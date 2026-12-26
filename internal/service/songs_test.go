package service

import (
	"runtime"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestSetSong(t *testing.T) {
	a := store.FavoriteSong{Path: `D:\Music\a.flac`, ServerID: "local", Title: "a"}
	b := store.FavoriteSong{Path: "smb://nas/m/b.flac", ServerID: "s", Title: "b"}
	r := store.FavoriteSong{Path: "http://x/Audio/7/stream", ServerID: "j", RemoteID: "7", Title: "r"}
	l := setSong(nil, songChange{a, true})
	l = setSong(l, songChange{b, true})
	l = setSong(l, songChange{r, true})
	l = setSong(l, songChange{store.FavoriteSong{Path: `d:\music\A.flac`, ServerID: "local", Title: "again"}, true})
	if len(l) != 3 || l[0].Title != "again" || l[2].Title != "b" {
		t.Fatalf("%+v", l)
	}
	l = setSong(l, songChange{store.FavoriteSong{Path: "http://y/Audio/7/stream", ServerID: "j", RemoteID: "7"}, false})
	l = setSong(l, songChange{store.FavoriteSong{Path: "smb://nas/m/B.flac", ServerID: "s"}, false}) // another file there
	if len(l) != 2 || l[1].Title != "b" {
		t.Fatalf("%+v", l)
	}
}

// Files that differ only in case are two on Linux and one on a Mac.
func TestSameSongCase(t *testing.T) {
	a, b := store.FavoriteSong{Path: "/m/a.flac", ServerID: "local"}, store.FavoriteSong{Path: "/m/A.flac", ServerID: "local"}
	if sameSong(a, b) != (runtime.GOOS == "darwin") {
		t.Error("wrong for", runtime.GOOS)
	}
	a.Path, b.Path = `\\nas\m\a.flac`, `\\NAS\m\a.flac`
	if !sameSong(a, b) {
		t.Error("a Windows share is one whatever its case")
	}
}

func TestSongsSync(t *testing.T) {
	c := &syncCtx{sidOf: map[string]string{"here": "smb://nas:445/m"}, idOf: map[string]string{"smb://nas:445/m": "here"}}
	c.st.Songs = []store.FavoriteSong{{Path: "smb://nas/m/b.flac", ServerID: "here", Title: "b", AddedAt: 5}, {Path: `D:\a.flac`, ServerID: "local", Title: "a", AddedAt: 4}}
	got, ok := collectSongs(c)
	if _, has := got["smb://nas:445/m|smb://nas/m/b.flac"]; !ok || !has || len(got) != 2 {
		t.Fatalf("%v %v", ok, got)
	}
}
