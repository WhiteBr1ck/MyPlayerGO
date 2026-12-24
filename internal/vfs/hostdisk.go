//go:build ios || hosttest

package vfs

import (
	"crypto/sha256"
	"encoding/hex"
	"os"
	"path/filepath"
	"sort"
	"sync"
	"sync/atomic"
	"time"
)

// The disk part of the block cache: what was read of a server's files is
// kept in the app's caches folder, so going back in a film, or watching it
// again, asks the server for nothing. One sparse file per film, and a map
// of the blocks in it; the films used longest ago go first.

var hostDisk atomic.Pointer[diskCache]

type diskCache struct {
	dir   string
	limit int64

	mu    sync.Mutex
	files map[string]*diskFile
	queue chan diskWrite
	quit  chan struct{}
	since int64 // bytes written since the last tidying
}

type diskFile struct {
	dir   string
	f     *os.File
	have  []byte // a bit per block
	dirty bool
	used  time.Time
}

type diskWrite struct {
	key  string
	size int64
	idx  int64
	data []byte
}

// SetHostDiskCache keeps up to limit bytes in dir; 0 turns it off and
// empties it.
func SetHostDiskCache(dir string, limit int64) {
	if old := hostDisk.Swap(nil); old != nil {
		old.close()
	}
	if limit <= 0 {
		_ = os.RemoveAll(dir)
		return
	}
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	c := &diskCache{dir: dir, limit: limit, files: map[string]*diskFile{}, queue: make(chan diskWrite, 24), quit: make(chan struct{})}
	hostDisk.Store(c)
	go c.run()
}

// HostDiskCacheSize is how much the disk cache holds.
func HostDiskCacheSize(dir string) int64 {
	var n int64
	for _, e := range diskEntries(dir) {
		n += e.size
	}
	return n
}

// ClearHostDiskCache empties the disk cache.
func ClearHostDiskCache(dir string) {
	c := hostDisk.Load()
	if c == nil {
		_ = os.RemoveAll(dir)
		return
	}
	SetHostDiskCache(dir, 0)
	SetHostDiskCache(dir, c.limit)
}

func diskName(key string) string {
	sum := sha256.Sum256([]byte(key))
	return hex.EncodeToString(sum[:16])
}

// open returns key's file; size > 0 makes it. c.mu held.
func (c *diskCache) open(key string, size int64) *diskFile {
	blocks := int((size+chunkSize-1)/chunkSize+7) / 8
	if d := c.files[key]; d != nil {
		// Opened for reading, its map may have been missing.
		if len(d.have) < blocks {
			d.have = append(d.have, make([]byte, blocks-len(d.have))...)
		}
		return d
	}
	dir := filepath.Join(c.dir, diskName(key))
	flags := os.O_RDWR
	if size > 0 {
		flags |= os.O_CREATE
		if os.MkdirAll(dir, 0o755) != nil {
			return nil
		}
	}
	f, err := os.OpenFile(filepath.Join(dir, "data"), flags, 0o644)
	if err != nil {
		return nil
	}
	have, _ := os.ReadFile(filepath.Join(dir, "map"))
	if len(have) < blocks {
		have = append(have, make([]byte, blocks-len(have))...)
	}
	d := &diskFile{dir: dir, f: f, have: have, used: time.Now()}
	c.files[key] = d
	return d
}

func (d *diskFile) has(idx int64) bool {
	i := idx / 8
	return i < int64(len(d.have)) && d.have[i]&(1<<(idx%8)) != 0
}

func (c *diskCache) get(key string, idx int64, buf []byte) bool {
	c.mu.Lock()
	d := c.open(key, 0)
	ok := d != nil && d.has(idx)
	var f *os.File
	if ok {
		d.used = time.Now()
		f = d.f
	}
	c.mu.Unlock()
	if !ok {
		return false
	}
	n, _ := f.ReadAt(buf, idx*chunkSize)
	return n == len(buf)
}

// put keeps a block, unless the disk can't keep up.
func (c *diskCache) put(key string, size, idx int64, data []byte) {
	if len(c.queue) == cap(c.queue) {
		return
	}
	select {
	case c.queue <- diskWrite{key, size, idx, append([]byte(nil), data...)}:
	default:
	}
}

func (c *diskCache) run() {
	tick := time.NewTicker(3 * time.Second)
	defer tick.Stop()
	c.tidy()
	for {
		select {
		case w := <-c.queue:
			c.mu.Lock()
			d := c.open(w.key, w.size)
			c.mu.Unlock()
			if d == nil {
				continue
			}
			if _, err := d.f.WriteAt(w.data, w.idx*chunkSize); err != nil {
				continue // no room: the server has it
			}
			c.mu.Lock()
			if i := w.idx / 8; i < int64(len(d.have)) {
				d.have[i] |= 1 << (w.idx % 8)
				d.dirty = true
			}
			d.used = time.Now()
			c.since += int64(len(w.data))
			full := c.since > 128<<20
			c.mu.Unlock()
			if full {
				c.tidy()
			}
		case <-tick.C:
			c.flush()
		case <-c.quit:
			return
		}
	}
}

func (c *diskCache) flush() {
	c.mu.Lock()
	defer c.mu.Unlock()
	for key, d := range c.files {
		if d.dirty {
			d.dirty = false
			tmp := filepath.Join(d.dir, "map.tmp")
			if os.WriteFile(tmp, d.have, 0o644) == nil {
				_ = os.Rename(tmp, filepath.Join(d.dir, "map"))
			}
		} else if time.Since(d.used) > time.Minute {
			_ = d.f.Close()
			delete(c.files, key)
		}
	}
}

type diskEntry struct {
	dir  string
	size int64
	used time.Time
}

func diskEntries(dir string) []diskEntry {
	l, _ := os.ReadDir(dir)
	out := make([]diskEntry, 0, len(l))
	for _, e := range l {
		p := filepath.Join(dir, e.Name())
		fi, err := os.Stat(filepath.Join(p, "data"))
		if err != nil {
			continue
		}
		out = append(out, diskEntry{dir: p, size: blocksOnDisk(fi), used: fi.ModTime()})
	}
	return out
}

// tidy deletes the films used longest ago until the cache fits.
func (c *diskCache) tidy() {
	c.flush()
	l := diskEntries(c.dir)
	var total int64
	for _, e := range l {
		total += e.size
	}
	sort.Slice(l, func(i, j int) bool { return l[i].used.Before(l[j].used) })
	c.mu.Lock()
	defer c.mu.Unlock()
	c.since = 0
	for i, e := range l {
		if total <= c.limit {
			return
		}
		if i == len(l)-1 {
			// The film being watched alone is over the limit: start it afresh.
			if total <= c.limit+c.limit/4 {
				return
			}
		}
		for key, d := range c.files {
			if d.dir == e.dir {
				_ = d.f.Close()
				delete(c.files, key)
			}
		}
		_ = os.RemoveAll(e.dir)
		total -= e.size
	}
}

func (c *diskCache) close() {
	close(c.quit)
	c.flush()
	c.mu.Lock()
	for _, d := range c.files {
		_ = d.f.Close()
	}
	c.files = map[string]*diskFile{}
	c.mu.Unlock()
}
