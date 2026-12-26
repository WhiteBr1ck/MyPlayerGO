package service

import (
	"fmt"
	"log"
	"os"
	"path/filepath"
	"runtime"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
)

// A window that stops answering leaves nothing to look into once the user
// has ended the program. hangWatch asks the UI thread for a sign of life now
// and then, and when none comes writes down where every goroutine stands.
type hangWatch struct {
	every, limit time.Duration
	// ask runs fn on the UI thread and returns once it has.
	ask   func(fn func())
	write func(stacks []byte)
}

// run watches until stop is closed. A UI thread that stands still is written
// down once, and again only after it has moved.
func (h hangWatch) run(stop <-chan struct{}) {
	for {
		select {
		case <-stop:
			return
		case <-time.After(h.every):
		}
		alive := make(chan struct{})
		go h.ask(func() { close(alive) })
		// In two halves: waking from sleep, the first may be over at once.
		for i := 0; i < 2; i++ {
			select {
			case <-alive:
			case <-time.After(h.limit / 2):
				continue
			}
			break
		}
		select {
		case <-alive:
			continue
		default:
		}
		h.write(allStacks())
		select {
		case <-alive:
		case <-stop:
			return
		}
	}
}

func allStacks() []byte {
	for n := 1 << 20; ; n *= 2 {
		b := make([]byte, n)
		if got := runtime.Stack(b, true); got < n || n >= 16<<20 {
			return b[:got]
		}
	}
}

// StartHangWatch keeps hang.log in the data folder (hang-player.log for an
// extra player): the last time the windows stopped answering. Call it once
// the app is ready. (A function, not a method: the page has no use for it.)
func StartHangWatch(a *AppAPI) {
	name := "hang.log"
	if a.isInstance() {
		name = "hang-player.log"
	}
	path := filepath.Join(a.store.DataDir, name)
	go hangWatch{
		every: 10 * time.Second,
		limit: 16 * time.Second,
		ask:   mygo.RunOnMain,
		write: func(stacks []byte) {
			head := fmt.Sprintf("MyPlayerGO %s, %s/%s, %s\n\n", buildinfo.Version, runtime.GOOS, runtime.GOARCH, time.Now().Format(time.RFC3339))
			if err := os.WriteFile(path, append([]byte(head), stacks...), 0o644); err != nil {
				log.Printf("hang log: %v", err)
			}
		},
	}.run(nil)
}
