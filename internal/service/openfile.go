package service

import (
	"log"
	"math"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// OpenFile plays a file the system handed over (a double click, 打开方式, a
// file dropped on the player), from where it was left the last time.
func OpenFile(a *AppAPI, path string, standalone, newWindow bool) {
	if _, err := a.PlayMedia(openedFile(a.store.Snapshot(), path, standalone, newWindow)); err != nil {
		log.Print("playing the file failed: ", err)
	}
}

// openedFile is the request for a file of this computer. One played before
// keeps its entry in the history: the item it was played as, and the place.
func openedFile(st store.State, path string, standalone, newWindow bool) mpv.PlayRequest {
	req := mpv.PlayRequest{Path: path, Title: filepath.Base(path), ServerID: "local", MediaID: "file:" + path, Standalone: standalone, NewWindow: newWindow}
	for _, h := range st.History {
		if !samePath(h.Path, path) {
			continue
		}
		if h.MediaID != "" {
			req.MediaID = h.MediaID
		}
		if h.ServerID != "" {
			req.ServerID = h.ServerID
		}
		if st.Settings.RememberProgress && !vfs.IsAudioFile(path) && !vfs.IsImageFile(path) && h.DurationSec > 0 && h.PositionSec < h.DurationSec-20 {
			req.StartSec = math.Floor(h.PositionSec)
		}
		break
	}
	return req
}

func samePath(a, b string) bool {
	a, b = filepath.Clean(a), filepath.Clean(b)
	if runtime.GOOS == "windows" {
		return strings.EqualFold(a, b)
	}
	return a == b
}

// PlayerImageView lays out the picture the player shows.
func (a *AppAPI) PlayerImageView(v mpv.ImageView) error { return a.mpv.SetImageView(v) }
