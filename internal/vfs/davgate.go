package vfs

import (
	"errors"
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/drives"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

/*
 * How often a WebDAV server is asked for its folders. A cloud drive counts
 * these requests and locks out who sends too many, so they are spread out:
 * for the drives of the 网盘 extension by themselves, for a WebDAV server
 * (AList and the like) as the user sets it. Playing is not held back.
 */

type davGate struct {
	mu   sync.Mutex
	free *sync.Cond
	live int
	next time.Time
}

var davGates sync.Map // "host:port" → *davGate

// davLimits are the requests a second and at the same time srv gets, 0 for
// no limit.
func davLimits(srv store.MountServer) (rate float64, parallel int) {
	rate, parallel = max(srv.ReqRate, 0), max(srv.ReqParallel, 0)
	if !IsDrive(srv) {
		return rate, parallel
	}
	if srv.ReqRate == 0 {
		rate = 5
		if strings.HasPrefix(drives.KindOf(EndpointOf(srv).Host), "115") {
			rate = 2
		}
	}
	if srv.ReqParallel == 0 {
		parallel = 2
	}
	return rate, parallel
}

// davEnter waits for srv's turn; the caller calls leave when it has its answer.
func davEnter(srv store.MountServer) (leave func()) {
	rate, parallel := davLimits(srv)
	if rate <= 0 && parallel <= 0 {
		return func() {}
	}
	e := EndpointOf(srv)
	fresh := &davGate{}
	fresh.free = sync.NewCond(&fresh.mu)
	v, _ := davGates.LoadOrStore(fmt.Sprintf("%s:%d", strings.ToLower(e.Host), e.Port), fresh)
	g := v.(*davGate)
	g.mu.Lock()
	for parallel > 0 && g.live >= parallel {
		g.free.Wait()
	}
	g.live++
	now := time.Now()
	at := g.next
	if at.Before(now) {
		at = now
	}
	if rate > 0 {
		g.next = at.Add(time.Duration(float64(time.Second) / rate))
	}
	g.mu.Unlock()
	time.Sleep(at.Sub(now))
	return func() {
		g.mu.Lock()
		g.live--
		g.mu.Unlock()
		g.free.Broadcast()
	}
}

// davPause is how long a scan rests when the server wants no more requests.
var davPause = 30 * time.Second

// refusals is after how many folders refused in a row a scan gives up.
const refusals = 3

// refused says srv answered that it is asked too much. OpenList passes a
// drive's own words on as a plain 500.
func refused(srv store.MountServer, err error) bool {
	var ue *UserError
	if !errors.As(err, &ue) {
		return false
	}
	return ue.status == 429 || IsDrive(srv) && (ue.status == 500 || ue.status == 503)
}
