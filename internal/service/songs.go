package service

import (
	"encoding/json"
	"runtime"
	"slices"
	"strings"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// 收藏的音乐: songs the user gave a heart, in the player or in a folder. A
// song isn't in the library, so the list keeps what it takes to show and
// play it.

// SongsEvent: the favourite songs changed.
var SongsEvent = mygo.NewEvent[[]store.FavoriteSong]("myplayergo:songs")

const maxSongs = 5000

// songChange is one heart given or taken back.
type songChange struct {
	Song store.FavoriteSong `json:"song"`
	On   bool               `json:"on"`
}

func sameSong(a, b store.FavoriteSong) bool {
	if a.RemoteID != "" || b.RemoteID != "" {
		return a.ServerID == b.ServerID && a.RemoteID == b.RemoteID
	}
	if a.ServerID != b.ServerID {
		return false
	}
	return a.Path == b.Path || anyCase(a.Path) && anyCase(b.Path) && strings.EqualFold(a.Path, b.Path)
}

// anyCase says upper and lower case are the same in p: on Windows, whose
// paths may come from another PC, and on this Mac. Not on Linux or servers.
func anyCase(p string) bool {
	if strings.Contains(p, "://") {
		return false
	}
	return strings.HasPrefix(p, `\\`) || len(p) > 2 && p[1] == ':' || runtime.GOOS == "darwin" && strings.HasPrefix(p, "/")
}

// setSong gives or takes a heart; the newest comes first.
func setSong(list []store.FavoriteSong, c songChange) []store.FavoriteSong {
	out := make([]store.FavoriteSong, 0, len(list)+1)
	if c.On {
		out = append(out, c.Song)
	}
	for _, s := range list {
		if !sameSong(s, c.Song) {
			out = append(out, s)
		}
	}
	return out[:min(len(out), maxSongs)]
}

func (a *AppAPI) changeSong(c songChange) error {
	c.Song.Path = a.onFirstLine(c.Song.ServerID, store.StripMediaToken(c.Song.Path))
	if c.Song.Path == "" {
		return nil
	}
	if c.On && c.Song.AddedAt == 0 {
		c.Song.AddedAt = time.Now().UnixMilli()
	}
	err := a.store.Update(func(st *store.State) { st.Songs = setSong(st.Songs, c) })
	// An extra player's own list lasts as long as it does: the main process
	// keeps the account's.
	if l := childLink.Load(); l != nil {
		l.setMu.Lock()
		err = l.post("/instance/song", map[string]any{"id": l.info.ID, "change": c})
		l.setMu.Unlock()
	}
	SongsEvent.Broadcast(a.Songs())
	return err
}

// Songs are the favourite songs, the newest first.
func (a *AppAPI) Songs() []store.FavoriteSong {
	return append([]store.FavoriteSong{}, a.store.Snapshot().Songs...)
}

// SongSet gives a song of a folder or of the list a heart, or takes it back.
func (a *AppAPI) SongSet(s store.FavoriteSong, on bool) error {
	return a.changeSong(songChange{Song: s, On: on})
}

// playingSong is the song playing, as the list has it.
func (a *AppAPI) playingSong() (store.FavoriteSong, bool) {
	s := withAudio(a.mpv.Snapshot())
	req := a.mpv.CurrentRequest()
	p := req.DisplayPath
	if p == "" {
		p = req.Path
	}
	if !s.Running || !s.Audio || p == "" {
		return store.FavoriteSong{}, false
	}
	return store.FavoriteSong{Path: a.onFirstLine(req.ServerID, store.StripMediaToken(p)), ServerID: req.ServerID, MediaID: req.MediaID, RemoteID: req.ReportItemID, Title: req.Title, DurationSec: s.Duration}, true
}

// PlayerSong says whether the song playing has a heart.
func (a *AppAPI) PlayerSong() bool {
	song, ok := a.playingSong()
	return ok && slices.ContainsFunc(a.store.Snapshot().Songs, func(s store.FavoriteSong) bool { return sameSong(s, song) })
}

// PlayerSongSet gives the song playing a heart, or takes it back.
func (a *AppAPI) PlayerSongSet(on bool) error {
	song, ok := a.playingSong()
	if !ok {
		return nil
	}
	if on {
		if i := a.PlayerMusicInfo(); i.Title != "" {
			song.Title, song.Artist, song.Album = i.Title, i.Artist, i.Album
			if song.Artist == "" {
				song.Artist = i.AlbumArtist
			}
		}
	}
	return a.changeSong(songChange{Song: song, On: on})
}

/* ---------- Sync (as the history: by the server's key and the address) ---------- */

type syncSongRec struct {
	Server      string  `json:"server"`
	Path        string  `json:"path"`
	MediaID     string  `json:"mediaId,omitempty"`
	RemoteID    string  `json:"remoteId,omitempty"`
	Title       string  `json:"title"`
	Artist      string  `json:"artist,omitempty"`
	Album       string  `json:"album,omitempty"`
	DurationSec float64 `json:"durationSec,omitempty"`
	AddedAt     int64   `json:"addedAt"`
}

func (c *syncCtx) songKey(s store.FavoriteSong) string {
	sid, ok := c.sidFor(s.ServerID, s.Path)
	if !ok {
		return ""
	}
	return sid + "|" + s.Path
}

func collectSongs(c *syncCtx) (map[string]localItem, bool) {
	out := map[string]localItem{}
	for _, s := range c.st.Songs {
		k := c.songKey(s)
		if k == "" {
			continue
		}
		sid, _ := c.sidFor(s.ServerID, s.Path)
		out[k] = localItem{V: mustJSON(syncSongRec{Server: sid, Path: s.Path, MediaID: s.MediaID, RemoteID: s.RemoteID, Title: s.Title, Artist: s.Artist, Album: s.Album, DurationSec: s.DurationSec, AddedAt: s.AddedAt})}
	}
	return out, true
}

func applySongs(c *syncCtx, ch syncChanges) map[string]bool {
	failed := map[string]bool{}
	_ = c.a.store.Update(func(st *store.State) {
		out := []store.FavoriteSong{}
		for _, s := range st.Songs {
			k := c.songKey(s)
			if _, again := ch.Set[k]; k == "" || !again && !slices.Contains(ch.Del, k) {
				out = append(out, s)
			}
		}
		for k, raw := range ch.Set {
			var r syncSongRec
			if json.Unmarshal(raw, &r) != nil || r.Path == "" {
				continue
			}
			id, ok := c.localID(r.Server)
			if !ok {
				failed[k] = true
				continue
			}
			out = append(out, store.FavoriteSong{Path: store.StripMediaToken(r.Path), ServerID: id, MediaID: r.MediaID, RemoteID: r.RemoteID, Title: r.Title, Artist: r.Artist, Album: r.Album, DurationSec: r.DurationSec, AddedAt: r.AddedAt})
		}
		slices.SortStableFunc(out, func(x, y store.FavoriteSong) int { return int(max(-1, min(1, y.AddedAt-x.AddedAt))) })
		st.Songs = out[:min(len(out), maxSongs)]
	})
	SongsEvent.Broadcast(c.a.Songs())
	return failed
}
