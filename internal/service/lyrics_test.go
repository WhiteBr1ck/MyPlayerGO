package service

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/lyrics"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestFindLyrics(t *testing.T) {
	calls, status := 0, 200
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		w.WriteHeader(status)
		_, _ = w.Write([]byte(`[{"trackName":"Song","artistName":"Band","duration":100,"syncedLyrics":"[00:01.00]online"}]`))
	}))
	defer ts.Close()
	old := lyrics.Base
	lyrics.Base = ts.URL
	defer func() { lyrics.Base = old }()

	a := &AppAPI{store: store.NewManagerAt(t.TempDir(), t.TempDir())}
	dir := t.TempDir()
	song := filepath.Join(dir, "Song.flac")
	if err := os.WriteFile(song, []byte("no real sound"), 0o644); err != nil {
		t.Fatal(err)
	}
	info := MusicInfo{Title: "Song", Artist: "Band"}
	find := func(meta map[string]string) (SongLyrics, bool) {
		return a.findLyrics(song, "local", song, meta, info, 100)
	}

	if l, _ := find(nil); l.Source != "online" || !l.Synced || l.Lines[0].Text != "online" {
		t.Errorf("online: %+v", l)
	}
	if l, _ := find(map[string]string{"lyrics": "just words"}); l.Source != "online" {
		t.Errorf("times come before words without: %+v", l)
	}
	if l, _ := find(map[string]string{"lyrics-eng": "[00:02.00]tagged"}); l.Source != "tag" || l.Lines[0].Text != "tagged" {
		t.Errorf("tags: %+v", l)
	}
	if err := os.WriteFile(filepath.Join(dir, "song.LRC"), []byte("[00:03.00]beside"), 0o644); err != nil {
		t.Fatal(err)
	}
	before := calls
	if l, _ := find(map[string]string{"lyrics": "[00:02.00]tagged"}); l.Source != "file" || l.Lines[0].Text != "beside" || calls != before {
		t.Errorf("the file next to it: %+v, asked online: %v", l, calls != before)
	}
	if err := os.Remove(filepath.Join(dir, "song.LRC")); err != nil {
		t.Fatal(err)
	}
	status = 500
	if l, again := find(nil); l.Source != "" || !again || l.Lines == nil {
		t.Errorf("offline: %+v, ask again %v", l, again)
	}
	_ = a.store.Update(func(st *store.State) { st.Settings.LyricsOnlineOff = true })
	before = calls
	if l, again := find(map[string]string{"lyrics": "just words"}); l.Source != "tag" || l.Synced || again || calls != before {
		t.Errorf("online switched off: %+v", l)
	}
	for _, c := range []struct{ title, file string }{{"Band - Song", "x"}, {"Track 1", "Band - Song"}, {"", "Band - Song"}} {
		if s := songOf(MusicInfo{Title: c.title}, c.file, 0); s.Artist != "Band" || s.Title != "Song" {
			t.Errorf("%+v: %+v", c, s)
		}
	}
	if s := songOf(MusicInfo{Title: "Song", Artist: "Band"}, "Other - Name", 0); s.Artist != "Band" || s.Title != "Song" {
		t.Errorf("tags come first: %+v", s)
	}
}
