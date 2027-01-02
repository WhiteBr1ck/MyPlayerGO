package service

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"log"
	"maps"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/bangumi"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// A show of 日历 opened: its texts, its episodes, and from where each can be
// played. Every part is asked for on its own; the page gets what there is
// after a moment, and the rest as it comes.

type CalendarEpisode struct {
	Ep         int     `json:"ep"`
	Title      string  `json:"title"`
	Air        string  `json:"air,omitempty"` // "2026-10-05"
	StillURL   string  `json:"stillUrl,omitempty"`
	Overview   string  `json:"overview,omitempty"`
	RuntimeMin int     `json:"runtimeMin,omitempty"`
	Seen       bool    `json:"seen"`
	Progress   float64 `json:"progress"` // 0 to 1; 0 when seen
}

// CalendarSource is a place a show can be played from.
type CalendarSource struct {
	Key      string                `json:"key"`
	Kind     string                `json:"kind"` // local share server
	Name     string                `json:"name"`
	Protocol string                `json:"protocol"`
	ServerID string                `json:"serverId"`
	SeriesID string                `json:"seriesId,omitempty"`
	Episodes map[int]vfs.MediaItem `json:"episodes"`
	PlayedAt int64                 `json:"playedAt"`
}

type CalendarShow struct {
	CalendarItem
	Art        CalendarArt       `json:"art"`
	PosterURL  string            `json:"posterUrl,omitempty"`
	Airs       string            `json:"airs,omitempty"` // the day it began, "2026-10-05"
	Cast       []MetaPerson      `json:"cast"`
	Episodes   []CalendarEpisode `json:"episodes"`
	Sources    []CalendarSource  `json:"sources"`
	Looking    bool              `json:"looking"` // more is to come
	BangumiURL string            `json:"bangumiUrl"`
	TmdbURL    string            `json:"tmdbUrl,omitempty"`
}

// CalendarShowEvent brings what came after CalendarShow answered.
var CalendarShowEvent = mygo.NewEvent[CalendarShow]("myplayergo:calendar-show")

const (
	calServersFor = 12 * time.Hour
	calServersNew = 10 * time.Minute // a show that isn't found is looked for again in an index older than this
	calServersTry = 30 * time.Minute // after a failure
	calListFor    = 6 * time.Hour
	calMineFor    = 2 * time.Minute
	calFolders    = 12 // of one share looked into for a show
	calChecks     = 20 // of a server's series, whose episodes tell whether a show is there
)

// How long the page waits for the first answer, and all in all; and for the
// servers once the texts are there.
var (
	calShowWait = 2500 * time.Millisecond
	calShowMost = 6 * time.Second
	calShowMore = 300 * time.Millisecond
)

/* ---------- The media servers' series ---------- */

// calAccount is what is kept for an account.
type calAccount struct {
	dir     string
	servers map[string]*calServer
	marks   map[int]calShowMarks
	asking  map[string]*calFlight
	tried   map[string]time.Time
}

type calServer struct {
	Of     string          `json:"of"` // the address and user it is of
	At     int64           `json:"at"` // unix ms
	Series []vfs.SeriesRef `json:"series"`
	// Checked is how many episodes of a show there were when it was looked at.
	Checked map[int]int `json:"checked,omitempty"`

	once  sync.Once
	index map[string][]int // places in Series
}

// calShowMarks is what was watched of a show on the servers when it was
// opened last, and which episodes their items are.
type calShowMarks struct {
	Seen  []int          `json:"seen,omitempty"`
	Items map[string]int `json:"items,omitempty"` // server|item
}

func calServerOf(s store.MountServer) string {
	return strings.Join([]string{s.Protocol, s.Host, strconv.Itoa(s.Port), s.Path, s.Username}, "\n")
}

func (c *calendar) accountLocked() *calAccount {
	dir := filepath.Join(c.a.store.AccountDir(), "calendar")
	if c.acc == nil || c.acc.dir != dir {
		acc := &calAccount{dir: dir, servers: map[string]*calServer{}, marks: map[int]calShowMarks{}, asking: map[string]*calFlight{}, tried: map[string]time.Time{}}
		readJSONFile(filepath.Join(dir, "servers.json"), &acc.servers)
		readJSONFile(filepath.Join(dir, "marks.json"), &acc.marks)
		maps.DeleteFunc(acc.servers, func(_ string, s *calServer) bool { return s == nil })
		if acc.servers == nil {
			acc.servers = map[string]*calServer{}
		}
		if acc.marks == nil {
			acc.marks = map[int]calShowMarks{}
		}
		c.acc, c.served, c.mine = acc, map[int]map[string]calServed{}, map[int]calMine{}
	}
	return c.acc
}

func (c *calendar) account() *calAccount {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.accountLocked()
}

// serverIndex is what is kept of a server's series, however old.
func (c *calendar) serverIndex(srv store.MountServer) *calServer {
	c.mu.Lock()
	defer c.mu.Unlock()
	if s := c.accountLocked().servers[srv.ID]; s != nil && s.Of == calServerOf(srv) {
		return s
	}
	return nil
}

func (c *calendar) saveServers(acc *calAccount) {
	st := c.a.store.Snapshot()
	c.mu.Lock()
	if c.acc == acc {
		maps.DeleteFunc(acc.servers, func(id string, _ *calServer) bool {
			return !slices.ContainsFunc(st.Servers, func(s store.MountServer) bool { return s.ID == id })
		})
	}
	b, err := json.Marshal(acc.servers)
	c.mu.Unlock()
	if err == nil {
		c.save(filepath.Join(acc.dir, "servers.json"), json.RawMessage(b))
	}
}

func calServers(st store.State) (out []store.MountServer) {
	for _, s := range st.Servers {
		if isMediaServer(s) && !s.NeedsLogin {
			out = append(out, s)
		}
	}
	return out
}

// askServers reads the series of the servers whose index is old, in the
// background.
func (c *calendar) askServers(force bool) {
	for _, srv := range calServers(c.a.store.Snapshot()) {
		s := c.serverIndex(srv)
		old := calServersFor
		if force {
			old = calAgain
		}
		if s != nil && c.now().Sub(time.UnixMilli(s.At)) < old {
			continue
		}
		c.mu.Lock()
		again := force || c.now().Sub(c.accountLocked().tried[srv.ID]) > calServersTry
		c.mu.Unlock()
		if again {
			c.askServer(srv)
		}
	}
}

// askServer reads a server's series; those who come meanwhile share the
// answer.
func (c *calendar) askServer(srv store.MountServer) *calFlight {
	c.mu.Lock()
	defer c.mu.Unlock()
	acc := c.accountLocked()
	if f := acc.asking[srv.ID]; f != nil {
		return f
	}
	f := &calFlight{done: make(chan struct{})}
	acc.asking[srv.ID], acc.tried[srv.ID] = f, c.now()
	c.work.Go(func() {
		list, err := vfs.MediaServerSeriesIndex(srv)
		s := &calServer{Of: calServerOf(srv), At: c.ms(), Series: list}
		c.mu.Lock()
		if err == nil {
			acc.servers[srv.ID] = s
		}
		delete(acc.asking, srv.ID)
		c.mu.Unlock()
		f.ok = err == nil
		close(f.done)
		if err != nil {
			log.Printf("calendar: a server's series: %v", err)
			return
		}
		c.saveServers(acc)
		c.tell()
		c.checkServer(acc, srv, s)
	})
	return f
}

// calPart is a series, or a part of one, that is a subject.
type calPart struct {
	series   vfs.SeriesRef
	season   int
	seasonID string
	tmdb     int  // its numbers are TMDB's of this show; 0: the subject's own
	sure     bool // that something of it is there
}

func titleYear(title string, year int) string {
	return scrape.TitleKey(title) + "|" + strconv.Itoa(year)
}

func (s *calServer) find(k string) []int {
	s.once.Do(func() {
		s.index = map[string][]int{}
		for i, r := range s.Series {
			add := func(k string) {
				if l := s.index[k]; len(l) == 0 || l[len(l)-1] != i {
					s.index[k] = append(l, i)
				}
			}
			if r.TMDB > 0 {
				add("tmdb" + strconv.Itoa(r.TMDB))
			}
			if r.Bangumi > 0 {
				add("bangumi" + strconv.Itoa(r.Bangumi))
			}
			for _, se := range r.Seasons {
				if se.Bangumi > 0 {
					add("bangumi" + strconv.Itoa(se.Bangumi))
				}
			}
			for _, t := range []string{r.Name, r.Original} {
				if r.Year > 0 && scrape.TitleKey(t) != "" {
					add("title" + titleYear(t, r.Year))
				}
			}
		}
	})
	return s.index[k]
}

// cut is the season of a series a subject begins in.
func cut(s vfs.SeriesRef, r bangumi.Ref) (calPart, bool) {
	p := calPart{series: s, season: r.Season, tmdb: r.ID, sure: r.Season == 1 && r.Episode == 1}
	if s.Seasons == nil {
		return p, true
	}
	i := slices.IndexFunc(s.Seasons, func(x vfs.SeasonRef) bool { return x.N == r.Season })
	if i < 0 {
		return p, false
	}
	p.seasonID, p.sure = s.Seasons[i].ID, r.Episode == 1
	return p, true
}

// whole is a series that is a subject of its own: its first season, or the
// only one it has.
func whole(s vfs.SeriesRef) (calPart, bool) {
	p := calPart{series: s, season: 1, sure: true}
	if s.Seasons == nil {
		return p, true
	}
	proper := slices.DeleteFunc(slices.Clone(s.Seasons), func(x vfs.SeasonRef) bool { return x.N == 0 })
	i := slices.IndexFunc(proper, func(x vfs.SeasonRef) bool { return x.N == 1 })
	if i < 0 && len(proper) == 1 {
		i = 0
	}
	if i < 0 {
		return p, false
	}
	p.season, p.seasonID = proper[i].N, proper[i].ID
	return p, true
}

// parts are the series of a server that are a show: by TMDB's ID and the
// table, by Bangumi's, else by title and year, where an ID is missing.
func (c *calendar) parts(s *calServer, tb *bangumi.Table, show bangumi.Show) (out []calPart) {
	had := map[string]bool{}
	add := func(p calPart, ok bool) {
		if ok && !had[p.series.ID] {
			had[p.series.ID] = true
			out = append(out, p)
		}
	}
	ref, known := tb.Of(show.ID)
	known = known && !ref.Film
	if known {
		for _, i := range s.find("tmdb" + strconv.Itoa(ref.ID)) {
			add(cut(s.Series[i], ref))
		}
	}
	for _, i := range s.find("bangumi" + strconv.Itoa(show.ID)) {
		r := s.Series[i]
		if j := slices.IndexFunc(r.Seasons, func(x vfs.SeasonRef) bool { return x.Bangumi == show.ID }); j >= 0 {
			add(calPart{series: r, season: r.Seasons[j].N, seasonID: r.Seasons[j].ID, sure: true}, true)
		} else {
			add(whole(r)) // a show's Bangumi ID is its first season's
		}
	}
	byTitle := func(year int, f func(r vfs.SeriesRef) (calPart, bool), titles ...string) {
		for _, t := range titles {
			if year == 0 || scrape.TitleKey(t) == "" {
				continue
			}
			for _, i := range s.find("title" + titleYear(t, year)) {
				if r := s.Series[i]; r.TMDB == 0 && r.Bangumi == 0 || !known && r.Bangumi == 0 {
					add(f(r))
				}
			}
		}
	}
	// As TMDB calls the show: servers that tell no IDs have its titles too.
	if known {
		if m, ok := c.a.meta().sc.Known("tmdb", "tv", ref.ID); ok {
			byTitle(m.Year, func(r vfs.SeriesRef) (calPart, bool) { return cut(r, ref) }, m.Title, m.OriginalTitle)
		}
	}
	year := 0
	if len(show.Date) >= 4 {
		year, _ = strconv.Atoi(show.Date[:4])
	}
	byTitle(year, whole, show.Name, show.NameCN)
	return out
}

// number is an episode's in the subject.
func (p calPart) number(tb *bangumi.Table, subject int, e vfs.MSItem) (calRef, bool) {
	if e.Missing || e.Media == nil || e.Index <= 0 {
		return calRef{}, false
	}
	if p.tmdb > 0 {
		s, n := tb.Show(p.tmdb, e.ParentIndex, e.Index)
		return calRef{n: n}, s == subject
	}
	return calRef{n: e.Index, loose: true}, e.ParentIndex == p.season
}

// onServers says which shows the servers have, by what is kept of them.
func (c *calendar) onServers(st store.State, shows []bangumi.Show) map[int]bool {
	out := map[int]bool{}
	tb := c.a.bgm().tables.Get()
	for _, srv := range st.Servers {
		if !isMediaServer(srv) {
			continue
		}
		s := c.serverIndex(srv)
		if s == nil {
			continue
		}
		c.mu.Lock()
		checked := maps.Clone(s.Checked)
		c.mu.Unlock()
		for _, show := range shows {
			if n, ok := checked[show.ID]; ok {
				out[show.ID] = out[show.ID] || n > 0
			} else if !out[show.ID] {
				out[show.ID] = slices.ContainsFunc(c.parts(s, tb, show), func(p calPart) bool { return p.sure })
			}
		}
	}
	return out
}

func (c *calendar) checkServers() {
	acc := c.account()
	for _, srv := range calServers(c.a.store.Snapshot()) {
		if s := c.serverIndex(srv); s != nil {
			c.work.Go(func() { c.checkServer(acc, srv, s) })
		}
	}
}

// checkServer reads the episodes of the week's shows for which the series'
// list doesn't tell whether they are there: a second half may not have come.
func (c *calendar) checkServer(acc *calAccount, srv store.MountServer, s *calServer) {
	tb := c.a.bgm().tables.Get()
	n := 0
	for _, show := range c.kept().Shows {
		c.mu.Lock()
		_, done := s.Checked[show.ID]
		c.mu.Unlock()
		if done || n == calChecks {
			continue
		}
		parts := c.parts(s, tb, show)
		if len(parts) == 0 || slices.ContainsFunc(parts, func(p calPart) bool { return p.sure }) {
			continue
		}
		n++
		if got, err := c.episodes(srv, tb, show.ID, parts); err == nil {
			c.noteChecked(s, show.ID, len(got.eps))
		}
	}
	if n > 0 {
		c.saveServers(acc)
		c.tell()
	}
}

func (c *calendar) noteChecked(s *calServer, id, n int) (changed bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if was, ok := s.Checked[id]; ok && was == n {
		return false
	}
	if s.Checked == nil {
		s.Checked = map[int]int{}
	}
	s.Checked[id] = n
	return true
}

// calServed is what a server has of a show.
type calServed struct {
	series string
	eps    []calServedEp
}

type calServedEp struct {
	ref  calRef
	item vfs.MSItem
}

// episodes reads those of a show. The series with the most is the one whose
// page is opened.
func (c *calendar) episodes(srv store.MountServer, tb *bangumi.Table, id int, parts []calPart) (out calServed, err error) {
	most := 0
	for _, p := range parts {
		list, e := vfs.MediaServerEpisodes(srv, c.a.gateway.BaseURL, p.series.ID, p.seasonID)
		if e != nil {
			err = e
			continue
		}
		n := 0
		for _, it := range list {
			if r, ok := p.number(tb, id, it); ok {
				out.eps = append(out.eps, calServedEp{r, it})
				n++
			}
		}
		if n > most {
			most, out.series = n, p.series.ID
		}
	}
	if len(out.eps) > 0 {
		err = nil
	}
	return out, err
}

// seenOnServers adds the episodes of a show watched on the servers.
func (c *calendar) seenOnServers(id int, m calMarks, seen map[int]bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	k := c.accountLocked().marks[id]
	for _, n := range k.Seen {
		seen[n] = true
	}
	for it, n := range k.Items {
		if m.items[it].Finished() {
			seen[n] = true
		}
	}
}

/* ---------- Watched at Bangumi ---------- */

type calMine struct {
	at   time.Time
	seen map[int]bool
}

// askCollection reads the user's collection if a sync hasn't since it is
// kept.
func (c *calendar) askCollection() {
	dir := c.a.bgmDir()
	if _, ok := readBgm(dir); !ok {
		return
	}
	if _, err := os.Stat(filepath.Join(dir, "collection.json")); err == nil {
		return
	}
	acc := c.account()
	c.mu.Lock()
	again := c.now().Sub(acc.tried["bangumi"]) > calServersTry
	if again {
		acc.tried["bangumi"] = c.now()
	}
	c.mu.Unlock()
	if again {
		c.work.Go(func() { c.a.bgmSync(false) })
	}
}

// episodeList reads a show's episodes at Bangumi, with the user's marks when
// it is in their collection.
func (c *calendar) episodeList(ctx context.Context, id int) {
	defer c.one(id)()
	b := c.a.bgm()
	dir := c.a.bgmDir()
	t := c.text(id)
	fresh := t.EpsAt > 0 && c.ms()-t.EpsAt < calListFor.Milliseconds()
	if acc, ok := readBgm(dir); ok && b.collection(dir)[id].Kind != 0 {
		c.mu.Lock()
		c.accountLocked()
		known := c.now().Sub(c.mine[id].at) < calMineFor
		c.mu.Unlock()
		if known && fresh {
			return
		}
		// With the token, so to Bangumi itself and no mirror.
		if list, err := b.cl.EpisodeTexts(ctx, acc.Token, id, true); err == nil {
			mine := calMine{at: c.now(), seen: map[int]bool{}}
			for i, e := range list {
				if e.Seen {
					mine.seen[epNumber(e, i)] = true
				}
			}
			c.mu.Lock()
			if filepath.Dir(dir) == filepath.Dir(c.accountLocked().dir) {
				c.mine[id] = mine
			}
			c.mu.Unlock()
			c.keepText(id, func(t *calText) { t.Eps, t.EpsAt = list, c.ms() })
			return
		}
	}
	if !fresh {
		c.askList(ctx, id)
	}
}

// readList reads the days of a show's episodes for the week.
func (c *calendar) readList(ctx context.Context, id int) {
	defer c.one(id)()
	c.askList(ctx, id)
}

func (c *calendar) askList(ctx context.Context, id int) {
	var list []bangumi.EpisodeText
	err := c.ask(func(cl *bangumi.Client) (err error) {
		list, err = cl.EpisodeTexts(ctx, "", id, false)
		return err
	})
	if err != nil {
		log.Printf("calendar: episodes of %d: %v", id, err)
		return
	}
	c.keepText(id, func(t *calText) { t.Eps, t.EpsAt = list, c.ms() })
}

/* ---------- Opening a show ---------- */

// calShow is a show being opened: what came so far.
type calShow struct {
	c    *calendar
	id   int
	st   store.State
	acc  *calAccount
	done chan struct{} // all came, or the time is up

	texts chan struct{} // closed when Bangumi's text came
	names chan struct{} // closed when TMDB's details came
	arted chan struct{} // closed when the big picture is there

	telling sync.Mutex // one at a time: the last told is the newest

	mu     sync.Mutex
	left   int
	over   bool
	told   bool
	last   []byte
	art    CalendarArt
	poster string
	cast   []MetaPerson
	season []scrape.SeasonEpisode
	files  []calFile
	lib    map[string]vfs.MediaItem
	sizes  map[string]int64
	served map[string]calServed
}

// CalendarShow opens a show. It answers with what there is after a moment;
// while Looking, myplayergo:calendar-show brings the rest.
func (a *AppAPI) CalendarShow(id int) (CalendarShow, error) {
	j := a.calendar().show(id)
	most := time.After(calShowWait)
	wait := func(c <-chan struct{}) {
		select {
		case <-c:
		case <-j.done:
		case <-most:
			most = time.After(0)
		}
	}
	// The texts and the picture, and a server that is quick.
	wait(j.texts)
	wait(j.arted)
	select {
	case <-j.done:
	case <-most:
	case <-time.After(calShowMore):
	}
	j.set(func() { j.told = true })
	s, ok := j.view()
	if !ok { // none of this week's: Bangumi has to tell what it is
		select {
		case <-j.texts:
		case <-j.done:
		}
		if s, ok = j.view(); !ok {
			return CalendarShow{}, i18n.Error("svc.err.bangumiReach")
		}
	}
	b, _ := json.Marshal(s)
	j.set(func() { j.last = b })
	// What came while this was put together.
	time.AfterFunc(calLater, j.tell)
	return s, nil
}

func (c *calendar) show(id int) *calShow {
	st := c.a.store.Snapshot()
	c.kept()
	files := c.filesOf(st, map[int]bool{id: true}, nil)[id]
	c.mu.Lock()
	defer c.mu.Unlock()
	acc := c.accountLocked()
	c.opened = true
	if j := c.shows[id]; j != nil && j.acc == acc {
		return j
	}
	j := &calShow{c: c, id: id, st: st, acc: acc, done: make(chan struct{}), texts: make(chan struct{}), names: make(chan struct{}), arted: make(chan struct{}),
		art: CalendarArt{ID: id, Genres: []string{}}, files: files, lib: map[string]vfs.MediaItem{}, sizes: map[string]int64{}, served: map[string]calServed{}}
	maps.Copy(j.served, c.served[id])
	c.shows[id] = j
	var parts []func()
	parts = append(parts, j.readTexts, j.readDetails, j.readSeason)
	if len(files) > 0 {
		parts = append(parts, j.readLibrary)
	}
	for _, srv := range calServers(st) {
		parts = append(parts, func() { j.readServer(srv) })
	}
	j.left = len(parts)
	for _, f := range parts {
		c.work.Go(func() {
			f()
			j.came()
		})
	}
	time.AfterFunc(calShowMost, func() {
		j.mu.Lock()
		was := j.over
		j.over = true
		j.mu.Unlock()
		if !was {
			close(j.done)
			j.tell()
		}
	})
	return j
}

// came tells that a part is there; the last one ends it.
func (j *calShow) came() {
	j.mu.Lock()
	j.left--
	all := j.left == 0
	if all && !j.over {
		j.over = true
		close(j.done)
	}
	j.mu.Unlock()
	if all {
		j.c.mu.Lock()
		if j.c.shows[j.id] == j {
			delete(j.c.shows, j.id)
		}
		j.c.mu.Unlock()
		j.note()
	}
	j.tell()
}

// tell brings the page what is new since its last answer.
func (j *calShow) tell() {
	j.telling.Lock()
	defer j.telling.Unlock()
	j.mu.Lock()
	told := j.told && !j.c.quiet.Load()
	j.mu.Unlock()
	if !told {
		return
	}
	s, ok := j.view()
	b, _ := json.Marshal(s)
	j.mu.Lock()
	same := bytes.Equal(b, j.last)
	j.last = b
	j.mu.Unlock()
	if ok && !same {
		CalendarShowEvent.Broadcast(s)
	}
}

func (j *calShow) set(f func()) {
	j.mu.Lock()
	f()
	j.mu.Unlock()
}

// of is the show in the week, or as Bangumi's page has it.
func (j *calShow) of() (bangumi.Show, bool) {
	for _, s := range j.c.kept().Shows {
		if s.ID == j.id {
			return s, true
		}
	}
	t := j.c.text(j.id)
	if t.SubjectAt == 0 {
		return bangumi.Show{ID: j.id}, false
	}
	x := t.Subject
	s := bangumi.Show{ID: j.id, Name: x.Original, NameCN: x.Title, Date: x.Date, Score: x.Score, Eps: x.Eps, Cover: x.Cover}
	if d, err := time.Parse(time.DateOnly, x.Date); err == nil {
		s.Weekday = (int(d.Weekday())+6)%7 + 1
	}
	return s, true
}

func (j *calShow) readTexts() {
	defer close(j.texts)
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	if _, err := j.c.subject(ctx, j.id); err != nil {
		log.Printf("calendar: %d: %v", j.id, err)
	}
	j.c.episodeList(ctx, j.id)
}

func (j *calShow) readDetails() {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	m, _ := j.c.details(ctx, j.id)
	close(j.names)
	art := j.c.artOf(ctx, j.id, m)
	ms := j.c.a.meta()
	poster := ""
	// A later season has a poster of its own, which Bangumi's cover is.
	if r, ok := j.c.a.bgm().tables.Get().Of(j.id); ok && (r.Film || r.Season == 1 && r.Episode == 1) {
		poster = ms.img(j.c.a, m.Poster)
	}
	j.set(func() { j.art, j.poster = art, poster })
	close(j.arted)
	j.tell()
	if len(m.Cast) == 0 {
		if b, err := ms.sc.Fetch(ctx, "bangumi", "tv", j.id, 0, 0); err == nil {
			m.Cast = b.Cast
		}
	}
	cast := ms.view(j.c.a, "", scrape.Meta{Cast: m.Cast}).Cast
	j.set(func() { j.cast = cast })
}

func (j *calShow) readSeason() {
	r, ok := j.c.a.bgm().tables.Get().Of(j.id)
	sc := j.c.a.meta().sc
	if !ok || r.Film || !sc.Uses("tmdb") {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	l, err := sc.SeasonEpisodes(ctx, r.ID, r.Season)
	if err != nil {
		log.Printf("calendar: season of %d: %v", j.id, err)
		return
	}
	j.set(func() { j.season = l })
}

// readLibrary takes the files as the library has them, and looks for those
// it doesn't: they may be gone.
func (j *calShow) readLibrary() {
	want := map[string]bool{}
	for _, f := range j.files {
		want[f.server+"|"+f.path] = true
	}
	lib := j.c.a.localLibraryMediaByPath(want)
	for _, m := range j.c.a.GetCachedLibrary() {
		if k := m.ServerID + "|" + m.Path; want[k] {
			if _, exists := lib[k]; !exists {
				lib[k] = m
			}
		}
	}
	j.set(func() { j.lib = lib })
	j.tell()
	var wg sync.WaitGroup
	byServer := map[string][]calFile{}
	for _, f := range j.files {
		_, in := lib[f.server+"|"+f.path]
		if onThisPC(f.path) || !in {
			byServer[f.server] = append(byServer[f.server], f)
		}
	}
	for id, files := range byServer {
		wg.Go(func() { j.lookFor(id, files) })
	}
	wg.Wait()
}

func (j *calShow) lookFor(server string, files []calFile) {
	found, sizes := map[string]bool{}, map[string]int64{}
	srv, _ := j.c.a.serverByID(server)
	folders := map[string]map[string]int64{} // the sizes of what they hold; nil: not known
	for _, f := range files {
		if onThisPC(f.path) {
			fi, err := os.Stat(f.path)
			if err == nil && !fi.IsDir() {
				sizes[f.key] = fi.Size()
			}
			// A share that is off says "not found" too: its folder tells.
			if up, no := os.Stat(filepath.Dir(f.path)); err == nil || onDisk(f.path) || no == nil && up.IsDir() {
				found[f.key] = !os.IsNotExist(err)
			}
			continue
		}
		if !sideSubsProtocol(srv) {
			continue
		}
		dir, name := vfs.ParentAddress(f.path)
		if _, asked := folders[dir]; !asked && len(folders) < calFolders {
			list, err := vfs.ListRemote(srv, dir)
			switch {
			case err == nil:
				folders[dir] = map[string]int64{}
				for _, e := range list {
					folders[dir][e.Rel] = e.Size
				}
			case vfs.IsNotFound(err):
				folders[dir] = map[string]int64{}
			default:
				folders[dir] = nil
			}
		}
		if in := folders[dir]; in != nil {
			n, there := in[name]
			found[f.key], sizes[f.key] = there, n
		}
	}
	if j.c.noteFiles(found) {
		j.c.a.calendarChanged()
	}
	j.set(func() {
		j.files = slices.DeleteFunc(slices.Clone(j.files), func(f calFile) bool { there, known := found[f.key]; return known && !there })
		maps.Copy(j.sizes, sizes)
	})
	j.tell()
}

// readServer finds the show on a media server and reads its episodes.
func (j *calShow) readServer(srv store.MountServer) {
	c := j.c
	ask := func() *calServer {
		<-c.askServer(srv).done
		return c.serverIndex(srv)
	}
	s := c.serverIndex(srv)
	if s == nil {
		if s = ask(); s == nil {
			return
		}
	}
	show, ok := j.of()
	if !ok {
		<-j.texts
		if show, ok = j.of(); !ok {
			return
		}
	}
	tb := c.a.bgm().tables.Get()
	parts := c.parts(s, tb, show)
	if len(parts) == 0 {
		<-j.names // it may be known by TMDB's title
		parts = c.parts(s, tb, show)
	}
	if len(parts) == 0 && c.now().Sub(time.UnixMilli(s.At)) > calServersNew {
		if s = ask(); s == nil {
			return
		}
		parts = c.parts(s, tb, show)
	}
	got, err := c.episodes(srv, tb, j.id, parts)
	if err != nil {
		log.Printf("calendar: a server's episodes: %v", err)
		return // what it had before stays
	}
	j.set(func() { j.served[srv.ID] = got })
	c.mu.Lock()
	if c.acc == j.acc {
		if len(c.served) > 40 {
			clear(c.served)
		}
		if c.served[j.id] == nil {
			c.served[j.id] = map[string]calServed{}
		}
		c.served[j.id][srv.ID] = got
	}
	c.mu.Unlock()
	if len(parts) > 0 && c.noteChecked(s, j.id, len(got.eps)) {
		c.saveServers(j.acc)
		c.a.calendarChanged()
	}
}

// note keeps what was watched on the servers for the calendar.
func (j *calShow) note() {
	c := j.c
	list := c.text(j.id).Eps
	m := calShowMarks{Items: map[string]int{}}
	seen := map[int]bool{}
	j.mu.Lock()
	for server, s := range j.served {
		for _, e := range s.eps {
			n := e.ref.find(list)
			m.Items[server+"|"+e.item.ID] = n
			if e.item.Played {
				seen[n] = true
			}
		}
	}
	j.mu.Unlock()
	m.Seen = slices.Sorted(maps.Keys(seen))
	c.mu.Lock()
	was, had := j.acc.marks[j.id]
	if c.acc != j.acc || !had && len(m.Items) == 0 || had && slices.Equal(was.Seen, m.Seen) && maps.Equal(was.Items, m.Items) {
		c.mu.Unlock()
		return
	}
	j.acc.marks[j.id] = m
	b, err := json.Marshal(j.acc.marks)
	c.mu.Unlock()
	if err == nil {
		c.save(filepath.Join(j.acc.dir, "marks.json"), json.RawMessage(b))
	}
	c.a.calendarChanged()
}

/* ---------- Putting it together ---------- */

// reNumberOnly is a title that says no more than the number: "第 3 集".
var reNumberOnly = regexp.MustCompile(`^(?:第\s*\d+\s*[集話话回]|(?i:episode)\s*\d+|\d+)$`)

func (j *calShow) view() (CalendarShow, bool) {
	show, ok := j.of()
	if !ok {
		return CalendarShow{}, false
	}
	c, a := j.c, j.c.a
	st := a.store.Snapshot() // what was watched may have changed
	marks := newCalMarks(st)
	b := a.bgm()
	dir := a.bgmDir()
	j.mu.Lock()
	defer j.mu.Unlock()
	k := calKnown{tb: b.tables.Get(), files: map[int][]calFile{j.id: j.files}, marks: marks}
	if _, signed := readBgm(dir); signed {
		k.col, k.seen = b.collection(dir), b.seen(dir)
	}
	it, _ := c.item(show, k)
	text := c.text(j.id)
	cast := j.cast
	if cast == nil {
		cast = []MetaPerson{}
	}
	out := CalendarShow{CalendarItem: it, Art: j.art, PosterURL: j.poster, Airs: show.Date, Cast: cast, Sources: []CalendarSource{},
		Looking: !j.over, BangumiURL: fmt.Sprintf("https://bgm.tv/subject/%d", j.id)}
	if out.PosterURL == "" {
		out.PosterURL = it.CoverURL
	}
	if air, ok := k.tb.Air(j.id); ok {
		out.Airs = air.Begin.In(c.loc()).Format(time.DateOnly)
	}
	ref, hasRef := k.tb.Of(j.id)
	switch {
	case hasRef && ref.Film:
		out.TmdbURL = fmt.Sprintf("https://www.themoviedb.org/movie/%d", ref.ID)
	case hasRef:
		out.TmdbURL = fmt.Sprintf("https://www.themoviedb.org/tv/%d", ref.ID)
		if ref.Season > 1 {
			out.TmdbURL += fmt.Sprintf("/season/%d", ref.Season)
		}
	}

	// The episodes: Bangumi's, with what TMDB has of them.
	eps := map[int]*CalendarEpisode{}
	own := map[int]bool{} // titled in the user's language
	most := 0
	chinese := strings.HasPrefix(metaLanguage(st.Settings), "zh")
	japanese := strings.HasPrefix(metaLanguage(st.Settings), "ja")
	for i, e := range text.Eps {
		n := epNumber(e, i)
		ep := &CalendarEpisode{Ep: n, Title: e.Name, Air: e.Air, RuntimeMin: (e.Seconds + 30) / 60, Overview: scrape.EpisodeText(e.Desc)}
		if chinese && e.NameCN != "" {
			ep.Title = e.NameCN
		}
		own[n] = ep.Title != "" && (chinese && e.NameCN != "" || japanese)
		eps[n], most = ep, max(most, n)
	}
	for _, e := range j.season {
		s, n := k.tb.Show(ref.ID, ref.Season, e.N)
		if s != j.id || most > 0 && eps[n] == nil || most == 0 && it.Eps > 0 && n > it.Eps {
			continue
		}
		ep := eps[n]
		if ep == nil {
			ep = &CalendarEpisode{Ep: n, Air: e.Air}
			eps[n] = ep
		}
		if e.Title != "" && !own[n] && !reNumberOnly.MatchString(strings.TrimSpace(e.Title)) {
			ep.Title = e.Title
		}
		if e.Overview != "" {
			ep.Overview = e.Overview
		}
		if e.RuntimeMin > 0 {
			ep.RuntimeMin = e.RuntimeMin
		}
		if e.Still != "" {
			ep.StillURL = a.gateway.BaseURL + "/meta/still/w780/" + e.Still
		}
	}
	// at is the episode something is of; nil beyond the last.
	at := func(r calRef) *CalendarEpisode {
		n := r.find(text.Eps)
		if ep := eps[n]; ep != nil || n < 1 || most > 0 || it.Eps > 0 && n > it.Eps {
			return ep
		}
		eps[n] = &CalendarEpisode{Ep: n}
		return eps[n]
	}

	// Where each was left, by whatever was played last.
	type place struct {
		at   int64
		part float64
	}
	left := map[int]place{}
	leave := func(n int, h store.HistoryEntry, part float64) {
		p := place{h.PlayedAt, part}
		if h.PlayedAt > 0 {
			p.part = 0
			if h.DurationSec > 0 {
				p.part = min(1, h.PositionSec/h.DurationSec)
			}
		}
		if was, ok := left[n]; !ok || p.at > was.at || p.at == was.at && p.part > was.part {
			left[n] = p
		}
	}

	// The sources.
	type choice struct {
		item   vfs.MediaItem
		played int64
		known  bool
	}
	better := func(x, y choice) bool {
		switch {
		case x.played != y.played:
			return x.played > y.played
		case x.known != y.known:
			return x.known
		}
		return x.item.SizeBytes > y.item.SizeBytes
	}
	add := func(s CalendarSource, pick map[int]choice) {
		if s.Key == "" {
			s.Key = s.ServerID
		}
		s.Episodes = map[int]vfs.MediaItem{}
		for n, x := range pick {
			s.Episodes[n] = x.item
			s.PlayedAt = max(s.PlayedAt, x.played)
		}
		if len(pick) > 0 {
			out.Sources = append(out.Sources, s)
		}
	}
	picks := map[string]map[int]choice{}
	libPicks := map[string]map[int]choice{}
	for _, f := range j.files {
		ep := at(f.ref)
		if ep == nil {
			continue
		}
		h := marks.files[calFileID(f.path)]
		ep.Seen = ep.Seen || marks.seenFile(f.path)
		if h.PlayedAt > 0 {
			leave(ep.Ep, h, 0)
		}
		item, known := j.lib[f.server+"|"+f.path]
		if !known {
			item = a.fileItem(st, f, j.sizes[f.key])
		}
		x := choice{item, h.PlayedAt, known}
		if f.server == "local" {
			if owner, ok := a.libraryForLocalPath(f.path); ok {
				if libPicks[owner.ID] == nil {
					libPicks[owner.ID] = map[int]choice{}
				}
				if was, ok := libPicks[owner.ID][ep.Ep]; !ok || better(x, was) {
					libPicks[owner.ID][ep.Ep] = x
				}
				continue
			}
		}
		if picks[f.server] == nil {
			picks[f.server] = map[int]choice{}
		}
		if was, ok := picks[f.server][ep.Ep]; !ok || better(x, was) {
			picks[f.server][ep.Ep] = x
		}
	}
	for _, lib := range st.Libraries {
		if pick := libPicks[lib.ID]; len(pick) > 0 {
			add(CalendarSource{Key: "lib:" + lib.ID, Kind: "local", Name: lib.Name, Protocol: "本地", ServerID: "local"}, pick)
		}
	}
	add(CalendarSource{Kind: "local", Name: i18n.T("calendar.thisPC"), Protocol: "本地", ServerID: "local"}, picks["local"])
	for _, srv := range st.Servers {
		s := CalendarSource{Kind: "share", Name: srv.Name, Protocol: srv.Protocol, ServerID: srv.ID}
		if !isMediaServer(srv) {
			if srv.Protocol == "本地" {
				s.Kind = "local"
			}
			add(s, picks[srv.ID])
			continue
		}
		got := j.served[srv.ID]
		s.Kind, s.SeriesID = "server", got.series
		pick := map[int]choice{}
		for _, e := range got.eps {
			ep := at(e.ref)
			if ep == nil {
				continue
			}
			h := marks.items[srv.ID+"|"+e.item.ID]
			ep.Seen = ep.Seen || e.item.Played || h.Finished()
			leave(ep.Ep, h, e.item.Media.Progress)
			x := choice{*e.item.Media, h.PlayedAt, true}
			if was, ok := pick[ep.Ep]; !ok || better(x, was) {
				pick[ep.Ep] = x
			}
		}
		add(s, pick)
	}
	rank := map[string]int{"local": 0, "share": 1, "server": 2}
	slices.SortStableFunc(out.Sources, func(x, y CalendarSource) int {
		switch {
		case x.PlayedAt != y.PlayedAt:
			if x.PlayedAt > y.PlayedAt {
				return -1
			}
			return 1
		case len(x.Episodes) != len(y.Episodes):
			return len(y.Episodes) - len(x.Episodes)
		}
		return rank[x.Kind] - rank[y.Kind]
	})
	out.Have = len(out.Sources) > 0

	// Bangumi's marks, those taken back here left out.
	c.mu.Lock()
	mine := c.mine[j.id].seen
	c.mu.Unlock()
	there := k.seen.Subjects[j.id]
	out.Episodes = []CalendarEpisode{}
	seen := 0
	for _, n := range slices.Sorted(maps.Keys(eps)) {
		ep := eps[n]
		if k.col != nil && !k.seen.Not[bgmRef{Subject: j.id, Ep: n}.key()] {
			ep.Seen = ep.Seen || mine[n] || there.All || k.col[j.id].Kind == bangumi.Done ||
				slices.ContainsFunc(there.Seen, func(e bangumi.Episode) bool { return e.Ep == float64(n) })
		}
		if ep.Seen {
			seen++
		} else {
			ep.Progress = left[n].part
		}
		out.Episodes = append(out.Episodes, *ep)
	}
	out.Seen = max(out.Seen, seen)
	return out, true
}

// fileItem is a file the library doesn't have, as the folder pages would
// give it.
func (a *AppAPI) fileItem(st store.State, f calFile, size int64) vfs.MediaItem {
	var name, stream, shortcut string
	if onThisPC(f.path) {
		name = filepath.Base(f.path)
		for _, sc := range st.Shortcuts {
			if rel, err := filepath.Rel(sc.Path, f.path); f.server == "local" && err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
				shortcut = sc.ID
				break
			}
		}
	} else {
		_, name = vfs.ParentAddress(f.path)
		if srv, ok := a.serverByID(f.server); ok {
			stream, _ = a.fileGatewayURL(srv, f.path)
		}
	}
	disc := !vfs.IsVideoFile(name)
	if disc {
		stream = ""
	}
	return vfs.BuildMediaItemFromPath(f.path, path.Base(name), size, f.server, shortcut, stream, disc)
}
