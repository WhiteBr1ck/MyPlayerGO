package service

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/jxr"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/streamua"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// Pictures made ready for mpv: those of a network place are copied here
// first, JPEG XR is turned into something mpv reads, and the ones next to
// the picture shown are prepared ahead, so that turning the pages waits for
// nothing but mpv's own reading.

const (
	pictureCap  = 800 << 20 // kept on disk
	pictureRead = 1 << 30   // read at most of one
)

type readyImage struct {
	done chan struct{}
	file string // what mpv opens, "" the picture itself
	opts []string
	// light of an HDR one
	pq       bool
	max, avg float64
	size     int64
	used     time.Time
	err      error
}

type pictureStore struct {
	mu   sync.Mutex
	dir  string
	all  map[string]*readyImage
	stop context.CancelFunc // of what is being prepared ahead
}

func (a *AppAPI) startPictures() {
	root := filepath.Join(os.TempDir(), "myplayergo-pictures")
	// What a player that didn't end properly left behind.
	if old, err := os.ReadDir(root); err == nil {
		for _, e := range old {
			if fi, err := e.Info(); err == nil && time.Since(fi.ModTime()) > 24*time.Hour {
				_ = os.RemoveAll(filepath.Join(root, e.Name()))
			}
		}
	}
	a.pictures = &pictureStore{dir: filepath.Join(root, fmt.Sprint(os.Getpid())), all: map[string]*readyImage{}}
}

func (a *AppAPI) closePictures() {
	if p := a.pictures; p != nil {
		p.mu.Lock()
		if p.stop != nil {
			p.stop()
		}
		p.mu.Unlock()
		_ = os.RemoveAll(p.dir)
	}
}

// readyPicture says what mpv is to open for req, a picture whose address is
// resolved.
func (a *AppAPI) readyPicture(ctx context.Context, req mpv.PlayRequest) (mpv.PlayRequest, error) {
	convert := vfs.IsJXR(req.Path)
	if a.pictures == nil || !convert && !farAway(req.Path) {
		return req, nil
	}
	p, err := a.pictures.get(ctx, req.Path, convert)
	if err != nil {
		if convert {
			return req, err
		}
		return req, nil // mpv may read it by itself
	}
	req.Source, req.SourceOpts = p.file, p.opts
	req.SourcePQ, req.SourceMax, req.SourceAvg = p.pq, p.max, p.avg
	return req, nil
}

// farAway: reading it takes a network.
func farAway(p string) bool {
	return strings.HasPrefix(p, "http://") || strings.HasPrefix(p, "https://") || winx.OnNetwork(p)
}

func (s *pictureStore) get(ctx context.Context, src string, convert bool) (*readyImage, error) {
	for {
		s.mu.Lock()
		p := s.all[src]
		if p == nil {
			break
		}
		p.used = time.Now()
		s.mu.Unlock()
		select {
		case <-p.done:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
		if p.err == nil {
			return p, nil
		}
		// Given up while it was only prepared ahead: now it is wanted.
		if !errors.Is(p.err, context.Canceled) || ctx.Err() != nil {
			return nil, p.err
		}
	}
	p := &readyImage{done: make(chan struct{}), used: time.Now()}
	s.all[src] = p
	s.mu.Unlock()
	p.err = s.make(ctx, p, src, convert)
	s.mu.Lock()
	if p.err != nil {
		delete(s.all, src)
	}
	close(p.done)
	s.trim(src)
	s.mu.Unlock()
	return p, p.err
}

func (s *pictureStore) make(ctx context.Context, p *readyImage, src string, convert bool) error {
	raw, err := readPicture(ctx, src)
	if err != nil {
		return err
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := os.MkdirAll(s.dir, 0o755); err != nil {
		return err
	}
	sum := sha1.Sum([]byte(src))
	name := filepath.Join(s.dir, hex.EncodeToString(sum[:8]))
	if !convert {
		file := name + strings.ToLower(filepath.Ext(fileOf(src)))
		p.file, p.size = file, int64(len(raw))
		return os.WriteFile(file, raw, 0o644)
	}
	im, err := jxr.Decode(raw)
	if err != nil {
		return err
	}
	f, err := os.Create(name + ".tiff")
	if err != nil {
		return err
	}
	light, err := im.WriteTIFF(f)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		_ = os.Remove(f.Name())
		return err
	}
	p.file = f.Name()
	if fi, err := os.Stat(p.file); err == nil {
		p.size = fi.Size()
	}
	if im.HDR {
		p.pq, p.max, p.avg = true, light.Max, light.Avg
		p.opts = []string{fmt.Sprintf("vf-append=format:gamma=pq:primaries=bt.2020:colormatrix=rgb:colorlevels=full:max_cll=%.0f:max_fall=%.0f", max(1, light.Max), max(1, light.Avg))}
	}
	return nil
}

// trim drops the ones not used for longest. keep stays, and what came or
// was shown within the last seconds: mpv may still be reading it.
func (s *pictureStore) trim(keep string) {
	for {
		var total int64
		oldest := ""
		for k, p := range s.all {
			select {
			case <-p.done:
			default:
				continue
			}
			total += p.size
			if k != keep && time.Since(p.used) > 5*time.Second && (oldest == "" || p.used.Before(s.all[oldest].used)) {
				oldest = k
			}
		}
		if total <= pictureCap || oldest == "" {
			return
		}
		_ = os.Remove(s.all[oldest].file)
		delete(s.all, oldest)
	}
}

var pictureHTTP = &http.Client{Timeout: 3 * time.Minute, Transport: streamua.Transport{}}

func readPicture(ctx context.Context, src string) ([]byte, error) {
	if !strings.HasPrefix(src, "http://") && !strings.HasPrefix(src, "https://") {
		f, err := os.Open(src)
		if err != nil {
			return nil, err
		}
		defer f.Close()
		return io.ReadAll(io.LimitReader(ctxReader{ctx, f}, pictureRead))
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, src, nil)
	if err != nil {
		return nil, err
	}
	resp, err := pictureHTTP.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return nil, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	return io.ReadAll(io.LimitReader(resp.Body, pictureRead))
}

type ctxReader struct {
	ctx context.Context
	r   io.Reader
}

func (c ctxReader) Read(b []byte) (int, error) {
	if err := c.ctx.Err(); err != nil {
		return 0, err
	}
	return c.r.Read(b[:min(len(b), 1<<20)])
}

// preparePictures makes the pictures around the one shown ready: the next
// two, then the one before.
func (a *AppAPI) preparePictures() {
	s := a.pictures
	if s == nil {
		return
	}
	p := playing
	p.mu.Lock()
	var around []PlaylistItem
	if p.queued == nil && p.at >= 0 && p.at < len(p.items) && vfs.IsImageFile(p.items[p.at].Path) {
		for _, d := range []int{1, -1, 2} {
			if i := p.step(d); i >= 0 {
				around = append(around, p.items[i])
			}
		}
	}
	p.mu.Unlock()
	ctx, cancel := context.WithCancel(context.Background())
	s.mu.Lock()
	if s.stop != nil {
		s.stop()
	}
	s.stop = cancel
	s.mu.Unlock()
	go func() {
		defer cancel()
		for _, it := range around {
			if ctx.Err() != nil {
				return
			}
			req, _ := a.localCopy(mpv.PlayRequest{Path: it.Path, ServerID: it.ServerID, MediaID: it.MediaID})
			req, err := a.resolvePlayable(req)
			if err != nil {
				continue
			}
			if r, err := a.readyPicture(ctx, req); err == nil && r.Source == "" && !strings.Contains(req.Path, "://") {
				// On this PC: once through the system's file cache.
				if f, err := os.Open(req.Path); err == nil {
					_, _ = io.Copy(io.Discard, io.LimitReader(ctxReader{ctx, f}, 256<<20))
					f.Close()
				}
			}
		}
	}()
}
