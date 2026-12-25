package service

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// The subtitles next to a film on a media server. The film starts without
// waiting for them; each is downloaded first and then shown to mpv as a
// file, so a slow server never holds the player up.

func serverSubRoot() string { return filepath.Join(os.TempDir(), "myplayergo-serversubs") }

// dropServerSubs clears what earlier runs left (another player may be
// showing the newer ones).
func dropServerSubs() {
	old, _ := filepath.Glob(filepath.Join(serverSubRoot(), "*"))
	for _, dir := range old {
		if fi, err := os.Stat(dir); err == nil && time.Since(fi.ModTime()) > 24*time.Hour {
			_ = os.RemoveAll(dir)
		}
	}
}

// addServerSubs loads the subtitles next to what req plays. stream is its
// address on the server (req.Path may be where that led). picked: the user
// chose a subtitle for this film, which stays.
func (a *AppAPI) addServerSubs(req mpv.PlayRequest, stream string, picked bool) {
	st := a.store.Snapshot().Settings
	if !st.AutoLoadExternalSub || req.ReportItemID == "" || req.Live || req.LocalCopy || req.DiscDevice != "" || req.BlurayMenu {
		return
	}
	srv, ok := a.serverByID(req.ServerID)
	if !ok || !vfs.IsMediaServer(srv.Protocol) {
		return
	}
	_, version := vfs.StreamVersion(stream)
	list, err := vfs.MediaServerSubs(srv, req.ReportItemID, version)
	if err != nil || len(list) == 0 {
		return
	}
	now := func() (mpv.LiveSnapshot, bool) {
		s := a.mpv.Snapshot()
		return s, s.Running && s.Path == req.Path
	}
	// Until the film shows, and mpv has picked among its own tracks.
	var s mpv.LiveSnapshot
	for end := time.Now().Add(90 * time.Second); ; time.Sleep(150 * time.Millisecond) {
		var on bool
		if s, on = now(); !on || time.Now().After(end) {
			return
		}
		if !s.Loading && len(s.Tracks) > 0 {
			break
		}
	}
	if s.Audio || s.Image {
		return
	}
	first := s.SubID
	best := -1
	if !picked {
		best = bestServerSub(list, s, st.SubLangs)
	}
	if best > 0 { // the one to show comes first
		list[0], list[best] = list[best], list[0]
		best = 0
	}
	if err := os.MkdirAll(serverSubRoot(), 0o755); err != nil {
		return
	}
	dir, err := os.MkdirTemp(serverSubRoot(), "")
	if err != nil {
		return
	}
	used := map[string]bool{}
	for i, sub := range list {
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		b, err := vfs.ReadServerSub(ctx, srv, sub)
		cancel()
		s, on := now()
		if !on {
			return
		}
		if err != nil {
			continue
		}
		name := sanitizeName(sub.Name)
		for used[strings.ToLower(name)] {
			name = "_" + name
		}
		used[strings.ToLower(name)] = true
		p := filepath.Join(dir, name)
		if os.WriteFile(p, b, 0o644) != nil {
			return
		}
		// The user may have chosen another meanwhile.
		_ = a.mpv.AddSubtitleAs(p, sub.Lang, i == best && s.SubID == first)
	}
}

// bestServerSub is the subtitle of list to show instead of the one mpv
// chose among the film's own, or -1: a file next to the film goes before a
// track in it, unless that one is in a language preferred to the file's.
func bestServerSub(list []vfs.ServerSub, s mpv.LiveSnapshot, langs []string) int {
	best, rank := -1, 0
	for i, sub := range list {
		r := mpv.SubLangRank(langs, sub.Lang, sub.Suffix)*2 + 1
		if !sub.Forced {
			r--
		}
		if best < 0 || r < rank {
			best, rank = i, r
		}
	}
	for _, t := range s.Tracks {
		if t.Type == "sub" && t.ID == s.SubID && s.SubID > 0 && best >= 0 && mpv.SubLangRank(langs, t.Lang, t.Title)*2 < rank {
			return -1
		}
	}
	return best
}

// serverSubAddr names one in a download's index, which outlives the token
// in its real address.
func serverSubAddr(s vfs.ServerSub) string { return "sub:" + s.Suffix }

// serverSubFiles are a media server's subtitles as files of a download.
func serverSubFiles(list []vfs.ServerSub, local string) []dlFile {
	base := strings.TrimSuffix(local, filepath.Ext(local))
	var out []dlFile
	for _, s := range list {
		rel := sanitizeName(base + s.Suffix)
		if slices.ContainsFunc(out, func(f dlFile) bool { return strings.EqualFold(f.Rel, rel) }) {
			continue
		}
		out = append(out, dlFile{Addr: serverSubAddr(s), Rel: rel, Optional: true})
	}
	return out
}
