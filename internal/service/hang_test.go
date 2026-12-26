package service

import (
	"bytes"
	"testing"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
)

func TestHangWatch(t *testing.T) {
	ui := make(chan func())
	block, stop := make(chan struct{}), make(chan struct{})
	defer close(stop)
	go func() {
		for fn := range ui {
			fn()
		}
	}()
	wrote := make(chan []byte, 10)
	go hangWatch{
		every: 5 * time.Millisecond,
		limit: 200 * time.Millisecond,
		ask: func(fn func()) {
			done := make(chan struct{})
			ui <- func() { fn(); close(done) }
			<-done
		},
		write: func(b []byte) { wrote <- b },
	}.run(stop)

	select {
	case <-wrote:
		t.Fatal("written down while the UI thread answers")
	case <-time.After(500 * time.Millisecond):
	}
	ui <- func() { <-block }
	select {
	case b := <-wrote:
		if !bytes.Contains(b, []byte("TestHangWatch")) {
			t.Fatal("the stacks don't show who stands still")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("a UI thread that stands still isn't noticed")
	}
	select {
	case <-wrote:
		t.Fatal("written down twice")
	case <-time.After(500 * time.Millisecond):
	}
	close(block)
	select {
	case <-wrote:
		t.Fatal("written down after it moved again")
	case <-time.After(300 * time.Millisecond):
	}
}

// The system's media controls are set on the UI thread; that thread itself
// comes through mediaObserve when full screen comes or goes.
func TestMediaObserveDoesNotWait(t *testing.T) {
	set, clear, wire := mediaSet, mediaClear, mediaWire
	defer func() { mediaSet, mediaClear, mediaWire = set, clear, wire }()
	entered, free := make(chan string, 10), make(chan struct{})
	mediaWire = func(func(mygo.MediaCommand, time.Duration)) {}
	mediaSet = func(info mygo.NowPlayingInfo) { entered <- info.Title; <-free }
	mediaClear = func() { entered <- "cleared" }

	a := &AppAPI{}
	film := mpv.LiveSnapshot{Running: true, Playing: true, Path: `Z:\none\a.mkv`, Title: "a", Duration: 100, Speed: 1, Audio: true}
	a.mediaObserve(film)
	select {
	case <-entered:
	case <-time.After(5 * time.Second):
		t.Skip("no media controls on this system")
	}
	done := make(chan struct{})
	go func() {
		film.Title = "b"
		a.mediaObserve(film)
		film.Title = "c"
		a.mediaObserve(film)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		t.Fatal("mediaObserve waits for the UI thread")
	}
	close(free)
	if got := <-entered; got != "c" {
		t.Fatalf("told %q, want the latest", got)
	}
	a.mediaObserve(mpv.LiveSnapshot{})
	if got := <-entered; got != "cleared" {
		t.Fatalf("told %q at the end", got)
	}
}
