package vfs

import (
	"context"
	"net"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// A server that takes connections and says nothing: all the readers of a film
// fail within the retry window, instead of connecting one after the other.
func TestSMBServerGone(t *testing.T) {
	defer func(a, b time.Duration) { smbDialTimeout, smbRetryWindow = a, b }(smbDialTimeout, smbRetryWindow)
	smbDialTimeout, smbRetryWindow = 300*time.Millisecond, 900*time.Millisecond
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	var dials atomic.Int32
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			dials.Add(1)
			defer c.Close()
		}
	}()
	srv := store.MountServer{ID: "gone", Protocol: "SMB", Host: "127.0.0.1", Port: ln.Addr().(*net.TCPAddr).Port}
	h := &smbHandle{srv: srv, path: "share/film.mkv", key: "gone", size: 64 << 20}
	at := time.Now()
	var wg sync.WaitGroup
	for i := range 16 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if _, err := h.ReadAt(make([]byte, chunkSize), int64(i)*chunkSize); err == nil {
				t.Error("read from nothing")
			}
		}()
	}
	wg.Wait()
	if d := time.Since(at); d > 2*time.Second {
		t.Errorf("16 readers took %v and connected %d times", d, dials.Load())
	}

	// A request that is gone doesn't go on trying.
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	at = time.Now()
	if _, err := h.ReadAtContext(ctx, make([]byte, chunkSize), 0); err != context.Canceled || time.Since(at) > 200*time.Millisecond {
		t.Errorf("%v after %v", err, time.Since(at))
	}
}
