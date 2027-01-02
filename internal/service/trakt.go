package service

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/trakt"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// Trakt: what plays here is told to the user's Trakt account, and what they
// watched elsewhere is marked as watched here.
//
//	accounts/<id>/trakt/account.json  the sign-in; never synced or exported
//	accounts/<id>/trakt/watched.json  what Trakt has as watched
//	accounts/<id>/trakt/queue/        changes Trakt hasn't taken yet
//
// Only films and episodes with an ID of TMDB, IMDb or TheTVDB are named to
// it. Media servers keep their own marks: Trakt's are laid over files only.

const (
	traktEvery = 30 * time.Minute    // how often Trakt is asked for news
	traktWhole = 7 * 24 * time.Hour  // how often its whole history is read
	traktKeep  = 60 * 24 * time.Hour // how long a change waits for it
)

// TraktState is what the settings page shows.
type TraktState struct {
	User string `json:"user"` // "" while nobody is signed in
	// Lost: the sign-in no longer holds; the user has to sign in again.
	Lost    bool   `json:"lost,omitempty"`
	Syncing bool   `json:"syncing,omitempty"`
	Synced  int64  `json:"synced,omitempty"` // unix ms
	Error   string `json:"error,omitempty"`
	Servers bool   `json:"servers"` // what plays from media servers is told too
	// While signing in: the code to enter at URL.
	Code string `json:"code,omitempty"`
	URL  string `json:"url,omitempty"`
}

// TraktEvent tells the pages the state.
var TraktEvent = mygo.NewEvent[TraktState]("myplayergo:trakt")

type traktAccount struct {
	User   string      `json:"user"`
	Token  trakt.Token `json:"token"`
	Lost   bool        `json:"lost,omitempty"`
	Synced int64       `json:"synced,omitempty"`
	// NoServers: what plays from media servers isn't told.
	NoServers bool `json:"noServers,omitempty"`
}

// traktWatched is Trakt's history as last read: when each film or episode
// (trakt.Item.Key) was watched last, in unix seconds.
type traktWatched struct {
	Activity string           `json:"activity"`
	Whole    int64            `json:"whole"` // unix s, when all of it was read
	Newest   int64            `json:"newest"`
	Items    map[string]int64 `json:"items"`
}

// traktChange is one waiting in the queue.
type traktChange struct {
	Remove bool          `json:"remove,omitempty"`
	Watch  []trakt.Watch `json:"watch"`
}

// traktSitting is a film playing.
type traktSitting struct {
	mediaInfoSaved bool
	part           *partWatch
	skipReport     bool
	path           string
	req            mpv.PlayRequest
	pos, dur       float64
	paused         bool
	// Known once ready is closed.
	ready chan struct{}
	item  trakt.Item
	dir   string // the account it plays in
}

type traktJob struct {
	sit      *traktSitting
	what     string
	progress float64
	at       time.Time
}

type traktService struct {
	lastPart partResult
	cl       *trakt.Client

	mu      sync.Mutex
	cur     *traktSitting
	over    string // the path whose end was told
	closed  bool   // and its player closed: what mpv still reports is no new start
	jobs    []traktJob
	working bool
	telling bool   // a job is on its way
	busy    int    // syncs under way
	fail    string // why the last one failed
	code    trakt.Code
	signing int        // counts sign-ins, so an old one gives up
	sending trakt.Item // a watched film being told: not the queue's to send

	files sync.Mutex // the account's files, and renewing its token
	round sync.Mutex // one sync at a time
}

var (
	traktOnce sync.Once
	traktSvc  *traktService
	// traktSettle is how long a start or pause waits for the next one.
	traktSettle = 1500 * time.Millisecond
	traktPace   = 1100 * time.Millisecond // Trakt takes one change a second
)

func (a *AppAPI) trakt() *traktService {
	traktOnce.Do(func() {
		cl := &trakt.Client{HTTP: onlineClient(25 * time.Second)}
		if b := os.Getenv("MPG_TRAKT"); b != "" && !buildinfo.IsRelease() {
			cl.API, cl.Auth = b, b // a stand-in, for tests
		}
		traktSvc = &traktService{cl: cl}
	})
	return traktSvc
}

/* ---------- The account's files ---------- */

func (a *AppAPI) traktDir() string { return filepath.Join(a.store.AccountDir(), "trakt") }

func readJSONFile(p string, out any) bool {
	b, err := os.ReadFile(p)
	return err == nil && json.Unmarshal(b, out) == nil
}

func writeJSONFile(p string, v any) error {
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	tmp := p + ".tmp" + strconv.Itoa(os.Getpid())
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	err = os.Rename(tmp, p)
	for i := 0; err != nil && i < 20; i++ { // Windows doesn't replace a file being read
		time.Sleep(10 * time.Millisecond)
		err = os.Rename(tmp, p)
	}
	return err
}

func readTrakt(dir string) (acc traktAccount, ok bool) {
	ok = readJSONFile(filepath.Join(dir, "account.json"), &acc) && acc.Token.Access != ""
	return acc, ok && !acc.Lost
}

func saveTrakt(dir string, acc traktAccount) error {
	return writeJSONFile(filepath.Join(dir, "account.json"), acc)
}

var errTraktLost = errors.New("trakt: signed out there")

// token is a token that still holds, renewed if it is about to end. refused
// is one Trakt just turned down. A renewal works once, and an extra player
// may have made it: the file is read again each time.
func (t *traktService) token(ctx context.Context, dir, refused string) (string, error) {
	t.files.Lock()
	defer t.files.Unlock()
	acc, ok := readTrakt(dir)
	if !ok {
		return "", errTraktLost
	}
	if acc.Token.Access != refused && time.Until(acc.Token.Expires) > time.Hour {
		return acc.Token.Access, nil
	}
	tok, err := t.cl.Renew(ctx, acc.Token.Refresh)
	if err != nil {
		if now, ok := readTrakt(dir); ok && now.Token.Access != acc.Token.Access {
			return now.Token.Access, nil
		}
		if c := trakt.Status(err); c == http.StatusBadRequest || c == http.StatusUnauthorized {
			acc.Lost = true
			_ = saveTrakt(dir, acc)
			return "", errTraktLost
		}
		return "", err
	}
	acc.Token = tok
	return tok.Access, saveTrakt(dir, acc)
}

// with runs f with a token, once more with a new one if it was refused.
func (t *traktService) with(ctx context.Context, dir string, f func(token string) error) error {
	tok, err := t.token(ctx, dir, "")
	if err != nil {
		return err
	}
	if err = f(tok); trakt.Status(err) != http.StatusUnauthorized {
		return err
	}
	if tok, err = t.token(ctx, dir, tok); err != nil {
		return err
	}
	return f(tok)
}

/* ---------- Signing in ---------- */

// TraktState is the state for the settings page.
func (a *AppAPI) TraktState() TraktState {
	t := a.trakt()
	var acc traktAccount
	readJSONFile(filepath.Join(a.traktDir(), "account.json"), &acc)
	t.mu.Lock()
	defer t.mu.Unlock()
	st := TraktState{User: acc.User, Lost: acc.Lost, Synced: acc.Synced, Syncing: t.busy > 0, Error: t.fail, Servers: !acc.NoServers}
	if t.code.UserCode != "" {
		st.Code, st.URL = t.code.UserCode, strings.TrimRight(t.code.URL, "/")+"/"+t.code.UserCode
	}
	return st
}

func (a *AppAPI) traktTell() { TraktEvent.Broadcast(a.TraktState()) }

// TraktSignIn begins signing in: the state holds the code the user confirms
// on Trakt's page, and tells when that is done.
func (a *AppAPI) TraktSignIn() (TraktState, error) {
	t := a.trakt()
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	code, err := t.cl.NewCode(ctx)
	if err != nil {
		log.Printf("trakt: sign-in: %v", err)
		return a.TraktState(), i18n.Error("svc.err.traktReach")
	}
	t.mu.Lock()
	t.signing++
	me := t.signing
	t.code, t.fail = code, ""
	t.mu.Unlock()
	go a.traktAwait(me, code, a.traktDir())
	return a.TraktState(), nil
}

// TraktSignInCancel gives a sign-in up.
func (a *AppAPI) TraktSignInCancel() {
	t := a.trakt()
	t.mu.Lock()
	t.signing++
	t.code = trakt.Code{}
	t.mu.Unlock()
	a.traktTell()
}

func (a *AppAPI) traktAwait(me int, code trakt.Code, dir string) {
	t := a.trakt()
	mine := func() bool {
		t.mu.Lock()
		defer t.mu.Unlock()
		return t.signing == me
	}
	end := func(why string) {
		t.mu.Lock()
		if t.signing == me {
			t.code, t.fail = trakt.Code{}, why
		}
		t.mu.Unlock()
		a.traktTell()
	}
	every := time.Duration(max(code.Interval, 1)) * time.Second
	until := time.Now().Add(time.Duration(max(code.Expires, 60)) * time.Second)
	for time.Now().Before(until) {
		time.Sleep(every)
		if !mine() {
			return
		}
		ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
		tok, err := t.cl.Redeem(ctx, code.Device)
		user := ""
		if err == nil {
			user, _ = t.cl.User(ctx, tok.Access)
		}
		cancel()
		switch {
		case errors.Is(err, trakt.ErrDenied):
			end(i18n.T("svc.err.traktDenied"))
			return
		case errors.Is(err, trakt.ErrExpired):
			end(i18n.T("svc.err.traktExpired"))
			return
		case err != nil:
			continue // not confirmed yet, or no answer
		}
		if !mine() {
			return
		}
		if user == "" {
			user = "Trakt"
		}
		t.files.Lock()
		var old traktAccount
		readJSONFile(filepath.Join(dir, "account.json"), &old)
		if old.User != user { // somebody else's history
			_ = os.RemoveAll(filepath.Join(dir, "queue"))
			_ = os.Remove(filepath.Join(dir, "watched.json"))
		}
		err = saveTrakt(dir, traktAccount{User: user, Token: tok, NoServers: old.NoServers})
		t.files.Unlock()
		if err != nil {
			end(err.Error())
			return
		}
		end("")
		a.traktSync(true)
		return
	}
	end(i18n.T("svc.err.traktExpired"))
}

// TraktSignOut ends the sign-in, here and at Trakt. What is marked as
// watched stays.
func (a *AppAPI) TraktSignOut() error {
	t := a.trakt()
	dir := a.traktDir()
	t.files.Lock()
	var acc traktAccount
	readJSONFile(filepath.Join(dir, "account.json"), &acc)
	err := os.RemoveAll(dir)
	t.files.Unlock()
	t.mu.Lock()
	t.fail = ""
	t.mu.Unlock()
	if acc.Token.Access != "" && !acc.Lost {
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
			defer cancel()
			if err := t.cl.Revoke(ctx, acc.Token.Access); err != nil {
				log.Printf("trakt: sign out: %v", err)
			}
		}()
	}
	a.traktTell()
	return err
}

// TraktServers sets whether what plays from media servers is told too: a
// server with a Trakt plugin of its own tells it itself.
func (a *AppAPI) TraktServers(on bool) {
	t := a.trakt()
	dir := a.traktDir()
	t.files.Lock()
	var acc traktAccount
	if readJSONFile(filepath.Join(dir, "account.json"), &acc) && acc.Token.Access != "" {
		acc.NoServers = !on
		_ = saveTrakt(dir, acc)
	}
	t.files.Unlock()
	a.traktTell()
}

/* ---------- Which film it is ---------- */

func traktIDs(m map[string]string) trakt.IDs {
	n := func(k string) int { v, _ := strconv.Atoi(m[k]); return max(v, 0) }
	ids := trakt.IDs{TMDB: n("tmdb"), TVDB: n("tvdb")}
	if v := m["imdb"]; strings.HasPrefix(v, "tt") {
		ids.IMDB = v
	}
	return ids
}

// traktOfMeta is a file's match as Trakt knows it: TMDB's and an NFO's with
// TMDB's ID are the ones that name a film for certain.
func traktOfMeta(m scrape.Meta) (trakt.Item, bool) {
	if m.ID <= 0 || m.Source != "tmdb" && m.Source != "nfo" {
		return trakt.Item{}, false
	}
	i := trakt.Item{Movie: true, IDs: trakt.IDs{TMDB: m.ID}}
	if m.Kind == "tv" {
		i = trakt.Item{Show: trakt.IDs{TMDB: m.ID}, Season: m.Season, Episode: m.Episode}
	}
	return i, i.Known()
}

func traktOfServer(o vfs.OutsideItem) (trakt.Item, bool) {
	switch o.Type {
	case "Movie":
		ids := traktIDs(o.IDs)
		ids.TVDB = 0 // films have none at Trakt
		i := trakt.Item{Movie: true, IDs: ids}
		return i, i.Known()
	case "Episode":
		i := trakt.Item{IDs: traktIDs(o.IDs), Show: traktIDs(o.Show), Season: o.Season, Episode: o.Episode}
		return i, i.Known()
	}
	return trakt.Item{}, false
}

// traktItem is what a request plays.
func (a *AppAPI) traktItem(req mpv.PlayRequest) (trakt.Item, bool) {
	if srv, ok := a.serverByID(req.ServerID); ok && vfs.IsMediaServer(srv.Protocol) {
		if acc, _ := readTrakt(a.traktDir()); acc.NoServers || req.ReportItemID == "" {
			return trakt.Item{}, false
		}
		o, err := vfs.MediaServerOutside(srv, req.ReportItemID)
		if err != nil {
			return trakt.Item{}, false
		}
		return traktOfServer(o)
	}
	p := req.Path
	if req.DisplayPath != "" {
		p = req.DisplayPath
	}
	m, ok := a.meta().store.Get(req.ServerID + "|" + p)
	if !ok {
		return trakt.Item{}, false
	}
	return traktOfMeta(m)
}

/* ---------- What plays ---------- */

// traktObserve follows mpv's state: Trakt is told when a film begins,
// pauses, goes on and ends.
func (a *AppAPI) traktObserve(s mpv.LiveSnapshot, request func() mpv.PlayRequest) {
	t := a.trakt()
	t.mu.Lock()
	if t.cur != nil && (!s.Running || s.Path != t.cur.path) {
		a.traktEndLocked(t)
	}
	if s.Path != t.over || !s.Running || s.Loading {
		t.over, t.closed = "", false
	}
	if !s.Running || s.Path == "" || s.Loading || s.Duration <= 0 || s.Error != "" || s.Audio || s.Image || s.Live || s.DiscMenuActive {
		t.mu.Unlock()
		return
	}
	if t.cur == nil {
		// Over, until it is played again from earlier.
		if t.over != "" && (t.closed || !s.Playing || s.TimePos < 1 || s.TimePos > s.Duration*trakt.WatchedFrom/100) {
			t.mu.Unlock()
			return
		}
		t.over = ""
		req := request()
		cur := &traktSitting{path: s.Path, req: req, paused: true, ready: make(chan struct{})}
		if req.MovieID != "" {
			cur.part = &partWatch{account: a.store.AccountDir()}
		}
		cur.skipReport = !a.canScrobbleMovie(req)
		t.cur = cur
		t.mu.Unlock()
		dir := a.traktDir()
		go func() {
			defer close(cur.ready)
			if cur.skipReport {
				return
			}
			if _, ok := readTrakt(dir); !ok || req.BlurayMenu && s.Duration < 20*60 {
				return
			}
			cur.dir = dir
			// A file just added may be matched only now.
			for range 5 {
				i, ok := a.traktItem(movieRequest(req))
				if ok {
					cur.item = i
					return
				}
				for range 20 {
					time.Sleep(500 * time.Millisecond)
					t.mu.Lock()
					gone := t.cur != cur
					t.mu.Unlock()
					if gone {
						return
					}
				}
			}
		}()
		t.mu.Lock()
		if t.cur != cur {
			t.mu.Unlock()
			return
		}
	}
	cur := t.cur
	if !cur.mediaInfoSaved && len(s.Tracks) > 0 && s.VideoWidth > 0 && s.VideoHeight > 0 {
		cur.mediaInfoSaved = true
		go a.rememberPlaybackMediaInfo(cur.req, s)
	}
	if cur.part != nil {
		cur.part.observe(s.TimePos, s.Speed, cur.paused || s.Seeking || s.Buffering, time.Now())
	}
	cur.pos, cur.dur = s.TimePos, s.Duration
	if cur.paused == s.Playing {
		cur.paused = !s.Playing
		what := trakt.Start
		if cur.paused {
			what = trakt.Pause
		}
		if !cur.skipReport {
			a.traktPutLocked(t, traktJob{sit: cur, what: what})
		}
	}
	t.mu.Unlock()
}

// traktEnded is the end of req as mpv reports it; pos is where, 0 with a
// dur of 0 when the player closes. The next film may have begun by then.
func (a *AppAPI) traktEnded(req mpv.PlayRequest, pos, dur float64) {
	t := a.trakt()
	t.mu.Lock()
	defer t.mu.Unlock()
	if dur == 0 {
		t.closed = true
	}
	if t.cur == nil || t.cur.req.Path != req.Path || t.cur.req.ReportItemID != req.ReportItemID {
		return
	}
	if dur > 0 && pos > 0 {
		if w := t.cur.part; w != nil {
			w.observe(pos, w.speed, t.cur.paused, time.Now())
		}
		t.cur.pos, t.cur.dur = pos, dur
	}
	a.traktEndLocked(t)
}

func (a *AppAPI) traktEndLocked(t *traktService) {
	cur := t.cur
	t.cur, t.over = nil, cur.path
	if w := cur.part; w != nil {
		if cur.req.MoreParts {
			t.lastPart = partResult{account: w.account, server: cur.req.ServerID, item: cur.req.ReportItemID, watched: w.watched(cur.dur)}
			return
		}
		if cur.skipReport || w.account != a.store.AccountDir() || !a.canScrobbleMovie(cur.req) {
			return
		}
		if cur.pos*100 >= cur.dur*trakt.WatchedFrom && !w.watched(cur.dur) {
			a.traktPutLocked(t, traktJob{sit: cur, what: trakt.Pause})
			return
		}
	}
	if cur.skipReport {
		return
	}
	if cur.dur > 0 {
		a.traktPutLocked(t, traktJob{sit: cur, what: trakt.Stop})
		if 100*cur.pos/cur.dur >= trakt.WatchedFrom && !(cur.req.BlurayMenu && cur.dur < 20*60) {
			a.bgmWatched(movieRequest(cur.req))
		}
	}
}

// traktPutLocked adds a job; one of the same film not sent yet is replaced
// (a pause and going on at once are nothing to tell). Callers hold t.mu.
func (a *AppAPI) traktPutLocked(t *traktService, j traktJob) {
	j.at = time.Now()
	j.progress = min(100, 100*j.sit.pos/j.sit.dur)
	if n := len(t.jobs); n > 0 && t.jobs[n-1].sit == j.sit {
		t.jobs[n-1] = j
	} else {
		t.jobs = append(t.jobs, j)
	}
	if !t.working {
		t.working = true
		go a.traktWork(t)
	}
}

func (a *AppAPI) traktWork(t *traktService) {
	for {
		t.mu.Lock()
		if len(t.jobs) == 0 {
			t.working = false
			t.mu.Unlock()
			return
		}
		j := t.jobs[0]
		if left := traktSettle - time.Since(j.at); j.what != trakt.Stop && left > 0 {
			t.mu.Unlock()
			time.Sleep(min(left, 200*time.Millisecond))
			continue
		}
		select {
		case <-j.sit.ready:
		default: // not known yet which film it is
			t.mu.Unlock()
			time.Sleep(100 * time.Millisecond)
			continue
		}
		t.jobs = t.jobs[1:]
		if j.sit.dir == "" || !j.sit.item.Known() {
			t.mu.Unlock()
			continue
		}
		t.telling = true
		t.mu.Unlock()
		a.traktSend(t, j)
		t.mu.Lock()
		t.telling = false
		t.mu.Unlock()
		time.Sleep(traktPace)
	}
}

// traktSend tells Trakt. A film watched is written down first: it is kept
// for later if Trakt can't be reached, or the program ends.
func (a *AppAPI) traktSend(t *traktService, j traktJob) {
	kept := ""
	if j.what == trakt.Stop && j.progress >= trakt.WatchedFrom {
		t.mu.Lock()
		t.sending = j.sit.item
		t.mu.Unlock()
		defer func() {
			t.mu.Lock()
			t.sending = trakt.Item{}
			t.mu.Unlock()
		}()
		kept = t.keep(j.sit.dir, traktChange{Watch: []trakt.Watch{{Item: j.sit.item, At: j.at}}})
		if k := j.sit.item.Key(); k != "" {
			t.note(j.sit.dir, func(w *traktWatched) { w.Items[k] = j.at.Unix() })
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	err := t.with(ctx, j.sit.dir, func(tok string) error {
		return t.cl.Scrobble(ctx, tok, j.what, j.sit.item, j.progress)
	})
	if err != nil {
		log.Printf("trakt: %s: %v", j.what, err)
	}
	if kept != "" && (err == nil || !traktLater(err)) {
		_ = os.Remove(kept)
	}
	if errors.Is(err, errTraktLost) {
		a.traktTell()
	}
}

// traktLater: the change is kept for when Trakt answers, or the user has
// signed in again.
func traktLater(err error) bool {
	return errors.Is(err, errTraktLost) || !errors.Is(err, trakt.ErrUnknown) && trakt.Again(err)
}

// traktFlush waits a little for what is still to be told, to Bangumi too, before an extra
// player's process goes.
func (a *AppAPI) traktFlush(wait time.Duration) {
	t := a.trakt()
	for end := time.Now().Add(wait); time.Now().Before(end); time.Sleep(50 * time.Millisecond) {
		t.mu.Lock()
		done := len(t.jobs) == 0 && !t.telling
		t.mu.Unlock()
		if done && a.bgm().idle() {
			return
		}
	}
}

/* ---------- Marked by hand ---------- */

// keep writes a change down and returns its file.
func (t *traktService) keep(dir string, c traktChange) string {
	p := filepath.Join(dir, "queue", strconv.FormatInt(time.Now().UnixNano(), 10)+".json")
	if err := writeJSONFile(p, c); err != nil {
		log.Printf("trakt: %v", err)
		return ""
	}
	return p
}

// note changes what is known as watched at Trakt.
func (t *traktService) note(dir string, f func(w *traktWatched)) {
	t.files.Lock()
	defer t.files.Unlock()
	p := filepath.Join(dir, "watched.json")
	w := traktWatched{}
	readJSONFile(p, &w)
	if w.Items == nil {
		w.Items = map[string]int64{}
	}
	f(&w)
	if _, err := os.Stat(dir); err != nil {
		return // signed out meanwhile
	}
	if err := writeJSONFile(p, w); err != nil {
		log.Printf("trakt: %v", err)
	}
}

func (t *traktService) watched(dir string) traktWatched {
	t.files.Lock()
	defer t.files.Unlock()
	w := traktWatched{}
	readJSONFile(filepath.Join(dir, "watched.json"), &w)
	return w
}

// traktMark passes on films and episodes marked as watched or not. Those
// Trakt has already are left out: there the same twice are two plays.
func (a *AppAPI) traktMark(dir string, items []trakt.Item, on bool) {
	t := a.trakt()
	have := t.watched(dir).Items
	now := time.Now()
	var c traktChange
	c.Remove = !on
	seen := map[string]bool{}
	for _, i := range items {
		k := i.Key()
		if !i.Known() || k != "" && (seen[k] || on && have[k] > 0) {
			continue
		}
		seen[k] = true
		c.Watch = append(c.Watch, trakt.Watch{Item: i, At: now})
	}
	if len(c.Watch) == 0 {
		return
	}
	t.note(dir, func(w *traktWatched) {
		for k := range seen {
			if k == "" {
				continue
			}
			if on {
				w.Items[k] = now.Unix()
			} else {
				delete(w.Items, k)
			}
		}
	})
	t.keep(dir, c)
	if err := a.traktSendKept(dir); err != nil {
		log.Printf("trakt: marks: %v", err)
	}
}

// metasOf are the matches of files, by their paths.
func (a *AppAPI) metasOf(items []store.WatchedItem) (out []scrape.Meta) {
	paths := map[string]bool{}
	for _, it := range items {
		if !it.Remote && it.Path != "" {
			paths[store.StripMediaToken(it.Path)] = true
		}
	}
	if len(paths) == 0 {
		return nil
	}
	st := a.meta().store
	for _, k := range st.Keys() {
		if _, p, _ := strings.Cut(k, "|"); paths[store.StripMediaToken(p)] {
			if m, ok := st.Get(k); ok {
				out = append(out, m)
			}
		}
	}
	return out
}

// traktMarkFiles does it for files, by what they were matched with.
func (a *AppAPI) traktMarkFiles(items []store.WatchedItem, on bool) {
	dir := a.traktDir()
	if _, ok := readTrakt(dir); !ok {
		return
	}
	var out []trakt.Item
	for _, m := range a.metasOf(items) {
		if i, ok := traktOfMeta(m); ok {
			out = append(out, i)
		}
	}
	a.traktMark(dir, out, on)
}

// outsideDirs are an account's Trakt and Bangumi folders.
type outsideDirs struct{ trakt, bgm string }

func (a *AppAPI) outsideDirs() outsideDirs {
	dir := a.store.AccountDir()
	return outsideDirs{trakt: filepath.Join(dir, "trakt"), bgm: filepath.Join(dir, "bangumi")}
}

// markElsewhere tells Trakt and Bangumi of a media server's film, episode,
// season or show marked as watched or not, in the account it was marked in.
func (a *AppAPI) markElsewhere(to outsideDirs, srv store.MountServer, id string, on bool) {
	tr, trOK := readTrakt(to.trakt)
	bg, bgOK := readBgm(to.bgm)
	if (!trOK || tr.NoServers) && (!bgOK || bg.NoServers) {
		return
	}
	o, err := vfs.MediaServerOutside(srv, id)
	if err != nil {
		return
	}
	var eps []vfs.OutsideItem
	if season := map[string]string{"Season": id, "Series": ""}; o.Type == "Season" || o.Type == "Series" {
		if o.ShowID == "" {
			return
		}
		// The episodes there are, not all the show has elsewhere.
		list, err := vfs.MediaServerEpisodes(srv, a.gateway.BaseURL, o.ShowID, season[o.Type])
		if err != nil {
			return
		}
		for _, e := range list {
			if e.Type == "Episode" && e.Index > 0 {
				ep := vfs.OutsideItem{Type: "Episode", Show: o.Show, ShowID: o.ShowID, Season: e.ParentIndex, Episode: e.Index, SeasonID: e.SeasonID}
				if bgOK && !bg.NoServers {
					if id, ok := e.ProviderIDs["bangumi"]; ok {
						ep.IDs = map[string]string{"bangumi": id}
					}
					if o.Type == "Season" && o.Season == ep.Season && (ep.SeasonID == "" || ep.SeasonID == o.SeasonID) {
						ep.SeasonIDs = o.SeasonIDs
					}
				}
				eps = append(eps, ep)
			}
		}
	}
	if trOK && !tr.NoServers {
		var out []trakt.Item
		for _, x := range append([]vfs.OutsideItem{o}, eps...) {
			if i, ok := traktOfServer(x); ok {
				out = append(out, i)
			}
		}
		a.traktMark(to.trakt, out, on)
	}
	if bgOK && !bg.NoServers {
		if len(eps) > 0 {
			fillBgmSeasons(srv, eps)
		} else {
			o = bgmWithSeason(srv, o)
		}
		a.bgmMarkServer(to.bgm, o, eps, on)
	}
}

// traktSendKept sends what waits in the queue, oldest first.
func (a *AppAPI) traktSendKept(dir string) error {
	t := a.trakt()
	t.round.Lock()
	defer t.round.Unlock()
	return t.sendKept(dir)
}

func (t *traktService) sendKept(dir string) error {
	es, _ := os.ReadDir(filepath.Join(dir, "queue")) // sorted by name: by time
	for _, e := range es {
		p := filepath.Join(dir, "queue", e.Name())
		if filepath.Ext(p) != ".json" {
			continue
		}
		var c traktChange
		fi, err := e.Info()
		if err != nil {
			continue
		}
		if !readJSONFile(p, &c) || time.Since(fi.ModTime()) > traktKeep {
			_ = os.Remove(p)
			continue
		}
		// One just written may be on its way as the end of a film.
		if !c.Remove && len(c.Watch) == 1 && t.isSending(c.Watch[0].Item) {
			continue
		}
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		err = t.with(ctx, dir, func(tok string) error {
			if !c.Remove {
				return t.cl.Add(ctx, tok, c.Watch)
			}
			items := make([]trakt.Item, len(c.Watch))
			for n, w := range c.Watch {
				items[n] = w.Item
			}
			return t.cl.Remove(ctx, tok, items)
		})
		cancel()
		if err != nil && traktLater(err) {
			return err
		}
		if err != nil {
			log.Printf("trakt: change dropped: %v", err)
		}
		_ = os.Remove(p)
		time.Sleep(traktPace)
	}
	return nil
}

// isSending reports whether the end of i is being told right now.
func (t *traktService) isSending(i trakt.Item) bool {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.sending == i && t.sending.Known()
}

/* ---------- What was watched elsewhere ---------- */

// startTrakt keeps the main process in step with Trakt and Bangumi.
func (a *AppAPI) startTrakt() {
	go func() {
		time.Sleep(20 * time.Second)
		bgm := time.Time{}
		for {
			a.traktSync(false)
			if time.Since(bgm) > bgmEvery {
				bgm = time.Now()
				a.bgmSync(false)
			}
			time.Sleep(traktEvery)
		}
	}()
}

// TraktSyncNow reads the whole history again (立即同步).
func (a *AppAPI) TraktSyncNow() TraktState {
	a.traktSync(true)
	return a.TraktState()
}

// traktSync sends what waits, reads what is new (or, whole, everything) and
// marks the files Trakt has as watched.
func (a *AppAPI) traktSync(whole bool) {
	t := a.trakt()
	dir := a.traktDir()
	if _, ok := readTrakt(dir); !ok {
		return
	}
	t.round.Lock()
	defer t.round.Unlock()
	t.mu.Lock()
	t.busy++
	t.mu.Unlock()
	a.traktTell()
	err := t.sendKept(dir)
	if err == nil {
		err = a.traktRead(t, dir, whole)
	}
	if err == nil {
		t.files.Lock()
		if acc, ok := readTrakt(dir); ok {
			acc.Synced = time.Now().UnixMilli()
			_ = saveTrakt(dir, acc)
		}
		t.files.Unlock()
	} else {
		log.Printf("trakt: sync: %v", err)
	}
	t.mu.Lock()
	t.busy--
	t.fail = ""
	if err != nil && !errors.Is(err, errTraktLost) {
		t.fail = i18n.T("svc.err.traktReach")
	}
	t.mu.Unlock()
	a.traktTell()
}

func (a *AppAPI) traktRead(t *traktService, dir string, whole bool) error {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
	defer cancel()
	was := t.watched(dir)
	whole = whole || time.Since(time.Unix(was.Whole, 0)) > traktWhole
	activity := ""
	if err := t.with(ctx, dir, func(tok string) (err error) {
		activity, err = t.cl.Activity(ctx, tok)
		return err
	}); err != nil {
		return err
	}
	if whole || activity != was.Activity {
		since := time.Time{}
		if !whole {
			// A day back: other programs may tell it late.
			since = time.Unix(was.Newest, 0).Add(-24 * time.Hour)
		}
		began := time.Now().Unix()
		var got []trakt.Watch
		if err := t.with(ctx, dir, func(tok string) (err error) {
			got, err = t.cl.History(ctx, tok, since)
			return err
		}); err != nil {
			return err
		}
		t.note(dir, func(w *traktWatched) {
			if whole {
				// Kept: what was marked here while it was read.
				for k, at := range w.Items {
					if at < began {
						delete(w.Items, k)
					}
				}
				w.Whole, w.Newest = began, 0
			}
			w.Activity = activity
			for _, g := range got {
				at := g.At.Unix()
				if k := g.Item.Key(); k != "" {
					w.Items[k] = max(w.Items[k], at, 1)
				}
				w.Newest = max(w.Newest, min(at, began))
			}
		})
	}
	if dir == a.traktDir() { // the account may have been switched
		a.traktLay(t.watched(dir).Items, a.meta().store.Keys())
	}
	return nil
}

// traktLay marks the files (by their match's key) that Trakt has as watched.
func (a *AppAPI) traktLay(have map[string]int64, keys []string) {
	if len(have) == 0 {
		return
	}
	a.layWatched(keys, func(m scrape.Meta) int64 {
		if i, ok := traktOfMeta(m); ok {
			return have[i.Key()]
		}
		return 0
	})
}

// layWatched marks files as watched whose match was, elsewhere, at a time in
// unix seconds (0: it wasn't). One left half-way since then keeps its place.
func (a *AppAPI) layWatched(keys []string, when func(m scrape.Meta) int64) {
	st := a.store.Snapshot()
	watched := make(map[string]bool, len(st.Watched))
	for _, id := range st.Watched {
		watched[id] = true
	}
	hist := map[string]store.HistoryEntry{}
	for _, h := range st.History {
		hist[store.MediaID(store.StripMediaToken(h.Path))] = h
	}
	ms := a.meta().store
	var add []store.WatchedItem
	for _, k := range keys {
		server, p, ok := strings.Cut(k, "|")
		id := store.MediaID(store.StripMediaToken(p))
		if !ok || p == "" || watched[id] || server != "" && server != "local" && !slices.ContainsFunc(st.Servers, func(s store.MountServer) bool { return s.ID == server }) {
			continue
		}
		m, ok := ms.Get(k)
		if !ok {
			continue
		}
		at := when(m)
		if at == 0 {
			continue
		}
		if h, ok := hist[id]; ok && !h.Finished() && h.PositionSec > 0 && h.PlayedAt/1000 > at-600 {
			continue
		}
		add = append(add, store.WatchedItem{ID: id, Path: p})
	}
	if len(add) == 0 {
		return
	}
	if err := a.store.Update(func(st *store.State) { st.SetWatched(add, true) }); err != nil {
		log.Printf("watched elsewhere: %v", err)
		return
	}
	broadcastHistory(a, a.store.Snapshot().History)
}

// traktMatched marks a file as watched once it is known which film it is.
func (a *AppAPI) traktMatched(key string, m scrape.Meta) {
	i, ok := traktOfMeta(m)
	if !ok {
		return
	}
	dir := a.traktDir()
	if _, ok := readTrakt(dir); !ok {
		return
	}
	if have := a.trakt().watched(dir).Items; have[i.Key()] > 0 {
		a.traktLay(have, []string{key})
	}
}
