package service

import (
	"encoding/json"
	"errors"
	"io/fs"
	"maps"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 刮削资料存到影片旁 (Settings.SaveNfo): what was scraped is written next to
// the films (scrape/beside.go says how), so that no other computer or player
// has to scrape it again. The files wait in a queue of their own: one at a
// time for each server, and none while something plays from it. Switching it
// on also queues what is matched already.
//
// The queue is kept in data/meta/beside.json, so that a run goes on after a
// restart. A folder that refuses to be written to is left alone until then,
// and so is the whole place when several do in a row.

// NfoStatus is how far that is, for the settings page.
type NfoStatus struct {
	// Running: the files matched before it was switched on are being written.
	Running bool `json:"running"`
	Total   int  `json:"total"`
	Done    int  `json:"done"`
	// Refused names the servers, disks and folders that can't be written to.
	Refused []string `json:"refused"`
}

// NfoEvent tells the settings page how far it is.
var NfoEvent = mygo.NewEvent[NfoStatus]("myplayergo:nfo")

var _ scrape.BesideFolder = sideFolder{}

func (s sideFolder) Put(name string, data []byte, replace bool) error {
	err := s.f.Put(name, data, replace)
	if err == nil {
		if ms := metaLoaded(); ms != nil && ms.nfo != nil {
			ms.nfo.mu.Lock()
			ms.nfo.took[s.server]++
			ms.nfo.mu.Unlock()
		}
	}
	return err
}

func (s sideFolder) Remove(name string) error { return s.f.Remove(name) }

const (
	nfoStrikes = 3 // failures in a row that count as a server that is away
	nfoFolders = 3 // folders in a row that refuse and count as all of a place
	nfoNamed   = 3 // folders the settings page names at most
	nfoAgain   = 5 // more tries for one that fails while others don't
)

// Shorter in tests.
var (
	nfoSaveNew     = time.Second      // until a new file is in beside.json
	nfoSaveDone    = 10 * time.Second // until one that is done isn't: at worst it is looked at twice
	nfoNotifyEvery = 300 * time.Millisecond
	nfoNetDelay    = 150 * time.Millisecond // between two files
	nfoLocalDelay  = 5 * time.Millisecond
	nfoWaitPlaying = 5 * time.Second
	nfoAway        = 10 * time.Minute
)

// nfoState is the file.
type nfoState struct {
	On    bool                       `json:"on"` // the switch, as last seen
	Total int                        `json:"total,omitempty"`
	Queue map[string]scrape.BesideOp `json:"queue,omitempty"`
}

type nfoQueue struct {
	a    *AppAPI
	sc   *scrape.Scraper
	path string
	off  bool // this process writes nothing (an extra player)
	// plays says whether something plays from a server.
	plays func(id string) bool

	mu      sync.Mutex
	st      nfoState
	order   map[string][]string // by server: the keys that wait
	waits   map[string]bool     // the same keys
	writing map[string]string   // by server: the key being written
	failed  map[string][]string // by server: those that failed since the last that didn't
	again   map[string]int      // how often one was put off since it failed among others
	busy    map[string]bool     // servers with a worker
	refused map[string]string   // places that can't be written to, and their names
	locked  map[string]string   // folders that can't, and theirs
	inRow   map[string]int      // by place: folders that refused since it last took a file
	took    map[string]int      // by server: files written
	fills   int                 // how many of the queue are from switching it on
	timer   *time.Timer         // the next save
	saveAt  time.Time
	telling bool
}

func (a *AppAPI) newNfoQueue(sc *scrape.Scraper) *nfoQueue {
	q := &nfoQueue{a: a, sc: sc, path: filepath.Join(a.store.DataDir, "meta", "beside.json"), off: a.isInstance() || a.store.ReadOnly, plays: a.playsFrom,
		order: map[string][]string{}, waits: map[string]bool{}, writing: map[string]string{}, failed: map[string][]string{}, again: map[string]int{}, busy: map[string]bool{}, refused: map[string]string{},
		locked: map[string]string{}, inRow: map[string]int{}, took: map[string]int{}}
	if q.off {
		return q
	}
	if b, err := os.ReadFile(q.path); err == nil {
		_ = json.Unmarshal(b, &q.st)
	}
	if q.st.Queue == nil {
		q.st.Queue = map[string]scrape.BesideOp{}
	}
	return q
}

// start goes on with what the last run left.
func (q *nfoQueue) start() {
	if q.off {
		return
	}
	q.mu.Lock()
	keys := make([]string, 0, len(q.st.Queue))
	for k, op := range q.st.Queue {
		keys = append(keys, k)
		if op == scrape.BesideFill {
			q.fills++
		}
	}
	slices.Sort(keys)
	if q.st.On && q.on() {
		for _, k := range keys {
			q.lineUpLocked(k)
		}
	} else {
		for _, k := range keys {
			if q.forceOnForKey(k) {
				q.lineUpLocked(k)
			}
		}
	}
	q.mu.Unlock()
	q.sync()
}

func (q *nfoQueue) on() bool { return q.a.store.Snapshot().Settings.SaveNfo && !nfoNever }

// nfoSync follows the switch, wherever it was changed.
func (a *AppAPI) nfoSync() {
	if ms := metaLoaded(); ms != nil && ms.nfo != nil {
		ms.nfo.sync()
	} else if a.store.Snapshot().Settings.SaveNfo {
		a.meta()
	}
}

func (q *nfoQueue) sync() {
	on := q.on()
	q.mu.Lock()
	defer q.mu.Unlock()
	if q.off || q.st.On == on {
		return
	}
	q.st = nfoState{On: on, Queue: map[string]scrape.BesideOp{}}
	clear(q.order)
	clear(q.waits)
	clear(q.failed)
	clear(q.again)
	clear(q.refused)
	clear(q.locked)
	clear(q.inRow)
	q.fills = 0
	if on {
		for _, k := range q.sc.BesideKeys() {
			if q.takes(k) {
				q.st.Queue[k] = scrape.BesideFill
				q.fills++
				q.lineUpLocked(k)
			}
		}
		q.st.Total = q.fills
	}
	q.saveLocked(0)
	q.tellLocked()
}

// takes says whether anything may be written next to key's file: films on
// this PC and on plain servers, not on media servers and cloud drives, and
// respecting per-library SaveNfo overrides.
func (q *nfoQueue) takes(key string) bool {
	id, p, ok := strings.Cut(key, "|")
	if !ok || p == "" || vfs.IsAudioFile(p) || vfs.IsImageFile(p) {
		return false
	}
	if id == "local" {
		if q.a.librarySaveNfo(p) == "off" {
			return false
		}
		return true
	}
	srv, ok := q.a.serverByID(id)
	return ok && !vfs.IsMediaServer(srv.Protocol) && !vfs.IsDrive(srv)
}

func (q *nfoQueue) forceOnForKey(key string) bool {
	id, p, ok := strings.Cut(key, "|")
	return ok && id == "local" && q.a.librarySaveNfo(p) == "on"
}

func (q *nfoQueue) add(key string, op scrape.BesideOp) {
	if q.off || !q.takes(key) {
		return
	}
	forced := q.forceOnForKey(key)
	if !forced && !q.on() {
		return
	}
	q.mu.Lock()
	defer q.mu.Unlock()
	if !forced && !q.st.On {
		return // sync is about to queue everything
	}
	if old, there := q.st.Queue[key]; there && old == scrape.BesideFill {
		q.fills--
	}
	q.st.Queue[key] = op
	q.lineUpLocked(key)
	q.saveLocked(nfoSaveNew)
	q.tellLocked()
}

// nfoMatched and nfoGone follow a match that was made, corrected or taken away.
func (ms *metaService) nfoMatched(key string) {
	if ms.nfo != nil {
		ms.nfo.add(key, scrape.BesideWrite)
	}
}

func (ms *metaService) nfoGone(key string) {
	ms.sc.Discard(key)
	if ms.nfo != nil {
		ms.nfo.add(key, scrape.BesideDrop)
	}
}

func (q *nfoQueue) lineUpLocked(key string) {
	id, _, _ := strings.Cut(key, "|")
	if q.waits[key] {
		return
	}
	q.waits[key] = true
	q.order[id] = append(q.order[id], key)
	if !q.busy[id] {
		q.busy[id] = true
		go q.work(id)
	}
}

func (q *nfoQueue) statusLocked() NfoStatus {
	st := NfoStatus{Total: q.st.Total, Done: max(q.st.Total-q.fills, 0), Refused: []string{}}
	for _, name := range q.refused {
		if !slices.Contains(st.Refused, name) {
			st.Refused = append(st.Refused, name)
		}
	}
	slices.Sort(st.Refused)
	folders := slices.Sorted(maps.Values(q.locked))
	if len(folders) > nfoNamed {
		folders = append(folders[:nfoNamed], "…")
	}
	st.Refused = append(st.Refused, folders...)
	fill := func(k string) bool {
		op, ok := q.st.Queue[k]
		return ok && op == scrape.BesideFill
	}
	for _, k := range q.writing {
		st.Running = st.Running || fill(k)
	}
	for _, keys := range q.order {
		st.Running = st.Running || slices.ContainsFunc(keys, fill)
	}
	return st
}

func (q *nfoQueue) tellLocked() {
	if q.telling {
		return
	}
	q.telling = true
	time.AfterFunc(nfoNotifyEvery, func() {
		q.mu.Lock()
		q.telling = false
		st := q.statusLocked()
		q.mu.Unlock()
		NfoEvent.Broadcast(st)
	})
}

// saveLocked writes the file within d.
func (q *nfoQueue) saveLocked(d time.Duration) {
	at := time.Now().Add(d)
	if q.timer != nil {
		if !at.Before(q.saveAt) {
			return
		}
		q.timer.Stop()
	}
	q.saveAt = at
	q.timer = time.AfterFunc(d, func() {
		q.mu.Lock()
		defer q.mu.Unlock()
		q.timer = nil
		_ = writeJSONAtomic(q.path, q.st)
	})
}

// work writes a server's files one after the other.
func (q *nfoQueue) work(id string) {
	delay := nfoNetDelay
	if id == "local" {
		delay = nfoLocalDelay
	}
	strikes := 0
	for {
		for q.plays(id) {
			time.Sleep(nfoWaitPlaying)
		}
		q.mu.Lock()
		if len(q.order[id]) == 0 {
			q.laterLocked(id)
			delete(q.order, id)
			q.busy[id] = false
			q.tellLocked()
			q.mu.Unlock()
			return
		}
		// Taken out first: a match that changes while it is written waits again.
		key := q.order[id][0]
		q.order[id] = q.order[id][1:]
		delete(q.waits, key)
		q.writing[id] = key
		op, wanted := q.st.Queue[key]
		place, name := q.placeOf(key)
		folder := folderOf(key)
		_, refused := q.refused[place]
		if !refused {
			_, refused = q.locked[folder]
		}
		took := q.took[id]
		q.mu.Unlock()

		var err error
		no := false
		if wanted && !refused {
			if q.takes(key) {
				err = q.sc.WriteBeside(key, op)
			}
			if vfs.WriteRefused(err) {
				refused, no = true, true
			}
			if vfs.IsNotFound(err) || errors.Is(err, fs.ErrInvalid) {
				err = nil // the film is gone, or its name can't be used there
			}
		}

		q.mu.Lock()
		delete(q.writing, id)
		if q.took[id] > took {
			q.inRow[place] = 0
			if no { // the episode's files are there: the show's folder it was
				folder = folderOf(folder)
			}
		}
		if no {
			q.refuseLocked(place, name, folder)
		}
		_, still := q.st.Queue[key]
		switch {
		case !wanted || !still || q.waits[key]:
		case refused:
			// It stays in the file: the next start tries it once more.
		case err != nil:
			// So does this one, unless the server is only away or it goes
			// through later.
			q.failed[id] = append(q.failed[id], key)
			if strikes++; strikes >= nfoStrikes {
				strikes = 0
				q.awayLocked(id)
			}
		default:
			strikes = 0
			delete(q.again, key)
			delete(q.st.Queue, key)
			q.laterLocked(id)
			if op == scrape.BesideFill {
				q.fills--
			}
		}
		q.saveLocked(nfoSaveDone)
		q.tellLocked()
		q.mu.Unlock()
		if wanted && !refused {
			time.Sleep(delay)
		}
	}
}

// awayLocked puts a server that doesn't answer off for a while.
func (q *nfoQueue) awayLocked(id string) {
	// Those that failed come last: it may be them, not the server.
	waiting := append(q.order[id], q.failed[id]...)
	q.order[id] = nil
	delete(q.failed, id)
	q.putOffLocked(waiting)
}

// laterLocked gives those that failed another turn while the server is there:
// they were in a bad moment, or always fail. After a few tries they wait for
// the next start.
func (q *nfoQueue) laterLocked(id string) {
	var later []string
	for _, k := range q.failed[id] {
		if q.again[k]++; q.again[k] <= nfoAgain {
			later = append(later, k)
		}
	}
	delete(q.failed, id)
	q.putOffLocked(later)
}

// putOffLocked lines keys up again after a while.
func (q *nfoQueue) putOffLocked(waiting []string) {
	if len(waiting) == 0 {
		return
	}
	for _, k := range waiting {
		delete(q.waits, k)
	}
	time.AfterFunc(nfoAway, func() {
		q.mu.Lock()
		defer q.mu.Unlock()
		for _, k := range waiting {
			if _, still := q.st.Queue[k]; still {
				q.lineUpLocked(k)
			}
		}
	})
}

// placeOf is what refuses as a whole when one file is refused, and what the
// user calls it: a share, a server or a disk.
func (q *nfoQueue) placeOf(key string) (place, name string) {
	id, p, _ := strings.Cut(key, "|")
	srv, _ := q.a.serverByID(id)
	if rest, ok := strings.CutPrefix(p, "smb://"); ok {
		if _, in, ok := strings.Cut(rest, "/"); ok {
			share, _, _ := strings.Cut(in, "/")
			return id + "|" + share, srv.Name
		}
	}
	if strings.Contains(p, "://") {
		return id, srv.Name
	}
	return localPlace(p)
}

// refuseLocked leaves a folder alone that can't be written to, and its whole
// place when it is one of several in a row.
func (q *nfoQueue) refuseLocked(place, name, folder string) {
	q.inRow[place]++
	if q.inRow[place] < nfoFolders {
		q.locked[folder] = q.folderName(folder, name)
		return
	}
	q.refused[place] = name
	for f := range q.locked {
		if p, _ := q.placeOf(f + "/x"); p == place {
			delete(q.locked, f)
		}
	}
}

// folderOf is the folder of a key, or the one above a folder.
func folderOf(key string) string {
	return key[:max(strings.LastIndexAny(key, `/\`), 0)]
}

// folderName is what the user calls a folder: by its server and its own name,
// a path on this PC.
func (q *nfoQueue) folderName(folder, server string) string {
	id, p, _ := strings.Cut(folder, "|")
	_, rest, remote := strings.Cut(p, "://")
	if !remote {
		if p == "" {
			return "/"
		}
		return p
	}
	_, in, _ := strings.Cut(rest, "/")
	if strings.HasPrefix(p, "http") {
		if s, err := url.PathUnescape(in); err == nil {
			in = s
		}
	}
	srv, _ := q.a.serverByID(id)
	if strings.Trim(in, "/") == strings.Trim(srv.Path, "/") {
		return server
	}
	return server + "/" + path.Base(in)
}

// localPlace is the disk a path of this PC is on: a drive or network share
// on Windows, elsewhere what is mounted, as far as its path tells.
func localPlace(p string) (place, name string) {
	if v := filepath.VolumeName(p); v != "" {
		return strings.ToLower(v), v
	}
	parts := strings.Split(strings.Trim(p, "/"), "/")
	n := 0
	switch parts[0] {
	case "Volumes", "mnt":
		n = 2
	case "media":
		n = 3 // /media/<user>/<disk>
	case "run":
		n = 4 // /run/media/<user>/<disk>
	}
	if n == 0 || len(parts) <= n {
		return "/", "/"
	}
	return "/" + strings.Join(parts[:n], "/"), parts[n-1]
}

// playsFrom says whether something plays from a server. Which one an extra
// player's film is on isn't known here, so any of them counts.
func (a *AppAPI) playsFrom(id string) bool {
	if h := theHubLoaded(); h != nil && len(h.list()) > 0 {
		return true
	}
	if a.mpv == nil {
		return false
	}
	if s := a.mpv.Snapshot(); !s.Running || s.Path == "" {
		return false
	}
	at := a.mpv.CurrentRequest().ServerID
	return at == id || at == "" && id == "local"
}

// NfoStatus reports how far the films' files are.
func (a *AppAPI) NfoStatus() NfoStatus {
	q := a.meta().nfo
	q.mu.Lock()
	defer q.mu.Unlock()
	return q.statusLocked()
}

// NfoStop drops the files matched before it was switched on. New matches are
// still written.
func (a *AppAPI) NfoStop() {
	q := a.meta().nfo
	q.mu.Lock()
	defer q.mu.Unlock()
	for k, op := range q.st.Queue {
		if op == scrape.BesideFill {
			delete(q.st.Queue, k)
		}
	}
	q.fills, q.st.Total = 0, 0
	q.saveLocked(0)
	q.tellLocked()
}
