package service

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/dhowden/tag"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/lyrics"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

/* 歌词: the .lrc next to the song, else the words in its tags, else LRCLIB.
   Words with times come before words without, wherever they are from. */

const lrcFileMax = 2 << 20

// SongLyrics are the playing song's words. Source is "file", "tag",
// "online" or "" (none found).
type SongLyrics struct {
	Key    string        `json:"key"`
	Source string        `json:"source"`
	Synced bool          `json:"synced"`
	Lines  []lyrics.Line `json:"lines"`
}

type lyricsEntry struct {
	done chan struct{}
	out  SongLyrics
	at   time.Time
}

var songWords struct {
	sync.Mutex
	byKey map[string]*lyricsEntry
}

// PlayerLyrics looks for the playing song's words, once per song.
func (a *AppAPI) PlayerLyrics() SongLyrics {
	s := withAudio(a.mpv.Snapshot())
	if !s.Audio || s.Path == "" || s.Loading {
		return SongLyrics{}
	}
	c := &songWords
	c.Lock()
	e, ok := c.byKey[s.Path]
	if !ok {
		if c.byKey == nil {
			c.byKey = map[string]*lyricsEntry{}
		}
		for k, old := range c.byKey {
			if len(c.byKey) >= 50 && time.Since(old.at) > time.Minute {
				delete(c.byKey, k)
			}
		}
		e = &lyricsEntry{done: make(chan struct{}), at: time.Now()}
		c.byKey[s.Path] = e
	}
	c.Unlock()
	if !ok {
		req := a.mpv.CurrentRequest()
		addr := req.DisplayPath
		if addr == "" {
			addr = s.Path
		}
		meta := a.mpvMetadata()
		info := a.PlayerMusicInfo()
		var again bool
		e.out, again = a.findLyrics(s.Path, req.ServerID, addr, meta, info, s.Duration)
		close(e.done)
		if again { // the network failed: the next question asks anew
			c.Lock()
			delete(c.byKey, s.Path)
			c.Unlock()
		}
	}
	<-e.done
	return e.out
}

// mpvMetadata is the tags as mpv reads them, by lower-case name.
func (a *AppAPI) mpvMetadata() map[string]string {
	raw, err := a.mpv.RawCommand("get_property", "metadata")
	var m map[string]string
	if err != nil || json.Unmarshal(raw, &m) != nil {
		return nil
	}
	out := make(map[string]string, len(m))
	for k, v := range m {
		out[strings.ToLower(k)] = v
	}
	return out
}

func (a *AppAPI) findLyrics(key, server, addr string, meta map[string]string, info MusicInfo, duration float64) (out SongLyrics, again bool) {
	out = SongLyrics{Key: key, Lines: []lyrics.Line{}}
	var plain SongLyrics
	// take keeps l when it has times; the first without waits.
	take := func(source string, l lyrics.Lyrics) bool {
		if l.Empty() {
			return false
		}
		got := SongLyrics{Key: key, Source: source, Synced: l.Synced, Lines: l.Lines}
		if l.Synced {
			out = got
			return true
		}
		if plain.Source == "" {
			plain = got
		}
		return false
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if take("file", a.lrcBeside(ctx, server, addr)) {
		return out, false
	}
	for _, l := range tagLyrics(ctx, key, meta) {
		if take("tag", l) {
			return out, false
		}
	}
	if !a.store.Snapshot().Settings.LyricsOnlineOff {
		l, err := lyrics.Find(ctx, onlineClient(15*time.Second), songOf(info, vfs.AudioTitle(displayName(addr)), duration))
		again = err != nil && !errors.Is(err, lyrics.ErrNone)
		if err == nil && take("online", l) {
			return out, false
		}
	}
	if plain.Source != "" {
		return plain, false
	}
	return out, again
}

// songOf is what the song is looked up by. One whose tags name no artist
// may say so in its file's name, "Artist - Title".
func songOf(info MusicInfo, file string, duration float64) lyrics.Song {
	s := lyrics.Song{Title: info.Title, Artist: info.Artist, Album: info.Album, Duration: duration}
	if s.Artist == "" {
		s.Artist = info.AlbumArtist
	}
	if s.Artist == "" {
		for _, name := range []string{info.Title, file} {
			if artist, title, ok := strings.Cut(name, " - "); ok {
				s.Artist, s.Title = strings.TrimSpace(artist), strings.TrimSpace(title)
				break
			}
		}
	}
	return s
}

// lrcBeside reads "song.lrc" next to "song.flac".
func (a *AppAPI) lrcBeside(ctx context.Context, server, addr string) lyrics.Lyrics {
	want := func(song string) string { return strings.TrimSuffix(song, extOf(song)) + ".lrc" }
	if isLocalFile(server, addr) {
		dir, name := filepath.Split(addr)
		es, err := os.ReadDir(filepath.Clean(dir))
		if err != nil {
			return lyrics.Lyrics{}
		}
		for _, e := range es {
			if !e.IsDir() && strings.EqualFold(e.Name(), want(name)) {
				if fi, err := e.Info(); err == nil && fi.Size() <= lrcFileMax {
					if b, err := os.ReadFile(filepath.Join(dir, e.Name())); err == nil {
						return lyrics.Parse(lyrics.Decode(b))
					}
				}
			}
		}
		return lyrics.Lyrics{}
	}
	srv, ok := a.serverByID(server)
	if !ok || !sideSubsProtocol(srv) {
		return lyrics.Lyrics{}
	}
	dir, name := vfs.ParentAddress(addr)
	if dir == "" || name == "" {
		return lyrics.Lyrics{}
	}
	list, err := vfs.ListRemote(srv, dir)
	if err != nil {
		return lyrics.Lyrics{}
	}
	for _, e := range list {
		if e.Dir || e.Size > lrcFileMax || !strings.EqualFold(e.Rel, want(name)) {
			continue
		}
		if u, ok := a.fileGatewayURL(srv, e.Addr); ok {
			if b, err := readURL(ctx, u); err == nil {
				return lyrics.Parse(lyrics.Decode(b))
			}
		}
	}
	return lyrics.Lyrics{}
}

// tagLyrics are the words in the song's tags: ID3's timed frame, then what
// any format keeps as text (which may be LRC).
func tagLyrics(ctx context.Context, src string, meta map[string]string) []lyrics.Lyrics {
	var out []lyrics.Lyrics
	add := func(s string) {
		if strings.TrimSpace(s) != "" {
			out = append(out, lyrics.Parse(s))
		}
	}
	if rs, closeFn, err := openMusicSource(ctx, src); err == nil {
		if m, err := tag.ReadFrom(rs); err == nil {
			for k, v := range m.Raw() {
				if b, ok := v.([]byte); ok && (strings.HasPrefix(k, "SYLT") || strings.HasPrefix(k, "SLT")) {
					out = append(out, lyrics.ParseSYLT(b))
				}
			}
			add(m.Lyrics())
		}
		closeFn()
	}
	for _, k := range []string{"syncedlyrics", "lyrics", "unsyncedlyrics", "unsynced lyrics", "wm/lyrics", "uslt"} {
		add(meta[k])
	}
	for k, v := range meta { // ffmpeg: "lyrics-eng"
		if strings.HasPrefix(k, "lyrics-") {
			add(v)
		}
	}
	return out
}

// PlayerSetLyrics shows or hides the words on the music screen.
func (a *AppAPI) PlayerSetLyrics(on bool) error {
	err := a.store.Update(func(st *store.State) { st.Settings.LyricsOff = !on })
	a.emitPlayerPrefs()
	a.settingsChanged("")
	return err
}

// PlayerSetMusicStyle turns the music screen to the record player ("") or
// the album's cover ("cover").
func (a *AppAPI) PlayerSetMusicStyle(style string) error {
	err := a.store.Update(func(st *store.State) { st.Settings.MusicStyle = musicStyle(style) })
	a.emitPlayerPrefs()
	a.settingsChanged("")
	return err
}
