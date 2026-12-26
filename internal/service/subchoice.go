package service

import (
	"encoding/json"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 记住字幕选择: the subtitle the user picked in the player (or that they want
// none) is shown again the next time, for a film by itself, for an episode
// in its whole show. Kept in subchoice.json in the data folder.

// subChoice is what was picked: words that find it again among other tracks.
type subChoice struct {
	Off      bool   `json:"off,omitempty"`
	External bool   `json:"external,omitempty"`
	Lang     string `json:"lang,omitempty"`
	// Title without the film's own name, which changes with the episode.
	Title  string `json:"title,omitempty"`
	Codec  string `json:"codec,omitempty"`
	Forced bool   `json:"forced,omitempty"`
	At     int64  `json:"at"`
}

const (
	subChoiceMax = 1000
	// subChoiceHold is how long the choice is kept up against tracks that
	// come late (a server's files are fetched once the film shows).
	subChoiceHold = 90 * time.Second
)

var subChoices struct {
	sync.Mutex
	gen    int
	path   string // the file playing
	name   string // its own name
	keys   []string
	want   *subChoice
	until  time.Time
	asked  int  // the track asked for last, -1 none yet
	over   bool // the user (or something they turned on) has chosen since
	series map[string]string
}

func (a *AppAPI) subChoiceFile() string { return filepath.Join(a.store.DataDir, "subchoice.json") }

// The file is read each time: an extra player is another process.
func (a *AppAPI) readSubChoices() map[string]subChoice {
	m := map[string]subChoice{}
	if b, err := os.ReadFile(a.subChoiceFile()); err == nil {
		_ = json.Unmarshal(b, &m)
	}
	return m
}

func (a *AppAPI) writeSubChoices(m map[string]subChoice) {
	if len(m) > subChoiceMax {
		at := make([]int64, 0, len(m))
		for _, c := range m {
			at = append(at, c.At)
		}
		slices.Sort(at)
		for k, c := range m {
			if c.At < at[len(at)-subChoiceMax] {
				delete(m, k)
			}
		}
	}
	b, err := json.Marshal(m)
	if err != nil {
		return
	}
	p := a.subChoiceFile()
	if os.WriteFile(p+".tmp", b, 0o644) == nil {
		_ = os.Rename(p+".tmp", p)
	}
}

func unescapePath(s string) string {
	if u, err := url.PathUnescape(s); err == nil {
		return u
	}
	return s
}

// fileSubKey is a file's place in the memory: a film's own, an episode's
// show (its folder, or the one above a season's, with the show's title).
func fileSubKey(display string) string {
	if strings.Contains(display, "://") {
		display = unescapePath(store.StripMediaToken(display))
	}
	display = strings.ReplaceAll(display, "\\", "/")
	dir, file := "", display
	if i := strings.LastIndex(display, "/"); i >= 0 {
		dir, file = display[:i], display[i+1:]
	}
	g := scrape.ParseName(file)
	if g.Episode <= 0 {
		return "file|" + strings.ToLower(display)
	}
	if i := strings.LastIndex(dir, "/"); i > 0 {
		if _, _, ok := scrape.SeasonFolder(dir[i+1:]); ok {
			dir = dir[:i]
		}
	}
	return "show|" + strings.ToLower(dir) + "|" + scrape.TitleKey(g.Title)
}

// subChoiceStart is called with each file about to play, and says which
// subtitle it opens with (PlayRequest.SubStart): mpv would keep the number the
// file before had, which is any track of this one.
func (a *AppAPI) subChoiceStart(req mpv.PlayRequest) string {
	c := &subChoices
	c.Lock()
	c.gen++
	gen := c.gen
	c.path, c.keys, c.want, c.asked, c.over = "", nil, nil, -1, false
	c.Unlock()
	if req.Live || req.BlurayMenu || req.DisplayPath == "" || vfs.IsAudioFile(req.DisplayPath) || vfs.IsImageFile(req.DisplayPath) || a.store.Snapshot().Settings.SubChoiceOff {
		return ""
	}
	display := req.DisplayPath
	if !strings.HasPrefix(display, "http") {
		display = filepath.ToSlash(display)
	}
	name := display[strings.LastIndex(display, "/")+1:]
	if i := strings.IndexByte(name, '?'); i >= 0 {
		name = name[:i]
	}
	name = unescapePath(name)
	set := func(keys []string) string {
		m := a.readSubChoices()
		c.Lock()
		defer c.Unlock()
		if c.gen != gen {
			return "auto"
		}
		c.path, c.name, c.keys = req.Path, strings.TrimSuffix(name, filepath.Ext(name)), keys
		c.until = time.Now().Add(subChoiceHold)
		for _, k := range keys {
			if w, ok := m[k]; ok {
				c.want = &w
				if w.Off {
					return "no"
				}
				break
			}
		}
		return "auto"
	}
	srv, ok := a.serverByID(req.ServerID)
	if !ok || !vfs.IsMediaServer(srv.Protocol) || req.ReportItemID == "" {
		return set([]string{fileSubKey(display)})
	}
	item := "item|" + srv.ID + "|" + req.ReportItemID
	c.Lock()
	show, known := c.series[item]
	c.Unlock()
	keysOf := func(show string) []string {
		if show == "" {
			return []string{item}
		}
		return []string{"show|" + srv.ID + "|" + show}
	}
	if known {
		return set(keysOf(show))
	}
	go func() {
		show, err := vfs.MediaServerSeries(srv, req.ReportItemID)
		if err != nil {
			set([]string{item})
			return
		}
		c.Lock()
		if c.series == nil {
			c.series = map[string]string{}
		}
		c.series[item] = show
		c.Unlock()
		set(keysOf(show))
		a.subChoiceObserve(a.mpv.Snapshot())
	}()
	return "auto"
}

// subTitleOf is a track's title without the film's own name.
func subTitleOf(t mpv.TrackInfo, film string) string {
	title := strings.ToLower(strings.TrimSpace(t.Title))
	if t.External {
		title = strings.TrimPrefix(title, strings.ToLower(film))
	}
	return strings.Trim(title, " .-_")
}

// subFit says how well a track is what was picked; 0: it isn't.
func subFit(w subChoice, t mpv.TrackInfo, film string) int {
	if t.Type != "sub" || t.Made != "" {
		return 0
	}
	title := subTitleOf(t, film)
	sameTitle := title == w.Title
	sameLang := strings.EqualFold(t.Lang, w.Lang)
	// 简体 and 繁體 are both "chi" to most files: their names tell.
	script := func(lang, title string) int { return mpv.SubLangRank([]string{"zh-Hans", "zh-Hant"}, lang, title) }
	if a, b := script(t.Lang, title), script(w.Lang, w.Title); a != b {
		return 0
	}
	if !(sameTitle && title != "") && !(sameLang && w.Lang != "") && !(sameTitle && sameLang && t.External == w.External) {
		return 0
	}
	fit := 1
	for _, x := range []struct {
		ok bool
		n  int
	}{{sameTitle, 16}, {t.External == w.External, 8}, {sameLang, 4}, {t.Forced == w.Forced, 2}, {t.Codec == w.Codec, 1}} {
		if x.ok {
			fit += x.n
		}
	}
	return fit
}

// subPick is the track to show for w: its ID, 0 for none, -1 to leave the
// one the player chose.
func subPick(w subChoice, tracks []mpv.TrackInfo, film string) int {
	if w.Off {
		return 0
	}
	best, fit := -1, 0
	for _, t := range tracks {
		if f := subFit(w, t, film); f > fit {
			best, fit = t.ID, f
		}
	}
	return best
}

// subChoiceObserve shows what was picked the last time, as soon as its track
// is there.
func (a *AppAPI) subChoiceObserve(s mpv.LiveSnapshot) {
	c := &subChoices
	c.Lock()
	if c.want == nil || c.over || s.Loading || !s.Running || s.Path != c.path || len(s.Tracks) == 0 {
		c.Unlock()
		return
	}
	if time.Now().After(c.until) {
		c.over = true
		c.Unlock()
		return
	}
	for _, t := range s.Tracks {
		if t.Type == "sub" && t.ID == s.SubID && t.Made != "" {
			c.over = true // a translation, or what is heard: turned on since
			c.Unlock()
			return
		}
	}
	id := subPick(*c.want, s.Tracks, c.name)
	if id < 0 || id == s.SubID {
		c.Unlock()
		return
	}
	again := c.asked == id
	c.asked = id
	c.Unlock()
	if again { // mpv is still on its way to it
		time.Sleep(50 * time.Millisecond)
	}
	_ = a.mpv.SetTrack("sub", id)
}

// subChoiceTouched: the subtitle shown is the user's own from here on.
func subChoiceTouched() {
	subChoices.Lock()
	subChoices.over = true
	subChoices.Unlock()
}

// subChoiceKeep remembers track id (0: none) as picked by the user.
func (a *AppAPI) subChoiceKeep(id int) {
	s := a.mpv.Snapshot()
	c := &subChoices
	c.Lock()
	c.over = true
	keys, film, path := c.keys, c.name, c.path
	c.Unlock()
	if len(keys) == 0 || s.Path != path {
		return
	}
	w := subChoice{Off: id <= 0, At: time.Now().Unix()}
	if !w.Off {
		i := slices.IndexFunc(s.Tracks, func(t mpv.TrackInfo) bool { return t.Type == "sub" && t.ID == id })
		if i < 0 || s.Tracks[i].Made != "" {
			return
		}
		t := s.Tracks[i]
		w.External, w.Lang, w.Title, w.Codec, w.Forced = t.External, t.Lang, subTitleOf(t, film), t.Codec, t.Forced
	}
	c.Lock()
	defer c.Unlock()
	m := a.readSubChoices()
	m[keys[0]] = w
	a.writeSubChoices(m)
}

// subChoiceForget: another subtitle was got for the film, which is shown.
func (a *AppAPI) subChoiceForget(f OnlineSubFilm) {
	keys := []string{fileSubKey(filepath.ToSlash(f.Path))}
	c := &subChoices
	c.Lock()
	defer c.Unlock()
	if f.ItemID != "" {
		item := "item|" + f.ServerID + "|" + f.ItemID
		keys = append(keys, item)
		if show := c.series[item]; show != "" {
			keys = append(keys, "show|"+f.ServerID+"|"+show)
		}
	}
	m := a.readSubChoices()
	n := len(m)
	for _, k := range keys {
		delete(m, k)
	}
	if len(m) != n {
		a.writeSubChoices(m)
	}
}
