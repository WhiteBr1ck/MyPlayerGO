package service

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestOpenedFileResumes(t *testing.T) {
	st := store.State{}
	st.Settings.RememberProgress = true
	st.History = []store.HistoryEntry{
		{Path: "/films/a.mkv", MediaID: "m1", ServerID: "local", PositionSec: 61.7, DurationSec: 600},
		{Path: "/films/a.mkv", MediaID: "older", PositionSec: 10, DurationSec: 600},
		{Path: "/films/end.mkv", MediaID: "m2", PositionSec: 590, DurationSec: 600},
		{Path: "/music/s.flac", MediaID: "m3", PositionSec: 60, DurationSec: 200},
	}
	for path, want := range map[string]struct {
		id  string
		sec float64
	}{
		"/films/a.mkv":   {"m1", 61},
		"/films/end.mkv": {"m2", 0},
		"/music/s.flac":  {"m3", 0},
		"/films/new.mkv": {"file:/films/new.mkv", 0},
	} {
		r := openedFile(st, path, true, false)
		if r.MediaID != want.id || r.StartSec != want.sec || r.ServerID != "local" || !r.Standalone || r.Path != path {
			t.Errorf("%s: %+v, want %+v", path, r, want)
		}
	}
	st.Settings.RememberProgress = false
	if r := openedFile(st, "/films/a.mkv", false, true); r.StartSec != 0 || !r.NewWindow {
		t.Errorf("not remembering: %+v", r)
	}
}
