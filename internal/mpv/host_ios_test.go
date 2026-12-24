package mpv

import (
	"encoding/json"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/fonts"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// These run in a simulator: ios/scripts/test-go.sh.

// slowPlayer keeps subtitles as the Swift player does, a new id for each it
// adds, and reports its list after delay (never: < 0).
type slowPlayer struct {
	mu      sync.Mutex
	c       *Controller
	delay   time.Duration
	parse   time.Duration // listed at once, selected this much later
	next    int
	tracks  []hostTrack
	reloads int
}

func (p *slowPlayer) command(args []json.RawMessage) {
	var name, file string
	var id int
	_ = json.Unmarshal(args[0], &name)
	p.mu.Lock()
	defer p.mu.Unlock()
	drop := func() (string, bool) {
		_ = json.Unmarshal(args[1], &id)
		for i, t := range p.tracks {
			if t.ID == id {
				p.tracks = append(p.tracks[:i:i], p.tracks[i+1:]...)
				return t.ExternalFile, true
			}
		}
		return "", false
	}
	add := func(file string) {
		p.next++
		p.tracks = append(p.tracks[:len(p.tracks):len(p.tracks)], hostTrack{TrackInfo: TrackInfo{ID: p.next, Type: "sub", External: true, Selected: true}, ExternalFile: file})
	}
	switch name {
	case "sub-add":
		_ = json.Unmarshal(args[1], &file)
		add(file)
	case "sub-remove":
		drop()
	case "sub-reload":
		// One with an id that is gone is lost, as in the Swift player.
		if f, ok := drop(); ok {
			p.reloads++
			add(f)
		}
	default:
		return
	}
	if p.delay < 0 {
		return
	}
	report := func(after time.Duration) {
		b, _ := json.Marshal(map[string]any{"tracks": p.tracks})
		time.AfterFunc(after, func() { _ = p.c.HostUpdate(b, false) })
	}
	if n := len(p.tracks); p.parse > 0 && name == "sub-add" {
		p.tracks[n-1].Selected = false
		report(p.delay)
		p.tracks = append([]hostTrack(nil), p.tracks...)
		p.tracks[n-1].Selected = true
		report(p.delay + p.parse)
		return
	}
	report(p.delay)
}

func hosted(t *testing.T, delay time.Duration) (*Controller, *slowPlayer) {
	t.Helper()
	dir := t.TempDir()
	st := store.NewManagerAt(dir, dir)
	c := NewController(dir, st, fonts.NewIndexer(dir))
	p := &slowPlayer{c: c, delay: delay}
	c.HostReady()
	c.HostAttach(HostPlayer{Command: p.command})
	t.Cleanup(c.Stop)
	return c, p
}

func took(t *testing.T, what string, from, to time.Duration, f func()) {
	t.Helper()
	s := time.Now()
	f()
	if d := time.Since(s); d < from || d > to {
		t.Errorf("%s took %v, not %v to %v", what, d.Round(time.Millisecond), from, to)
	}
}

const ms = time.Millisecond

// As a translation does it: shown, then read again and again at once.
func TestHostSubtitlesReportedLate(t *testing.T) {
	c, p := hosted(t, 300*ms)
	for _, file := range []string{"/tmp/翻译/简体中文.srt", "http://127.0.0.1:5000/sub?path=%2FA%20b.srt"} {
		p.reloads = 0
		took(t, "sub-add", 280*ms, 700*ms, func() {
			if shown, err := c.ShowSubtitleFile(file, "t", false); err != nil || !shown {
				t.Fatal(shown, err)
			}
		})
		for i := range 4 {
			took(t, "sub-reload", 280*ms, 700*ms, func() {
				if shown, err := c.ShowSubtitleFile(file, "t", true); err != nil || !shown {
					t.Fatal(i, shown, err)
				}
			})
		}
		if p.reloads != 4 {
			t.Errorf("%d of 4 reloads arrived", p.reloads)
		}
		took(t, "sub-remove", 280*ms, 700*ms, func() { c.DropSubtitleFile(file) })
		if n := len(c.Snapshot().Tracks); n != 0 {
			t.Errorf("%d tracks left", n)
		}
		// One in the place of another, as with online subtitles.
		if _, err := c.ShowSubtitleFile(file, "t", false); err != nil {
			t.Fatal(err)
		}
		c.DropSubtitleFile(file)
		if _, err := c.ShowSubtitleFile(file+".2", "t", false); err != nil {
			t.Fatal(err)
		}
		if tr := c.Snapshot().Tracks; len(tr) != 1 || tr[0].ExternalFile != file+".2" {
			t.Errorf("tracks: %+v", tr)
		}
		c.DropSubtitleFile(file + ".2")
	}
}

// The engine lists a file at once and has it selected when it is parsed. A
// short translation is done by then: its last piece must not be lost.
func TestHostSubtitleSelectedLater(t *testing.T) {
	c, p := hosted(t, 20*ms)
	p.parse = 250 * ms
	if _, err := c.ShowSubtitleFile("/tmp/a.srt", "t", false); err != nil {
		t.Fatal(err)
	}
	if shown, err := c.ShowSubtitleFile("/tmp/a.srt", "t", true); err != nil || !shown || p.reloads != 1 {
		t.Errorf("the last piece was lost: shown %v, %d reloads, %v", shown, p.reloads, err)
	}
}

// A file that can't be read is listed and never selected: answered in time,
// and what comes after it isn't held up.
func TestHostSubtitleNeverSelected(t *testing.T) {
	c, p := hosted(t, 20*ms)
	p.parse = time.Hour
	took(t, "an unreadable file", 1100*ms, 1700*ms, func() { _ = c.AddSubtitle("/tmp/broken.srt") })
	if tr := c.Snapshot().Tracks; len(tr) != 1 || tr[0].Selected {
		t.Errorf("tracks: %+v", tr)
	}
	took(t, "removing it", 0, 400*ms, func() { c.RemoveSubtitlesIn("/tmp") })
	if n := len(c.Snapshot().Tracks); n != 0 {
		t.Errorf("%d tracks left", n)
	}
}

// The two calls of an online subtitle that is applied over another one:
// nothing of the earlier ones stays, one of the film's own does.
func TestHostOnlineSubtitleOverAnother(t *testing.T) {
	c, _ := hosted(t, 300*ms)
	if err := c.AddSubtitle("/films/own.srt"); err != nil {
		t.Fatal(err)
	}
	for i := range 3 {
		c.RemoveSubtitlesIn("/data/online")
		file := fmt.Sprintf("/data/online/film/%d.srt", i)
		if err := c.AddSubtitle(file); err != nil {
			t.Fatal(err)
		}
		if tr := c.Snapshot().Tracks; len(tr) != 2 || tr[0].ExternalFile != "/films/own.srt" || tr[1].ExternalFile != file {
			t.Fatalf("after %d: %+v", i, tr)
		}
	}
}

// Never reported: answered in time all the same.
func TestHostSubtitlesNeverReported(t *testing.T) {
	c, _ := hosted(t, -1)
	took(t, "sub-add", 1100*ms, 1700*ms, func() {
		if _, err := c.ShowSubtitleFile("/tmp/a.srt", "t", false); err != nil {
			t.Error(err)
		}
	})
	if _, err := c.ShowSubtitleFile("/tmp/a.srt", "t", true); err == nil {
		t.Error("a subtitle that isn't there was read again")
	}
}

// Closed, or something else chosen: no waiting.
func TestHostSubtitlesMoveOn(t *testing.T) {
	for what, end := range map[string]func(c *Controller){"closing": (*Controller).Stop, "another film": (*Controller).HostMoveOn} {
		c, _ := hosted(t, -1)
		time.AfterFunc(200*ms, func() { end(c) })
		took(t, what, 180*ms, 600*ms, func() { _, _ = c.ShowSubtitleFile("/tmp/a.srt", "t", false) })
	}
}

// Everything else is answered as before, also beside a waiting one.
func TestHostOtherCommandsDontWait(t *testing.T) {
	c, _ := hosted(t, -1)
	took(t, "seek", 0, 100*ms, func() {
		if err := c.send("seek", 5, "absolute"); err != nil {
			t.Error(err)
		}
	})
	done := make(chan error)
	go func() { _, err := c.ShowSubtitleFile("/tmp/a.srt", "t", false); done <- err }()
	time.Sleep(50 * ms)
	took(t, "a report beside a waiting command", 0, 50*ms, func() { _ = c.HostUpdate([]byte(`{"timePos":3}`), true) })
	if err := c.send("seek", 6, "absolute"); err != nil {
		t.Error(fmt.Errorf("the next command gave up: %w", err))
	}
	if err := <-done; err != nil {
		t.Error(err)
	}
}
