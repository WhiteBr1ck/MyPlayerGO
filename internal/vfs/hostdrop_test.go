//go:build hosttest

package vfs

import (
	"bytes"
	"io/fs"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// A transfer that goes silent in the middle goes on over a new connection.
func TestDropConnectionsHTTP(t *testing.T) {
	data := hostTestData(2 * chunkSize)
	var stuck atomic.Bool
	release := make(chan struct{})
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Range") == "bytes=0-1048575" && stuck.CompareAndSwap(true, false) {
			w.Header().Set("Content-Range", "bytes 0-1048575/2097152")
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write(data[:1000])
			w.(http.Flusher).Flush()
			<-release
			return
		}
		http.ServeContent(w, r, "f", time.Time{}, bytes.NewReader(data))
	}))
	defer ts.Close()
	defer close(release)
	srv := store.MountServer{ID: "drop", Protocol: "WebDAV", Scheme: "http", Host: "127.0.0.1", Port: ts.Listener.Addr().(*net.TCPAddr).Port}
	stuck.Store(true)
	f, err := OpenHostFile(srv, ts.URL+"/f", 1)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	buf := make([]byte, 5000)
	done := make(chan error, 1)
	go func() { _, err := f.ReadAt(buf, 0); done <- err }()
	select {
	case err := <-done:
		t.Fatal("the read didn't hang", err)
	case <-time.After(300 * time.Millisecond):
	}
	DropConnections()
	select {
	case err := <-done:
		if err != nil || !bytes.Equal(buf, data[:5000]) {
			t.Fatal("wrong data after the drop", err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("still hanging")
	}
}

// A request that never gets its answer ends with the drop, not after its
// 15 seconds.
func TestDropConnectionsRequest(t *testing.T) {
	release := make(chan struct{})
	ts := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { <-release }))
	defer ts.Close()
	defer close(release)
	done := make(chan error, 1)
	go func() {
		resp, err := httpStrict.Get(ts.URL)
		if err == nil {
			resp.Body.Close()
		}
		done <- err
	}()
	time.Sleep(200 * time.Millisecond)
	DropConnections()
	select {
	case err := <-done:
		if err == nil {
			t.Fatal("an answer out of nothing")
		}
	case <-time.After(3 * time.Second):
		t.Fatal("still waiting")
	}
}

// Blocks whose map was lost (the app was killed) are kept anew.
func TestHostDiskCacheWithoutMap(t *testing.T) {
	dir := t.TempDir()
	SetHostDiskCache(dir, 64<<20)
	defer SetHostDiskCache(dir, 0)
	d := filepath.Join(dir, diskName("lost"))
	_ = os.MkdirAll(d, 0o755)
	_ = os.WriteFile(filepath.Join(d, "data"), nil, 0o644)
	c := hostDisk.Load()
	block := hostTestData(chunkSize)
	if c.get("lost", 3, make([]byte, chunkSize)) {
		t.Fatal("a block out of nothing")
	}
	c.put("lost", 5*chunkSize, 3, block)
	got := make([]byte, chunkSize)
	for i := 0; i < 100 && !c.get("lost", 3, got); i++ {
		time.Sleep(10 * time.Millisecond)
	}
	if !bytes.Equal(got, block) {
		t.Fatal("written, but never read again")
	}
}

// A connection the phone gives up says nothing about the server: with an
// encrypted session it was taken for one that stands fewer requests at a
// time, and every change of network made films from it slower.
func TestDropConnectionsKeepsSpeed(t *testing.T) {
	near, far := net.Pipe()
	defer far.Close()
	srv := store.MountServer{ID: "dropsmb", Protocol: "SMB", Host: "127.0.0.1", Port: 1}
	c := &smbConn{key: smbKey(srv) + smbPlay, tcp: newSMBCredits(near, blindLimit(smbKey(srv)))}
	c.tcp.blind, c.tcp.held = true, 48 // three reads under way
	smbPool.Lock()
	smbPool.m[c.key] = c
	smbPool.Unlock()
	defer func() { smbPool.Lock(); delete(smbPool.m, c.key); smbPool.Unlock() }()
	DropConnections()
	c.tcp.lost(smbKey(srv)) // as a read does that failed
	if n := blindLimit(smbKey(srv)); n != smbBlindMax {
		t.Fatalf("%d credits from now on, want %d", n, smbBlindMax)
	}
}

type closedConn struct{}

func (closedConn) ReadDir(string) ([]fs.FileInfo, error) { return nil, net.ErrClosed }
func (closedConn) Stat(string) (fs.FileInfo, error)      { return nil, net.ErrClosed }
func (closedConn) Open(string) (rfsFile, error)          { return nil, net.ErrClosed }
func (closedConn) Close() error                          { return nil }

// FTP keeps several connections. With two dead ones left in the pool a
// folder got one and then the other, and said that the connection failed.
func TestDropConnectionsFTP(t *testing.T) {
	srv := store.MountServer{ID: "dropftp", Protocol: "FTP", Host: "127.0.0.1", Port: 1}
	key := rfsKey(srv)
	slot := make(chan struct{}, rfsMaxExclusive)
	slot <- struct{}{} // the busy one's
	busy := &rfsEntry{key: key, c: closedConn{}, busy: true, lastUsed: time.Now()}
	rfsPool.Lock()
	rfsPool.slots[key] = slot
	rfsPool.m[key] = []*rfsEntry{{key: key, c: closedConn{}, lastUsed: time.Now()}, busy, {key: key, c: closedConn{}, lastUsed: time.Now()}}
	rfsPool.Unlock()
	DropConnections()
	rfsPool.Lock()
	left := append([]*rfsEntry(nil), rfsPool.m[key]...)
	rfsPool.Unlock()
	if len(left) != 1 || left[0] != busy {
		t.Fatalf("%d connections left, want only the one in use", len(left))
	}
	rfsDrop(busy) // as who holds it does
	if len(slot) != 0 {
		t.Fatal("its place isn't free again")
	}
}
