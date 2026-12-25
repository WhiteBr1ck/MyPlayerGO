package service

import (
	"log"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// pausedAgain is how often a paused film is reported: a server takes one it
// hears nothing of for some minutes as closed.
var pausedAgain = time.Minute

// playTold is what a media server was told of the file playing. Reports go
// out one at a time (sending), so none overtakes a later one: a "paused"
// arriving after "stopped" would leave the film playing on the server for good.
type playTold struct {
	sending sync.Mutex

	// Under playerShell.mu:
	path   string
	begun  bool // told that it plays
	paused bool
	over   bool // told that playback ended, until it goes on
	again  *time.Timer
}

// reportPosition tells the server where item is, or (stopped) where it ended.
func (a *AppAPI) reportPosition(srv store.MountServer, item string, pos float64, stopped bool) {
	ps := a.playerShell()
	ps.mu.Lock()
	ps.told.over = stopped
	if stopped {
		ps.told.stopAgain()
	}
	state := vfs.PlayProgress
	if ps.told.paused {
		state = vfs.PlayPaused
	}
	ps.mu.Unlock()
	if stopped {
		state = vfs.PlayStopped
	}
	go func() {
		ps.told.sending.Lock()
		defer ps.told.sending.Unlock()
		logReport(vfs.ReportPlayback(srv, item, pos, state))
	}()
}

// logReport notes a report the server didn't take.
func logReport(err error) {
	if err != nil {
		log.Printf("report to the media server: %v", err)
	}
}

// sendStart tells the server that path plays from now on.
func (a *AppAPI) sendStart(path string) {
	ps := a.playerShell()
	ps.told.sending.Lock()
	defer ps.told.sending.Unlock()
	req := a.mpv.CurrentRequest()
	pos := a.mpv.Snapshot().TimePos
	ps.mu.Lock()
	stale := ps.win == nil || ps.told.path != path || ps.told.over
	ps.mu.Unlock()
	if stale || req.ReportItemID == "" {
		return
	}
	if srv, ok := a.serverByID(req.ServerID); ok {
		vfs.NotePlaying(srv, req.ReportItemID, req.Path)
		logReport(vfs.ReportPlayback(srv, req.ReportItemID, pos, vfs.PlayStarted))
	}
}

// reportPauseChange tells the server at once when playback begins, pauses or
// goes on.
func (a *AppAPI) reportPauseChange(s mpv.LiveSnapshot) {
	ps := a.playerShell()
	ps.mu.Lock()
	defer ps.mu.Unlock()
	t := &ps.told
	if s.Loading || s.Path != t.path {
		t.stopAgain()
		t.path, t.begun, t.paused, t.over = s.Path, false, false, false
	}
	if ps.win == nil || !s.Running || s.Loading || s.Live || s.Path == "" || s.DiscMenuActive || t.over || s.Error != "" {
		return
	}
	if !t.begun && s.Duration > 0 {
		t.begun = true
		go a.sendStart(s.Path)
	}
	if s.TimePos < 2 || t.paused == !s.Playing {
		return
	}
	t.paused = !s.Playing
	t.stopAgain()
	go a.sendPause(s.Path)
}

// sendPause reports the state path is in by now, and again while it is paused.
func (a *AppAPI) sendPause(path string) {
	ps := a.playerShell()
	ps.told.sending.Lock()
	defer ps.told.sending.Unlock()
	req := a.mpv.CurrentRequest()
	pos := a.mpv.Snapshot().TimePos
	ps.mu.Lock()
	stale := ps.win == nil || ps.told.path != path || ps.told.over
	paused := ps.told.paused
	ps.mu.Unlock()
	if stale || req.ReportItemID == "" {
		return
	}
	srv, ok := a.serverByID(req.ServerID)
	if !ok {
		return
	}
	state := vfs.PlayResumed
	if paused {
		state = vfs.PlayPaused
	}
	logReport(vfs.ReportPlayback(srv, req.ReportItemID, pos, state))
	if !paused {
		return
	}
	ps.mu.Lock()
	defer ps.mu.Unlock()
	if ps.told.path == path && ps.told.paused && !ps.told.over {
		ps.told.stopAgain()
		ps.told.again = time.AfterFunc(pausedAgain, func() { a.sendPause(path) })
	}
}

func (t *playTold) stopAgain() {
	if t.again != nil {
		t.again.Stop()
		t.again = nil
	}
}
