//go:build hosttest

package vfs

import (
	"bytes"
	"errors"
	"io"
	"math/rand"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// slowSource answers after a delay, and hangs while stuck is set.
type slowSource struct {
	data  []byte
	delay time.Duration
	reads atomic.Int64
	stuck atomic.Bool
	fail  atomic.Bool
}

func (s *slowSource) ReadAt(p []byte, off int64) (int, error) {
	s.reads.Add(1)
	time.Sleep(s.delay)
	for s.stuck.Load() {
		time.Sleep(time.Millisecond)
	}
	if s.fail.Load() {
		return 0, errors.New("gone")
	}
	return bytes.NewReader(s.data).ReadAt(p, off)
}

func hostTestData(n int) []byte {
	b := make([]byte, n)
	r := rand.New(rand.NewSource(7))
	_, _ = r.Read(b)
	return b
}

func TestHostFileReads(t *testing.T) {
	data := hostTestData(9*chunkSize + 4321)
	src := &slowSource{data: data, delay: time.Millisecond}
	released := 0
	f := newHostFile(&hostSource{raw: src, key: "t1", size: int64(len(data)), release: func() { released++ }}, 4)
	got, err := io.ReadAll(io.NewSectionReader(f, 0, f.Size()))
	if err != nil || !bytes.Equal(got, data) {
		t.Fatal("sequential read differs", err)
	}
	if n := src.reads.Load(); n != 10 {
		t.Fatalf("%d reads of the source for 10 blocks", n)
	}
	g := f.Independent()
	var wg sync.WaitGroup
	for _, h := range []*HostFile{f, g} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			r := rand.New(rand.NewSource(3))
			for range 300 {
				off := r.Int63n(int64(len(data)))
				buf := make([]byte, 1+r.Intn(200_000))
				n, err := h.ReadAt(buf, off)
				if want := min(len(buf), len(data)-int(off)); n != want || err != nil && err != io.EOF || !bytes.Equal(buf[:n], data[off:int(off)+n]) {
					t.Errorf("read at %d: %d of %d, %v", off, n, want, err)
					return
				}
			}
		}()
	}
	wg.Wait()
	f.Close()
	if released != 0 {
		t.Fatal("released while another reader is open")
	}
	g.Close()
	time.Sleep(20 * time.Millisecond)
	if released != 1 {
		t.Fatal("not released", released)
	}
	if _, err := f.ReadAt(make([]byte, 1), 0); err == nil {
		t.Fatal("a closed reader reads")
	}
}

func TestHostFileCancel(t *testing.T) {
	data := hostTestData(3 * chunkSize)
	src := &slowSource{data: data}
	f := newHostFile(&hostSource{raw: src, key: "t2", size: int64(len(data))}, 2)
	src.stuck.Store(true)
	res := make(chan error, 1)
	go func() { _, err := f.ReadAt(make([]byte, 10), 0); res <- err }()
	time.Sleep(20 * time.Millisecond)
	f.Cancel()
	select {
	case err := <-res:
		if !errors.Is(err, ErrHostCanceled) {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("Cancel didn't end the read")
	}
	src.stuck.Store(false)
	buf := make([]byte, 10)
	if _, err := f.ReadAt(buf, 5); err != nil || !bytes.Equal(buf, data[5:15]) {
		t.Fatal("no reading after Cancel", err)
	}
	src.fail.Store(true)
	if _, err := f.ReadAt(buf, 2*chunkSize+1); err == nil && !blockKnown("t2", 2) {
		t.Fatal("a failing server gives no error")
	}
	f.Close()
}

func TestHostDiskCache(t *testing.T) {
	dir := t.TempDir()
	SetHostDiskCache(dir, 64<<20)
	defer SetHostDiskCache(dir, 0)
	data := hostTestData(5*chunkSize + 99)
	src := &slowSource{data: data}
	open := func() *HostFile {
		return newHostFile(&hostSource{raw: src, key: "t3", size: int64(len(data))}, 2)
	}
	f := open()
	_, _ = io.ReadAll(io.NewSectionReader(f, 0, f.Size()))
	f.Close()
	for i := 0; i < 100 && len(hostDisk.Load().queue) > 0; i++ {
		time.Sleep(10 * time.Millisecond)
	}
	time.Sleep(50 * time.Millisecond)
	dropCachedFile("t3")
	SetHostDiskCache(dir, 64<<20) // as after a restart
	before := src.reads.Load()
	f = open()
	got, err := io.ReadAll(io.NewSectionReader(f, 0, f.Size()))
	f.Close()
	if err != nil || !bytes.Equal(got, data) {
		t.Fatal("the disk cache gives something else", err)
	}
	if n := src.reads.Load() - before; n > 0 {
		t.Fatalf("%d blocks were asked of the server again", n)
	}
	if n := HostDiskCacheSize(dir); n < int64(len(data)) {
		t.Fatal("size", n)
	}
}

func BenchmarkHostFile(b *testing.B) {
	data := hostTestData(64 * chunkSize)
	f := newHostFile(&hostSource{raw: &slowSource{data: data, delay: 5 * time.Millisecond}, key: "bench", size: int64(len(data))}, 6)
	buf := make([]byte, 64<<10)
	b.SetBytes(int64(len(data)))
	for b.Loop() {
		dropCachedFile("bench")
		for off := int64(0); off < f.Size(); off += int64(len(buf)) {
			_, _ = f.ReadAt(buf, off)
		}
	}
}
