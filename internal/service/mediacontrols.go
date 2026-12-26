package service

import (
	"bytes"
	"context"
	"io"
	"log"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// The system's media controls (Windows: the flyout of the taskbar, the lock
// screen, the media keys). mpv's own knew one file only and no app.

var media struct {
	mu      sync.Mutex
	showing bool
	key     string // what is shown
	playing bool
	speed   float64
	pos     float64
	at      time.Time
	art     string // whose picture is wanted, or there
	image   []byte
	// next is what the system is to be told, by one goroutine at a time
	// (busy): mygo waits for the UI thread, which may itself be in
	// mediaObserve (full screen coming or going). Waited for with mu held,
	// both stood still for good.
	next func()
	busy bool
}

// mediaTell has the system told by fn, or by what comes after it if that is
// sooner. media.mu is held.
func mediaTell(fn func()) {
	m := &media
	m.next = fn
	if m.busy {
		return
	}
	m.busy = true
	go func() {
		for {
			m.mu.Lock()
			fn := m.next
			m.next = nil
			if fn == nil {
				m.busy = false
				m.mu.Unlock()
				return
			}
			m.mu.Unlock()
			fn()
		}
	}()
}

var mediaWired sync.Once

// What the system is told with (tests replace them).
var (
	mediaSet   = func(info mygo.NowPlayingInfo) { mygo.NowPlaying.Set(info) }
	mediaClear = func() { mygo.NowPlaying.Clear() }
	mediaWire  = func(command func(mygo.MediaCommand, time.Duration)) {
		mygo.RunOnMain(winx.NameMediaControls)
		mygo.NowPlaying.OnCommand(command)
	}
)

// mediaObserve keeps the controls with the player.
func (a *AppAPI) mediaObserve(s mpv.LiveSnapshot) {
	// On macOS mygo keeps the media keys after Clear: other apps would miss
	// them until this one quits.
	if runtime.GOOS != "windows" {
		return
	}
	m := &media
	m.mu.Lock()
	defer m.mu.Unlock()
	if !s.Running || s.Path == "" || s.Error != "" || s.Image {
		if m.showing {
			m.showing, m.key, m.art, m.image = false, "", "", nil
			mediaTell(mediaClear)
		}
		return
	}
	if s.Loading && !m.showing {
		return
	}
	thumbs.mu.Lock()
	prev, next := thumbs.hasPrev || len(s.Chapters) > 1, thumbs.hasNext || len(s.Chapters) > 1
	thumbs.mu.Unlock()

	info := mygo.NowPlayingInfo{Title: s.Title}
	cover := ""
	if s.Audio {
		info.Title, info.Artist, info.Album, cover = tagsOf(s.Path, s.Title)
	}
	if m.art != s.Path {
		m.art, m.image = s.Path, nil
		if !s.Audio {
			go a.mediaArt(s.Path)
		}
	}
	if s.Audio && cover != "" && m.image == nil {
		m.image = usableArt(coverOf(s.Path))
	}
	if s.Loading {
		return // the old one's time under the new one's name
	}
	key := strings.Join([]string{s.Path, info.Title, info.Artist, info.Album, boolKey(prev), boolKey(next), boolKey(m.image != nil), boolKey(s.Duration > 0)}, "\x00")
	now := time.Now()
	due := m.pos
	if m.playing {
		due += now.Sub(m.at).Seconds() * m.speed
	}
	if m.showing && key == m.key && s.Playing == m.playing && s.Speed == m.speed && math.Abs(s.TimePos-due) < 1.5 {
		return
	}
	m.showing, m.key, m.playing, m.speed, m.pos, m.at = true, key, s.Playing, max(s.Speed, 0.01), s.TimePos, now
	info.Artwork = m.image
	info.Rate, info.Position = m.speed, seconds(s.TimePos)
	info.Commands = mygo.MediaPlay | mygo.MediaPause
	if !s.Playing {
		info.State = mygo.PlaybackPaused
	}
	if s.Duration > 0 && !s.Live {
		info.Duration = seconds(s.Duration)
		info.Commands |= mygo.MediaSeek
	}
	if prev {
		info.Commands |= mygo.MediaPrevious
	}
	if next {
		info.Commands |= mygo.MediaNext
	}
	mediaTell(func() {
		mediaWired.Do(func() { mediaWire(a.mediaCommand) })
		mediaSet(info)
	})
}

func boolKey(b bool) string {
	if b {
		return "1"
	}
	return "0"
}

func seconds(v float64) time.Duration { return time.Duration(max(0, v) * float64(time.Second)) }

func (a *AppAPI) mediaCommand(cmd mygo.MediaCommand, at time.Duration) {
	go func() {
		s := a.mpv.Snapshot()
		switch cmd {
		case mygo.MediaPlay, mygo.MediaPause:
			if s.Playing != (cmd == mygo.MediaPlay) {
				_ = a.mpv.TogglePause()
			}
		case mygo.MediaStop:
			_ = a.mpv.SetPause(true)
		case mygo.MediaNext:
			a.skipFile(1)
		case mygo.MediaPrevious:
			a.skipFile(-1)
		case mygo.MediaSeek:
			_ = a.mpv.Seek(at.Seconds(), false)
		}
	}()
}

// tagsOf are a song's title, artist, album and cover address as far as they
// are read; its name until then.
func tagsOf(key, title string) (string, string, string, string) {
	music.mu.Lock()
	e := music.entries[key]
	music.mu.Unlock()
	if e == nil {
		return title, "", "", ""
	}
	select {
	case <-e.done:
	default:
		return title, "", "", ""
	}
	if e.info.Title != "" {
		title = e.info.Title
	}
	artist := e.info.Artist
	if artist == "" {
		artist = e.info.AlbumArtist
	}
	return title, artist, e.info.Album, e.info.CoverURL
}

func coverOf(key string) []byte {
	music.mu.Lock()
	defer music.mu.Unlock()
	if e := music.entries[key]; e != nil {
		return e.cover
	}
	return nil
}

// usableArt: the system takes JPEG and PNG.
func usableArt(b []byte) []byte {
	if len(b) > 12<<20 || !bytes.HasPrefix(b, []byte("\xff\xd8\xff")) && !bytes.HasPrefix(b, []byte("\x89PNG")) {
		return nil
	}
	return b
}

// mediaArt gets the picture the playlist shows for the film.
func (a *AppAPI) mediaArt(path string) {
	time.Sleep(1500 * time.Millisecond) // the list is made meanwhile, and the film comes first
	st := a.playlistState()
	u := ""
	if st.Playing != nil {
		u = st.Playing.ThumbURL
	} else if st.Current >= 0 && st.Current < len(st.Items) {
		u = st.Items[st.Current].ThumbURL
	}
	if !strings.HasPrefix(u, "http") {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return
	}
	resp, err := pictureHTTP.Do(req)
	if err != nil {
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return
	}
	b, _ := io.ReadAll(io.LimitReader(resp.Body, 12<<20))
	media.mu.Lock()
	if media.art == path {
		media.image = usableArt(b)
	}
	media.mu.Unlock()
}

// PlayerDisplay is the screen the player is on, for the pictures' readout.
func (a *AppAPI) PlayerDisplay() *winx.Display {
	for _, w := range a.playerWindows() {
		if d := winx.WindowDisplay(w.NativeHandle()); d != nil {
			return d
		}
	}
	return nil
}

// AddToStartMenu gives a portable copy its entry in the Start menu, once
// (an installed one has the installer's): the system's media controls take
// the app's name and icon from there. start-entry in the data folder says
// it was done, so that an entry the user deletes stays deleted.
func (a *AppAPI) AddToStartMenu() {
	exe, err := os.Executable()
	if runtime.GOOS != "windows" || err != nil || appLayout.Installed || a.isInstance() || os.Getenv("MPG_DEBUG_DIR") != "" || !winx.OnFixedDrive(exe) {
		return
	}
	mark := filepath.Join(a.store.DataDir, "start-entry")
	_, err = os.Stat(mark)
	added := err == nil
	made, err := winx.EnsureStartEntry(exe, added)
	if err != nil {
		log.Printf("start menu: %v", err)
	} else if made && !added {
		_ = os.WriteFile(mark, nil, 0o644)
	}
}
