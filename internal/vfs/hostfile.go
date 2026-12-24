//go:build ios || hosttest

package vfs

import (
	"errors"
	"io"
	"io/fs"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// Files read by a player in this process (the iOS app), past the gateway:
// the bytes go from the block cache straight into the player's buffer. A
// HostFile is one reader with its own position and read-ahead; readers of
// the same file share its connection and its blocks.

// ErrHostCanceled is what a read ended by Cancel returns.
var ErrHostCanceled = errors.New("read canceled")

// hostNet counts what the readers fetched from the network.
var hostNet atomic.Int64

// HostBytesFetched is how many bytes the readers got from servers so far.
func HostBytesFetched() int64 { return hostNet.Load() }

// SetHostMemoryCache sets how much of the files read is kept in memory.
func SetHostMemoryCache(bytes int64) {
	blockCache.Lock()
	blockCacheBytes = max(bytes, 16<<20)
	blockCache.Unlock()
}

type hostSource struct {
	raw     io.ReaderAt
	key     string // "" for a file on this device: read as it is
	size    int64
	release func()
	refs    atomic.Int32
}

func (s *hostSource) unref() {
	if s.refs.Add(-1) == 0 && s.release != nil {
		s.release()
	}
}

type HostFile struct {
	src     *hostSource
	workers int
	slots   chan struct{}

	mu     sync.Mutex
	stop   chan struct{} // closed by Cancel; a new one follows
	closed bool

	// Used by one read at a time.
	rmu   sync.Mutex
	idx   int64 // the block held, -1 none
	data  []byte
	done  func()
	last  int64
	ahead int
}

const hostMaxAhead = 24 // blocks

func newHostFile(src *hostSource, workers int) *HostFile {
	if workers <= 0 {
		workers = 6
	}
	src.refs.Add(1)
	return &HostFile{src: src, workers: workers, slots: make(chan struct{}, workers), stop: make(chan struct{}), idx: -1, last: -2}
}

// OpenHostFile opens itemPath (as MediaItem.Path has it, a server's file
// address, or a local path). workers is how many blocks are read at once.
func OpenHostFile(srv store.MountServer, itemPath string, workers int) (*HostFile, error) {
	switch {
	case strings.HasPrefix(strings.ToLower(itemPath), "smb://"):
		_, p, ok := strings.Cut(itemPath[len("smb://"):], "/")
		if !ok || srv.Protocol != "SMB" {
			return nil, ErrSideUnsupported
		}
		h, err := AcquireSMBHandle(srv, p)
		if err != nil {
			return nil, err
		}
		return newHostFile(&hostSource{raw: h, key: h.key, size: h.Size(), release: h.Release}, workers), nil
	case IsRemoteFS(srv.Protocol) && strings.Contains(itemPath, "://"):
		p, ok := rfsConnPathOf(srv, itemPath)
		if !ok {
			return nil, ErrSideUnsupported
		}
		h, err := AcquireRFSHandle(srv, p)
		if err != nil {
			return nil, err
		}
		return newHostFile(&hostSource{raw: h, key: h.key, size: h.Size(), release: h.Release}, workers), nil
	case strings.HasPrefix(itemPath, "http://") || strings.HasPrefix(itemPath, "https://"):
		r, size, _, err := openHTTPImage(srv, itemPath)
		if err != nil {
			return nil, err
		}
		b, ok := r.(blockReader)
		if !ok {
			return nil, ErrSideUnsupported
		}
		return newHostFile(&hostSource{raw: b.src, key: b.file, size: size}, workers), nil
	}
	f, err := os.Open(itemPath)
	if err != nil {
		return nil, err
	}
	fi, err := f.Stat()
	if err != nil || !fi.Mode().IsRegular() {
		_ = f.Close()
		return nil, ErrSideUnsupported
	}
	return newHostFile(&hostSource{raw: f, size: fi.Size(), release: func() { _ = f.Close() }}, workers), nil
}

// Independent is another reader of the same file, with its own position.
func (f *HostFile) Independent() *HostFile {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.closed {
		return nil
	}
	return newHostFile(f.src, f.workers)
}

func (f *HostFile) Size() int64 { return f.src.size }

// Cancel ends the read under way (it returns ErrHostCanceled at once; the
// block it waited for still arrives in the cache). Later reads work.
func (f *HostFile) Cancel() {
	f.mu.Lock()
	if !f.closed {
		close(f.stop)
		f.stop = make(chan struct{})
	}
	f.mu.Unlock()
}

func (f *HostFile) Close() {
	f.mu.Lock()
	if f.closed {
		f.mu.Unlock()
		return
	}
	f.closed = true
	close(f.stop)
	f.mu.Unlock()
	f.rmu.Lock() // the read under way has returned
	f.drop()
	f.rmu.Unlock()
	f.src.unref()
}

func (f *HostFile) drop() {
	if f.done != nil {
		f.done()
	}
	f.idx, f.data, f.done = -1, nil, nil
}

func (f *HostFile) stopChan() (<-chan struct{}, bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.stop, !f.closed
}

// ReadAt fills p from off; at the end of the file it returns what is left
// and io.EOF.
func (f *HostFile) ReadAt(p []byte, off int64) (int, error) {
	f.rmu.Lock()
	defer f.rmu.Unlock()
	stop, open := f.stopChan()
	if !open {
		return 0, fs.ErrClosed
	}
	if off < 0 {
		return 0, fs.ErrInvalid
	}
	if off >= f.src.size {
		return 0, io.EOF
	}
	if f.src.key == "" {
		return f.src.raw.ReadAt(p, off)
	}
	n := 0
	for n < len(p) && off < f.src.size {
		idx := off / chunkSize
		if idx != f.idx {
			if err := f.load(idx, stop); err != nil {
				if n > 0 {
					return n, nil
				}
				return 0, err
			}
		}
		c := copy(p[n:], f.data[off-idx*chunkSize:])
		n += c
		off += int64(c)
	}
	if n < len(p) {
		return n, io.EOF
	}
	return n, nil
}

type hostBlock struct {
	data []byte
	done func()
	err  error
}

// load makes idx the block held, and reads on ahead of it.
func (f *HostFile) load(idx int64, stop <-chan struct{}) error {
	f.drop()
	if idx == f.last+1 {
		f.ahead = min(max(f.ahead*2, 2), hostMaxAhead)
	} else if idx != f.last {
		f.ahead = 1
	}
	f.last = idx
	got := make(chan hostBlock, 1)
	go func() {
		d, done, err := cachedBlock(f.src.key, idx, f.src.fill(idx))
		got <- hostBlock{d, done, err}
	}()
	f.readAhead(idx)
	select {
	case b := <-got:
		if b.err != nil {
			f.last = -2
			return b.err
		}
		f.idx, f.data, f.done = idx, b.data, b.done
		return nil
	case <-stop:
		go func() {
			if b := <-got; b.err == nil {
				b.done()
			}
		}()
		f.last = -2
		return ErrHostCanceled
	}
}

func (f *HostFile) readAhead(from int64) {
	end := (f.src.size - 1) / chunkSize
	for i := from + 1; i <= min(from+int64(f.ahead), end); i++ {
		if blockKnown(f.src.key, i) {
			continue
		}
		select {
		case f.slots <- struct{}{}:
		default:
			return // busy: the next block asks again
		}
		f.src.refs.Add(1)
		go func(i int64) {
			defer func() { <-f.slots; f.src.unref() }()
			if _, done, err := cachedBlock(f.src.key, i, f.src.fill(i)); err == nil {
				done()
			}
		}(i)
	}
}

// blockKnown reports whether a block is cached or being read.
func blockKnown(file string, idx int64) bool {
	blockCache.Lock()
	defer blockCache.Unlock()
	return blockCache.m[blockKey{file, idx}] != nil
}

// fill reads block idx from the disk cache, else from the server.
func (s *hostSource) fill(idx int64) func([]byte) ([]byte, error) {
	return func(buf []byte) ([]byte, error) {
		base := idx * chunkSize
		buf = buf[:min(int64(chunkSize), s.size-base)]
		d := hostDisk.Load()
		if d != nil && d.get(s.key, idx, buf) {
			return buf, nil
		}
		m, err := s.raw.ReadAt(buf, base)
		if m != len(buf) {
			if err == nil {
				err = io.ErrUnexpectedEOF
			}
			return nil, err
		}
		hostNet.Add(int64(m))
		if d != nil {
			d.put(s.key, s.size, idx, buf)
		}
		return buf, nil
	}
}

/* ---------- Blu-ray folders ---------- */

// HostDiscFile is a file of a disc folder.
type HostDiscFile struct {
	Rel  string `json:"rel"`
	Path string `json:"path"`
	Size int64  `json:"size"`
}

// LocalIsBDMV reports whether dir is a Blu-ray folder on this device.
func LocalIsBDMV(dir string) bool {
	fi, err := os.Stat(filepath.Join(dir, "BDMV", "index.bdmv"))
	return err == nil && fi.Mode().IsRegular()
}

// HostDiscFiles lists what a player needs of the Blu-ray folder at addr.
func HostDiscFiles(srv store.MountServer, addr string) ([]HostDiscFile, error) {
	if !strings.Contains(addr, "://") {
		var out []HostDiscFile
		err := filepath.WalkDir(addr, func(p string, e fs.DirEntry, err error) error {
			if err != nil || e.IsDir() {
				return err
			}
			fi, err := e.Info()
			if err != nil {
				return err
			}
			rel, _ := filepath.Rel(addr, p)
			out = append(out, HostDiscFile{Rel: filepath.ToSlash(rel), Path: p, Size: fi.Size()})
			return nil
		})
		return out, err
	}
	root := strings.TrimRight(addr, "/")
	if strings.EqualFold(root[strings.LastIndexByte(root, '/')+1:], "BDMV") {
		root = root[:strings.LastIndexByte(root, '/')]
	}
	top, err := ListRemote(srv, root)
	if err != nil {
		return nil, err
	}
	var out []HostDiscFile
	add := func(prefix string, l []RemoteFile) {
		for _, e := range l {
			if !e.Dir {
				out = append(out, HostDiscFile{Rel: prefix + e.Rel, Path: e.Addr, Size: e.Size})
			}
		}
	}
	for _, d := range top {
		if !d.Dir || !strings.EqualFold(d.Rel, "BDMV") {
			continue
		}
		l, err := ListRemote(srv, d.Addr)
		if err != nil {
			return nil, err
		}
		add("BDMV/", l)
		var wg sync.WaitGroup
		subs := make([][]RemoteFile, len(l))
		errs := make([]error, len(l))
		for i, s := range l {
			switch strings.ToUpper(s.Rel) {
			case "PLAYLIST", "CLIPINF", "STREAM":
				if s.Dir {
					wg.Add(1)
					go func() { defer wg.Done(); subs[i], errs[i] = ListRemote(srv, s.Addr) }()
				}
			}
		}
		wg.Wait()
		for i, s := range l {
			if errs[i] != nil {
				return nil, errs[i]
			}
			add("BDMV/"+strings.ToUpper(s.Rel)+"/", subs[i])
		}
	}
	if len(out) == 0 {
		return nil, fs.ErrNotExist
	}
	return out, nil
}

/* ---------- The gateway after a suspension ---------- */

// Revive makes the gateway answer again on its address if it doesn't (iOS
// ends the sockets of an app it suspended).
func (g *Gateway) Revive() error {
	hc := &http.Client{Timeout: 700 * time.Millisecond, Transport: &http.Transport{DisableKeepAlives: true}}
	if resp, err := hc.Get(g.BaseURL + "/alive"); err == nil {
		resp.Body.Close()
		return nil
	}
	_ = g.srv.Close()
	addr := strings.TrimPrefix(g.BaseURL, "http://")
	var ln net.Listener
	var err error
	for i := 0; i < 20; i++ {
		if ln, err = net.Listen("tcp", addr); err == nil {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	if err != nil {
		return err
	}
	g.ln = ln
	g.srv = &http.Server{Handler: g.mux, ReadHeaderTimeout: 10 * time.Second}
	srv := g.srv
	go func() { _ = srv.Serve(ln) }()
	return nil
}
