package mpv

import (
	"bufio"
	"encoding/json"
	"net"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// The iOS app has no mpv: its player is the Swift side's. The controller is
// kept as what the services talk to (progress, skipping intros, subtitle
// translation, live comments, live reconnects …): instead of an mpv process
// it is connected to an in-process pipe, whose far end turns mpv's commands
// into calls of HostPlayer.Command, and the player's state comes in through
// HostUpdate as if mpv had reported it.

// HostPlayer is the player on the far end.
type HostPlayer struct {
	// Command is one mpv command ("loadfile", "set_property", "sub-add" …).
	Command func(args []json.RawMessage)
	// Stopped says the services are done with the player.
	Stopped func()
}

// HostWindow is the window id the host's picture has.
const HostWindow uintptr = 1

type hostProc struct {
	once sync.Once
	done chan struct{}
	h    HostPlayer
}

func (p *hostProc) pid() uint32 { return 0 }
func (p *hostProc) wait()       { <-p.done }
func (p *hostProc) stop() {
	p.once.Do(func() {
		close(p.done)
		if p.h.Stopped != nil {
			p.h.Stopped()
		}
	})
}

// HostReady: there is a player, though nothing plays yet.
func (c *Controller) HostReady() {
	c.mu.Lock()
	c.libmpvPath = "host" // Available
	c.mu.Unlock()
}

// HostAttach connects the controller to h (nothing when it is connected).
func (c *Controller) HostAttach(h HostPlayer) {
	c.mu.Lock()
	c.libmpvPath = "host" // Available
	on := c.proc != nil && c.cmdc != nil
	c.mu.Unlock()
	if on {
		return
	}
	near, far := net.Pipe()
	go hostPeer(far, h, c.hostSubtitles)
	cc := newCmdConn(near)
	c.mu.Lock()
	c.cmdc = cc
	c.proc = &hostProc{done: make(chan struct{}), h: h}
	c.wid = HostWindow
	c.currentReq = PlayRequest{}
	c.snap = LiveSnapshot{Running: true, Speed: 1, Volume: 100}
	c.mu.Unlock()
}

// hostPeer answers mpv's JSON IPC for h. before is called with a command
// before h gets it; what it returns runs before the command is answered.
func hostPeer(f net.Conn, h HostPlayer, before func(args []json.RawMessage) func()) {
	defer f.Close()
	r := bufio.NewReaderSize(f, 64*1024)
	for {
		line, err := r.ReadBytes('\n')
		if err != nil {
			return
		}
		var m struct {
			Command []json.RawMessage `json:"command"`
			ID      int64             `json:"request_id"`
		}
		if json.Unmarshal(line, &m) != nil {
			continue
		}
		answer := "success"
		if len(m.Command) > 0 {
			var name string
			_ = json.Unmarshal(m.Command[0], &name)
			switch {
			case strings.HasPrefix(name, "get_property"):
				answer = "property unavailable"
			case name == "disable_event", name == "vf", name == "quit":
			default:
				settle := before(m.Command)
				h.Command(m.Command)
				settle()
			}
		}
		b, _ := json.Marshal(map[string]any{"request_id": m.ID, "error": answer})
		if _, err := f.Write(append(b, '\n')); err != nil {
			return
		}
	}
}

// hostSettle is how long a command that changes the subtitles may wait for
// the list of tracks. Who sent it gives up after 2 s, its turn included.
const hostSettle = 1200 * time.Millisecond

// hostMoves counts what makes waiting pointless: something else is to play.
var hostMoves atomic.Int64

// HostMoveOn ends such a wait at once: another film or channel was chosen,
// or the player is closed.
func (c *Controller) HostMoveOn() { hostMoves.Add(1) }

// hostSubtitles: mpv answers sub-add, sub-reload and sub-remove when they
// are done, and the services go on with the list of tracks right after. The
// Swift player reports its list a moment later: this waits for it. Out of
// time the command is answered all the same.
func (c *Controller) hostSubtitles(args []json.RawMessage) func() {
	nothing := func() {}
	if len(args) < 2 {
		return nothing
	}
	var name, file, flags string
	var id int
	_ = json.Unmarshal(args[0], &name)
	switch name {
	case "sub-add":
		_ = json.Unmarshal(args[1], &file)
		if len(args) > 2 {
			_ = json.Unmarshal(args[2], &flags)
		}
	case "sub-reload", "sub-remove":
		_ = json.Unmarshal(args[1], &id)
	default:
		return nothing
	}
	c.mu.Lock()
	proc := c.proc
	// One that is to show counts once it does: the player has it selected
	// when the file is read, and the services pass over one that isn't.
	shows := flags == "select"
	for _, t := range c.snap.Tracks {
		if name == "sub-reload" && t.Type == "sub" && t.ID == id {
			file, shows = t.ExternalFile, t.Selected
		}
	}
	c.mu.Unlock()
	file = c.originalSub(file)
	moves := hostMoves.Load()

	// there: the file is in the list, under another id than the old one.
	settled := func(tracks []TrackInfo) bool {
		there, old := false, false
		for _, t := range tracks {
			if t.Type != "sub" {
				continue
			}
			if id != 0 && t.ID == id {
				old = true
			} else if t.External && strings.EqualFold(c.originalSub(t.ExternalFile), file) && (t.Selected || !shows) {
				there = true
			}
		}
		return !old && (there || name == "sub-remove" || file == "")
	}
	return func() {
		for end := time.Now().Add(hostSettle); time.Now().Before(end); time.Sleep(10 * time.Millisecond) {
			// Only looked at under the lock: HostUpdate brings the list in.
			c.mu.Lock()
			tracks, gone := c.snap.Tracks, c.proc != proc
			c.mu.Unlock()
			if gone || hostMoves.Load() != moves || settled(tracks) {
				return
			}
		}
	}
}

// hostTrack is a track with what the pages aren't told.
type hostTrack struct {
	TrackInfo
	ExternalFile string `json:"externalFile"`
	SrcID        int    `json:"srcId"`
}

// HostUpdate merges patch (a JSON object with LiveSnapshot's names; what it
// leaves out stays) into the state, and reports it like mpv's own.
func (c *Controller) HostUpdate(patch []byte, fast bool) error {
	var tracks struct {
		Tracks []hostTrack `json:"tracks"`
	}
	if err := json.Unmarshal(patch, &tracks); err != nil {
		return err
	}
	c.mu.Lock()
	if c.proc == nil {
		c.mu.Unlock()
		return nil
	}
	s := c.snap
	if err := json.Unmarshal(patch, &s); err != nil {
		c.mu.Unlock()
		return err
	}
	if tracks.Tracks != nil {
		s.Tracks = make([]TrackInfo, 0, len(tracks.Tracks))
		for _, t := range tracks.Tracks {
			t.TrackInfo.ExternalFile, t.TrackInfo.SrcID = t.ExternalFile, t.SrcID
			s.Tracks = append(s.Tracks, t.TrackInfo)
		}
	}
	// What plays is the request's, whatever the patch says.
	s.Running, s.Title, s.Path = true, c.snap.Title, c.snap.Path
	s.MediaID, s.ServerID, s.Live, s.ChannelID = c.snap.MediaID, c.snap.ServerID, c.snap.Live, c.snap.ChannelID
	s.LogoURL, s.StartSec = c.snap.LogoURL, c.snap.StartSec
	ended := s.EOF && !c.snap.EOF
	c.snap = s
	c.lastFlush = time.Now()
	out := c.snapshotLocked()
	onState, onEOF := c.OnState, c.OnEOF
	c.mu.Unlock()
	if onState != nil {
		onState(out, fast)
	}
	if ended && onEOF != nil {
		onEOF()
	}
	return nil
}
