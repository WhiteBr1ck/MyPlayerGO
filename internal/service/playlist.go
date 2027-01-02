package service

import (
	"context"
	"math"
	"math/rand/v2"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 播放列表: what comes before and after the file that plays. It makes
// itself from wherever the file lies: its folder (this PC, a share, a cloud
// drive), its season (a media server), or the list the library page showed.
// Files the user put next come first and are gone once played.

// PlaylistItem is one file of the list, with what it takes to play it.
type PlaylistItem struct {
	MovieID      string   `json:"-"`
	MoreParts    bool     `json:"-"`
	PendingParts []string `json:"-"`

	Title    string  `json:"title"`
	Sub      string  `json:"sub,omitempty"`
	ThumbURL string  `json:"thumbUrl,omitempty"`
	Duration float64 `json:"durationSec,omitempty"`
	Progress float64 `json:"progress,omitempty"`
	Watched  bool    `json:"watched,omitempty"`

	Path          string `json:"path"`
	ServerID      string `json:"serverId"`
	MediaID       string `json:"mediaId"`
	RemoteID      string `json:"remoteId,omitempty"`
	LogoURL       string `json:"logoUrl,omitempty"`
	PlayTitle     string `json:"playTitle,omitempty"`
	HasBlurayMenu bool   `json:"hasBlurayMenu,omitempty"`
}

// PlaylistState is the list as the player shows it.
type PlaylistState struct {
	Title string         `json:"title"`
	Items []PlaylistItem `json:"items"`
	// Current is the place in Items, -1 while a file put next plays (After
	// says where the list goes on).
	Current int            `json:"current"`
	After   int            `json:"after"`
	Next    []PlaylistItem `json:"next"`
	Playing *PlaylistItem  `json:"playing,omitempty"`
	Audio   bool           `json:"audio"`
	Image   bool           `json:"image,omitempty"`
	Loading bool           `json:"loading,omitempty"`
	HasPrev bool           `json:"hasPrev"`
	HasNext bool           `json:"hasNext"`
	Auto    bool           `json:"auto"`
	Shuffle bool           `json:"shuffle"`
	Repeat  string         `json:"repeat"`
}

var PlaylistEvent = mygo.NewEvent[PlaylistState]("myplayergo:playlist")

// playlist walks a list: at is the place of the file playing (or of the one
// before, while queued), order the way through the places.
type playlist struct {
	mu      sync.Mutex
	gen     int
	title   string
	items   []PlaylistItem
	order   []int
	at      int
	next    []PlaylistItem
	queued  *PlaylistItem
	audio   bool
	loading bool
	shuffle bool
	repeat  string
}

var playing = &playlist{at: -1}

// set takes a new list with the file playing at place at.
func (p *playlist) set(title string, items []PlaylistItem, at int) {
	p.title, p.items, p.at = title, items, at
	p.reorder()
}

// reorder lays the way through the list: as it is, or shuffled with the
// file playing first.
func (p *playlist) reorder() {
	p.order = make([]int, len(p.items))
	for i := range p.order {
		p.order[i] = i
	}
	if !p.audio || !p.shuffle || len(p.order) < 2 {
		return
	}
	rand.Shuffle(len(p.order), func(i, j int) { p.order[i], p.order[j] = p.order[j], p.order[i] })
	if i := slices.Index(p.order, p.at); i > 0 {
		p.order[0], p.order[i] = p.order[i], p.order[0]
	}
}

// step is the place dir away from the file playing, -1 at an end.
func (p *playlist) step(dir int) int {
	i := slices.Index(p.order, p.at)
	if i < 0 {
		return -1
	}
	if dir < 0 && p.queued != nil {
		return p.at // back from a file put next
	}
	i += dir
	if p.audio && p.repeat == "all" && len(p.order) > 1 {
		i = (i + len(p.order)) % len(p.order)
	}
	if i < 0 || i >= len(p.order) {
		return -1
	}
	return p.order[i]
}

// take moves to the previous or next file and returns it.
func (p *playlist) take(dir int) (PlaylistItem, bool) {
	if dir > 0 && len(p.next) > 0 {
		it := p.next[0]
		p.next = slices.Clone(p.next[1:])
		p.queued = &it
		return it, true
	}
	i := p.step(dir)
	if i < 0 {
		return PlaylistItem{}, false
	}
	p.at, p.queued = i, nil
	return p.items[i], true
}

func (p *playlist) hasNext() bool { return len(p.next) > 0 || p.step(1) >= 0 }

// The next disc belongs to the same movie even if auto-next is off.
func (p *playlist) continuesMovie() bool {
	i := p.step(1)
	return p.queued == nil && i >= 0 && p.items[p.at].MoreParts &&
		p.items[p.at].MovieID != "" && p.items[p.at].MovieID == p.items[i].MovieID
}

// hasContinuousDiscNext reports whether the next item in the playlist is the
// next disc of the same multi-CD movie (same directory + same base stem before
// explicit CD/Disc/Part suffix, higher numeric order). Multi-CD discs always
// auto-continue seamlessly even when global AutoNext is off.
func (p *playlist) hasContinuousDiscNext() bool {
	if len(p.next) > 0 || p.audio || p.at < 0 || p.at >= len(p.items) {
		return false
	}
	nxt := p.step(1)
	if nxt < 0 || nxt >= len(p.items) {
		return false
	}
	return sameMultiDiscNext(p.items[p.at].Path, p.items[nxt].Path)
}

func sameMultiDiscNext(curPath, nextPath string) bool {
	if curPath == "" || nextPath == "" {
		return false
	}
	cDir := strings.ToLower(filepath.Dir(strings.ReplaceAll(curPath, `\`, "/")))
	nDir := strings.ToLower(filepath.Dir(strings.ReplaceAll(nextPath, `\`, "/")))
	if cDir != nDir {
		return false
	}
	cName := filepath.Base(strings.ReplaceAll(curPath, `\`, "/"))
	nName := filepath.Base(strings.ReplaceAll(nextPath, `\`, "/"))
	cBase := strings.TrimSuffix(cName, filepath.Ext(cName))
	nBase := strings.TrimSuffix(nName, filepath.Ext(nName))
	cStem, _, cOrder, cOK := scrape.ParseDiscPart(cBase)
	nStem, _, nOrder, nOK := scrape.ParseDiscPart(nBase)
	return cOK && nOK && nOrder > cOrder && strings.EqualFold(cStem, nStem)
}

func (a *AppAPI) playlistState() PlaylistState {
	s := a.store.Snapshot().Settings
	p := playing
	p.mu.Lock()
	defer p.mu.Unlock()
	st := PlaylistState{Title: p.title, Items: slices.Clone(p.items), Current: p.at, After: p.at, Next: slices.Clone(p.next), Audio: p.audio, Loading: p.loading,
		HasPrev: p.step(-1) >= 0, HasNext: p.hasNext(), Auto: s.AutoNext, Shuffle: s.MusicShuffle, Repeat: s.MusicRepeat}
	if p.queued != nil {
		q := *p.queued
		st.Current, st.Playing = -1, &q
	}
	switch {
	case st.Playing != nil:
		st.Image = vfs.IsImageFile(st.Playing.Path)
	case p.at >= 0 && p.at < len(p.items):
		st.Image = vfs.IsImageFile(p.items[p.at].Path)
	}
	if st.Items == nil {
		st.Items = []PlaylistItem{}
	}
	if st.Next == nil {
		st.Next = []PlaylistItem{}
	}
	a.markPlayed(st.Items)
	return st
}

// markPlayed lays what the history knows over files (a media server's
// items bring their own).
func (a *AppAPI) markPlayed(items []PlaylistItem) {
	st := a.store.Snapshot()
	byPath := make(map[string]store.HistoryEntry, len(st.History))
	for _, h := range st.History {
		byPath[store.StripMediaToken(h.Path)] = h
	}
	watched := make(map[string]bool, len(st.Watched))
	for _, id := range st.Watched {
		watched[id] = true
	}
	for i := range items {
		it := &items[i]
		h, ok := byPath[store.StripMediaToken(it.Path)]
		if ok && h.DurationSec > 0 {
			it.Duration = h.DurationSec
			it.Progress = math.Min(1, h.PositionSec/h.DurationSec)
			if it.Progress >= store.WatchedShare {
				it.Watched = true
			}
		}
		if it.RemoteID == "" && watched[it.MediaID] {
			it.Watched = true
		}
	}
}

// playlistChanged tells the player's pages and the taskbar buttons, and
// sets what mpv does at the end of the file.
func (a *AppAPI) playlistChanged() {
	st := a.playlistState()
	thumbs.mu.Lock()
	more := thumbs.hasNext != st.HasNext
	thumbs.hasPrev, thumbs.hasNext = st.HasPrev, st.HasNext
	thumbs.mu.Unlock()
	if more {
		a.skipRefresh() // the credits' 下一集 depends on it
	}
	a.refreshThumbBar()
	a.applyLoop()
	for _, w := range a.playerWindows() {
		_ = PlaylistEvent.Emit(w, st)
	}
}

// applyLoop makes mpv repeat the file where that is asked for: 单曲循环 for
// music; 循环播放 for films, unless the next one is to follow.
func (a *AppAPI) applyLoop() {
	if a.mpv == nil || !a.mpv.IsRunning() {
		return
	}
	s := a.store.Snapshot().Settings
	playing.mu.Lock()
	audio, more, discNext := playing.audio, playing.hasNext(), playing.continuesMovie() || playing.hasContinuousDiscNext()
	playing.mu.Unlock()
	action := s.EndAction
	if audio {
		action = "pause"
		if s.MusicRepeat == "one" {
			action = "loop"
		}
	} else if (s.AutoNext && more) || discNext {
		action = "pause"
	}
	_ = a.mpv.SetEndAction(action)
}

// playlistFor makes the list of a file that starts by itself (not from the
// list). given is the list the page showed, if it is in one.
func (a *AppAPI) playlistFor(req mpv.PlayRequest, given []PlaylistItem) {
	s := a.store.Snapshot().Settings
	p := playing
	p.mu.Lock()
	p.gen++
	gen := p.gen
	p.audio = vfs.IsAudioFile(req.DisplayPath)
	p.shuffle, p.repeat = s.MusicShuffle, s.MusicRepeat
	p.queued, p.loading = nil, true
	p.set("", nil, -1)
	audio := p.audio
	p.mu.Unlock()
	a.playlistChanged()
	go func() {
		title, items := "", given
		if req.Live || req.DiscDevice != "" || req.BlurayMenu {
			items = nil
		} else if len(items) == 0 {
			title, items = a.playlistOf(req, audio)
		} else if items[0].MovieID != "" {
			title = items[0].Sub
		} else {
			title = a.folderTitle(req)
			for i := range items {
				if items[i].ThumbURL == "" && !audio && items[i].RemoteID == "" {
					items[i].ThumbURL = a.frameThumbURL(items[i].ServerID, items[i].Path)
				}
			}
		}
		at := slices.IndexFunc(items, func(it PlaylistItem) bool { return samePlaylistFile(it, req) })
		if at < 0 {
			items = nil
		}
		p.mu.Lock()
		if p.gen != gen {
			p.mu.Unlock()
			return
		}
		p.loading = false
		p.set(title, items, at)
		p.mu.Unlock()
		a.playlistChanged()
		a.preparePictures()
	}()
}

func samePlaylistFile(it PlaylistItem, req mpv.PlayRequest) bool {
	if it.RemoteID != "" || req.ReportItemID != "" {
		return it.RemoteID == req.ReportItemID
	}
	if it.MediaID != "" && it.MediaID == req.MediaID {
		return true
	}
	return strings.EqualFold(store.StripMediaToken(it.Path), store.StripMediaToken(req.DisplayPath))
}

// onThisPC: a path of this computer, no address.
func onThisPC(p string) bool { return filepath.IsAbs(p) && !strings.Contains(p, "://") }

// folderTitle names the folder a file lies in.
func (a *AppAPI) folderTitle(req mpv.PlayRequest) string {
	if a.gateway != nil && strings.HasPrefix(req.DisplayPath, a.gateway.BaseURL) && vfs.IsImageFile(req.DisplayPath) {
		return i18n.T("stills.title")
	}
	if onThisPC(req.DisplayPath) {
		return filepath.Base(filepath.Dir(req.DisplayPath))
	}
	dir, _ := vfs.ParentAddress(req.DisplayPath)
	dir = strings.TrimRight(dir, "/")
	name := dir[strings.LastIndexByte(dir, '/')+1:]
	if srv, ok := a.serverByID(req.ServerID); ok && srv.Protocol == "WebDAV" {
		if u, err := url.PathUnescape(name); err == nil {
			name = u
		}
	}
	return name
}

// playlistOf finds what lies beside the file: its season, or its folder.
func (a *AppAPI) playlistOf(req mpv.PlayRequest, audio bool) (string, []PlaylistItem) {
	srv, ok := a.serverByID(req.ServerID)
	if ok && vfs.IsMediaServer(srv.Protocol) {
		return a.seasonOf(srv, req)
	}
	type file struct{ name, addr string }
	var files []file
	switch {
	case onThisPC(req.DisplayPath):
		dir := filepath.Dir(req.DisplayPath)
		es, err := os.ReadDir(dir)
		if err != nil {
			return "", nil
		}
		for _, e := range es {
			if !e.IsDir() {
				files = append(files, file{e.Name(), filepath.Join(dir, e.Name())})
			}
		}
	case ok && sideSubsProtocol(srv):
		dir, _ := vfs.ParentAddress(req.DisplayPath)
		if dir == "" {
			return "", nil
		}
		es, err := vfs.ListRemote(srv, dir)
		if err != nil {
			return "", nil
		}
		for _, e := range es {
			if !e.Dir {
				files = append(files, file{e.Rel, e.Addr})
			}
		}
	default:
		return "", nil
	}
	sort.SliceStable(files, func(i, j int) bool { return vfs.NaturalLess(files[i].name, files[j].name) })
	serverID := req.ServerID
	if !ok {
		serverID = "local"
	}
	// A film's poster isn't one of the folder's pictures, unless it is what
	// was opened.
	art := func(string) bool { return false }
	if own := fileOf(req.DisplayPath); vfs.IsImageFile(own) {
		names := make([]string, len(files))
		for i, f := range files {
			names[i] = f.name
		}
		if is := vfs.Artwork(names); !is(own) {
			art = is
		}
	}
	var items []PlaylistItem
	for _, f := range files {
		if art(f.name) || strings.HasPrefix(f.name, ".") || fileClass(f.name) != fileClass(fileOf(req.DisplayPath)) || strings.EqualFold(extOf(f.name), ".iso") {
			continue
		}
		it := PlaylistItem{Path: f.addr, ServerID: serverID, MediaID: store.MediaID(f.addr)}
		if audio {
			it.Title = vfs.AudioTitle(f.name)
		} else if vfs.IsImageFile(f.name) {
			it.Title, it.PlayTitle = f.name, f.name
			it.ThumbURL = a.imageThumbURL(serverID, f.addr)
		} else {
			it.Title = strings.TrimSuffix(f.name, extOf(f.name))
			it.PlayTitle = vfs.PrettyTitle(f.name)
			it.ThumbURL = a.frameThumbURL(serverID, f.addr)
		}
		items = append(items, it)
	}
	return a.folderTitle(req), items
}

// fileClass keeps films, music and pictures to lists of their own.
func fileClass(name string) string {
	switch {
	case vfs.IsAudioFile(name):
		return "audio"
	case vfs.IsImageFile(name):
		return "image"
	case vfs.IsMediaFile(name):
		return "video"
	}
	return ""
}

// imageThumbURL is the address of a small copy of a picture.
func (a *AppAPI) imageThumbURL(serverID, p string) string {
	if a.gateway == nil {
		return ""
	}
	return a.gateway.BaseURL + "/thumb/image?server=" + url.QueryEscape(serverID) + "&path=" + url.QueryEscape(p)
}

// frameThumbURL is the address of a frame of a file, "" where the setting
// doesn't allow taking one.
func (a *AppAPI) frameThumbURL(serverID, p string) string {
	switch mode := a.store.Snapshot().Settings.FrameThumbs; {
	case a.gateway == nil, vfs.IsStrmFile(p), mode == "off", mode != "on" && !onThisPC(p):
		return ""
	}
	return a.gateway.BaseURL + "/thumb/frame?server=" + url.QueryEscape(serverID) + "&path=" + url.QueryEscape(p)
}

// seasonOf lists the episodes of the season an episode belongs to.
func (a *AppAPI) seasonOf(srv store.MountServer, req mpv.PlayRequest) (string, []PlaylistItem) {
	if req.ReportItemID == "" || a.gateway == nil {
		return "", nil
	}
	it, err := vfs.MediaServerItem(srv, a.gateway.BaseURL, req.ReportItemID)
	if err != nil || it.Type != "Episode" || it.SeriesID == "" {
		return "", nil
	}
	eps, err := vfs.MediaServerEpisodes(srv, a.gateway.BaseURL, it.SeriesID, it.SeasonID)
	if err != nil {
		return "", nil
	}
	var items []PlaylistItem
	for _, e := range eps {
		if e.Media == nil {
			continue
		}
		p := e.Media.StreamURL
		if p == "" {
			p = e.Media.Path
		}
		pi := PlaylistItem{Title: e.Name, Sub: e.EpisodeLabel, ThumbURL: e.ThumbURL, Duration: float64(e.RuntimeSec), Watched: e.Played,
			Path: p, ServerID: srv.ID, MediaID: e.Media.ID, RemoteID: e.ID, LogoURL: e.LogoURL, HasBlurayMenu: e.Media.HasBlurayMenu,
			PlayTitle: strings.TrimSpace(e.SeriesName + " " + e.EpisodeLabel)}
		if e.RuntimeSec > 0 && !e.Played {
			pi.Progress = float64(e.PositionSec) / float64(e.RuntimeSec)
		}
		items = append(items, pi)
	}
	return strings.TrimSpace(it.SeriesName + "  " + it.SeasonName), items
}

// resumePoint is where a file of the list starts: songs from the start,
// films where they were left.
func (a *AppAPI) resumePoint(it PlaylistItem) float64 {
	st := a.store.Snapshot()
	if !st.Settings.RememberProgress || vfs.IsAudioFile(it.Path) {
		return 0
	}
	one := []PlaylistItem{it}
	a.markPlayed(one)
	pos := one[0].Progress * one[0].Duration
	if one[0].Duration <= 0 || pos >= one[0].Duration-20 {
		return 0
	}
	return math.Floor(pos)
}

func (a *AppAPI) playListed(it PlaylistItem) {
	if it.RemoteID == "" {
		// Put next from the history, which knows the server's item.
		for _, h := range a.store.Snapshot().History {
			if h.RemoteID != "" && h.ServerID == it.ServerID && store.StripMediaToken(h.Path) == store.StripMediaToken(it.Path) {
				it.RemoteID = h.RemoteID
				break
			}
		}
	}
	req := mpv.PlayRequest{Path: it.Path, Title: it.PlayTitle, ServerID: it.ServerID, MediaID: it.MediaID, ReportItemID: it.RemoteID, LogoURL: it.LogoURL,
		MovieID: it.MovieID, MoreParts: it.MoreParts, PendingParts: it.PendingParts,
		HasBlurayMenu: it.HasBlurayMenu, StartSec: a.resumePoint(it)}
	if req.Title == "" {
		req.Title = it.Title
	}
	if vfs.IsImageFile(it.Path) {
		a.turnTo(req)
		return
	}
	go func() {
		_, _ = a.playMedia(context.Background(), req, nil, true)
		a.playlistChanged()
	}()
}

// turning is the picture on its way: with the key held, the ones passed
// over are left out and the latest is shown as soon as it can be.
var turning struct {
	mu   sync.Mutex
	stop context.CancelFunc
	one  sync.Mutex
}

func (a *AppAPI) turnTo(req mpv.PlayRequest) {
	a.playlistChanged() // its number, at once
	ctx, cancel := context.WithCancel(context.Background())
	turning.mu.Lock()
	if turning.stop != nil {
		turning.stop()
	}
	turning.stop = cancel
	turning.mu.Unlock()
	go func() {
		turning.one.Lock()
		defer turning.one.Unlock()
		if ctx.Err() != nil {
			return
		}
		if _, err := a.playMedia(ctx, req, nil, true); err != nil {
			return
		}
		// Each one that began is seen.
		for end := time.Now().Add(1500 * time.Millisecond); time.Now().Before(end) && a.mpv.Snapshot().Loading; {
			time.Sleep(4 * time.Millisecond)
		}
	}()
}

// playStep plays the previous or next file; false at the end of the list.
func (a *AppAPI) playStep(dir int) bool {
	playing.mu.Lock()
	it, ok := playing.take(dir)
	playing.mu.Unlock()
	if ok {
		a.playListed(it)
	}
	return ok
}

// playlistClosed forgets the list when the player closes.
func (a *AppAPI) playlistClosed() {
	playing.mu.Lock()
	playing.gen++
	playing.next, playing.queued, playing.loading = nil, nil, false
	playing.set("", nil, -1)
	playing.mu.Unlock()
}

// playlistEnded decides what follows a file that ended; true when another
// one starts.
func (a *AppAPI) playlistEnded(audio bool) bool {
	s := a.store.Snapshot().Settings
	playing.mu.Lock()
	put := len(playing.next) > 0
	discNext := playing.continuesMovie() || playing.hasContinuousDiscNext()
	playing.mu.Unlock()
	if !put && !discNext && (audio && s.MusicEnd == "stop" || !audio && !s.AutoNext) {
		return false
	}
	return a.playStep(1)
}

// ---- What the pages call ----

// PlaylistGet is the list of what plays.
func (a *AppAPI) PlaylistGet() PlaylistState { return a.playlistState() }

// PlaylistPlay plays the file at a place of the list, or of those put next.
func (a *AppAPI) PlaylistPlay(index int, next bool) {
	p := playing
	p.mu.Lock()
	var it PlaylistItem
	ok := false
	if next && index >= 0 && index < len(p.next) {
		it, ok = p.next[index], true
		p.next = slices.Delete(slices.Clone(p.next), index, index+1)
		q := it
		p.queued = &q
	} else if !next && index >= 0 && index < len(p.items) {
		it, ok = p.items[index], true
		p.at, p.queued = index, nil
		if p.audio && p.shuffle {
			p.reorder()
		}
	}
	p.mu.Unlock()
	if ok {
		a.playListed(it)
	}
}

// PlaylistStep plays the previous (-1) or next (1) file.
func (a *AppAPI) PlaylistStep(dir int) bool { return a.playStep(dir) }

// PlaylistAddNext puts files next, after those put there before.
func (a *AppAPI) PlaylistAddNext(items []PlaylistItem) {
	playing.mu.Lock()
	playing.next = append(slices.Clone(playing.next), items...)
	playing.mu.Unlock()
	a.playlistChanged()
}

// PlaylistSetNext takes the files put next in a new order, some perhaps
// left out: places in the old one.
func (a *AppAPI) PlaylistSetNext(places []int) {
	playing.mu.Lock()
	var out []PlaylistItem
	seen := map[int]bool{}
	for _, i := range places {
		if i >= 0 && i < len(playing.next) && !seen[i] {
			seen[i] = true
			out = append(out, playing.next[i])
		}
	}
	playing.next = out
	playing.mu.Unlock()
	a.playlistChanged()
}

// PlaylistSetMode changes how the list goes on: key "auto" (films: the next
// one follows), "shuffle" or "repeat" ("", "all", "one").
func (a *AppAPI) PlaylistSetMode(key string, on bool, repeat string) error {
	err := a.store.Update(func(st *store.State) {
		switch key {
		case "auto":
			st.Settings.AutoNext = on
		case "shuffle":
			st.Settings.MusicShuffle = on
		case "repeat":
			if slices.Contains([]string{"", "all", "one"}, repeat) {
				st.Settings.MusicRepeat = repeat
			}
		}
	})
	a.playlistSettings()
	a.playerSetting()
	return err
}

// playlistSettings takes the settings over into the list that plays.
func (a *AppAPI) playlistSettings() {
	s := a.store.Snapshot().Settings
	playing.mu.Lock()
	playing.repeat = s.MusicRepeat
	if playing.shuffle != s.MusicShuffle {
		playing.shuffle = s.MusicShuffle
		playing.reorder()
	}
	playing.mu.Unlock()
	a.playlistChanged()
}
