package update

import (
	"cmp"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
)

var (
	// ErrChecksum: the downloaded file is not the one the release published.
	ErrChecksum = errors.New("checksum mismatch")
	// ErrSize: the server has a file of another size, or something else.
	ErrSize = errors.New("unexpected file size")
	// ErrStalled: nothing arrived for a while.
	ErrStalled = errors.New("no data received")

	errSlow = errors.New("slow source")
)

// StatusError is an answer other than the file.
type StatusError int

func (e StatusError) Error() string { return fmt.Sprintf("HTTP %d", int(e)) }

// Progress of a download.
type Progress struct {
	Bytes int64 `json:"bytes"`
	Total int64 `json:"total"`
	// Speed in bytes per second, smoothed.
	Speed float64 `json:"speed"`
}

// Job is a file to download.
type Job struct {
	// URLs are the file's own address, then others that serve the same file
	// (mirrors): they take over when the ones before fail or crawl, and are
	// told nothing about the app.
	URLs []string
	// Part holds what has arrived. A later Get, after a restart too, goes on
	// from there.
	Part string
	// Size is the file's exact size (0: not known); MaxSize stops a runaway
	// download whose size isn't known (0: no limit).
	Size    int64
	MaxSize int64
	SHA256  string
	// OnProgress is called about four times a second; OnVerify before the
	// finished file is hashed.
	OnProgress func(Progress)
	OnVerify   func()
}

// Download fetches url into dst and checks its SHA-256, by way of dst+".part"
// (see Get).
func Download(ctx context.Context, hc *http.Client, url, dst string, size int64, sum string, onProgress func(Progress)) error {
	part := dst + ".part"
	if err := Get(ctx, hc, Job{URLs: []string{url}, Part: part, Size: size, SHA256: sum, OnProgress: onProgress}); err != nil {
		return err
	}
	_ = os.Remove(dst)
	return os.Rename(part, dst)
}

// Get downloads j into j.Part and checks its SHA-256. A line that breaks is
// tried again (HTTP Range) for as long as bytes keep coming, with no limit on
// the whole; what arrived stays for a later call unless its hash is wrong.
func Get(ctx context.Context, hc *http.Client, j Job) error {
	if len(j.URLs) == 0 || !validSHA(j.SHA256) {
		return fmt.Errorf("no SHA-256 for %s", strings.Join(j.URLs, " "))
	}
	for again := true; ; again = false {
		old := fileSize(j.Part) > 0
		used, err := j.collect(ctx, hc)
		if err != nil {
			return err
		}
		if j.OnVerify != nil {
			j.OnVerify()
		}
		got, err := fileSHA256(j.Part)
		if err != nil {
			return err
		}
		if strings.EqualFold(got, j.SHA256) {
			return nil
		}
		_ = os.Remove(j.Part)
		// An older part or a mirror may have spoilt it: once more without.
		if !again || !old && len(used) == 0 {
			return ErrChecksum
		}
		j.URLs = slices.DeleteFunc(slices.Clone(j.URLs), func(u string) bool { return slices.Contains(used, u) })
	}
}

// Replaced in tests.
var (
	// idleTimeout ends a try that receives nothing for this long, from the
	// request on (a third of it while there are other sources to try).
	idleTimeout = 60 * time.Second
	// pauses come before the next try, by the number of tries in a row that
	// brought nothing; after the last one the download fails.
	pauses = []time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second, 15 * time.Second, 15 * time.Second, 15 * time.Second}
	// A source that brings less than slowBytes in slowWindow is left for the
	// next one, once.
	slowWindow       = 60 * time.Second
	slowBytes  int64 = 1 << 20
)

// goodRun is what a try has to bring for its source to be asked again
// however often it breaks off.
const goodRun = 256 << 10

type source struct {
	url    string
	mirror bool
	bad    int  // tries in a row that brought little
	timed  bool // left once for being slow, at rate
	rate   float64
}

// goneError: this source won't have the file on another try either.
type goneError struct{ error }

func (e goneError) Unwrap() error { return e.error }

// fileError: the part can't be written.
type fileError struct{ error }

func (e fileError) Unwrap() error { return e.error }

// collect fills j.Part from the sources and returns the mirrors that gave
// some of it.
func (j *Job) collect(ctx context.Context, hc *http.Client) (used []string, err error) {
	var live []*source
	for i, u := range j.URLs {
		live = append(live, &source{url: u, mirror: i > 0})
	}
	var ownErr error // what the file's own address said last
	best, dry, i := fileSize(j.Part), 0, 0
	for {
		at := fileSize(j.Part)
		if j.Size > 0 && at > j.Size {
			_ = os.Remove(j.Part)
			at = 0
		}
		if j.Size > 0 && at == j.Size {
			return used, nil
		}
		s := live[i]
		begin := time.Now()
		err := j.try(ctx, hc, s, at, len(live) > 1)
		now := fileSize(j.Part)
		if s.mirror && now > 0 && now != at && !slices.Contains(used, s.url) {
			used = append(used, s.url)
		}
		if err == nil {
			return used, nil
		}
		if ctx.Err() != nil {
			return used, ctx.Err()
		}
		if errors.As(err, &fileError{}) {
			return used, err
		}
		if !s.mirror {
			ownErr = err
		}
		// A dead HTTP/2 connection would be taken again.
		hc.CloseIdleConnections()
		if now > best {
			best, dry = now, 0
		} else {
			dry++
		}
		if errors.As(err, &goneError{}) {
			live = slices.Delete(live, i, i+1)
			if len(live) == 0 {
				return used, cmp.Or(ownErr, err)
			}
			i %= len(live)
			continue
		}
		if dry > len(pauses) {
			return used, cmp.Or(ownErr, err)
		}
		if s.bad++; now-at >= goodRun {
			s.bad = 0
		}
		switch {
		case err == errSlow:
			s.timed, s.rate = true, float64(now-at)/time.Since(begin).Seconds()
			i = (i + 1) % len(live)
			if !slices.ContainsFunc(live, func(x *source) bool { return !x.timed }) {
				// All of them crawl: stay with the least slow one.
				i = slices.Index(live, slices.MaxFunc(live, func(a, b *source) int { return cmp.Compare(a.rate, b.rate) }))
			}
			continue
		case now <= at || s.bad > 1:
			s.bad = 0
			i = (i + 1) % len(live)
		}
		select {
		case <-ctx.Done():
			return used, ctx.Err()
		case <-time.After(pauses[max(dry-1, 0)]):
		}
	}
}

// try asks one source for the rest of the file.
func (j *Job) try(ctx context.Context, hc *http.Client, s *source, offset int64, others bool) error {
	wait := idleTimeout
	if others {
		wait /= 3
	}
	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)
	idle := time.AfterFunc(wait, func() { cancel(ErrStalled) })
	defer idle.Stop()
	err := j.fetch(ctx, hc, s, offset, others, func() { idle.Reset(wait) })
	if err != nil && context.Cause(ctx) == ErrStalled {
		return ErrStalled
	}
	return err
}

func (j *Job) fetch(ctx context.Context, hc *http.Client, s *source, offset int64, others bool, alive func()) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, s.url, nil)
	if err != nil {
		return goneError{err}
	}
	if !s.mirror {
		req.Header.Set("User-Agent", "MyPlayerGO/"+buildinfo.Version)
	}
	req.Header.Set("Accept", "application/octet-stream")
	req.Header.Set("Accept-Encoding", "identity")
	if offset > 0 {
		req.Header.Set("Range", "bytes="+strconv.FormatInt(offset, 10)+"-")
	}
	resp, err := hc.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	total := int64(-1)
	switch code := resp.StatusCode; {
	case code == http.StatusPartialContent:
		from, all, ok := contentRange(resp.Header.Get("Content-Range"))
		if !ok || from != offset {
			return goneError{errors.New("wrong Content-Range")}
		}
		total = all
	case code == http.StatusOK:
		// No resume from this server: start over.
		offset, total = 0, resp.ContentLength
	case code == http.StatusRequestedRangeNotSatisfiable && offset > 0:
		if j.Size <= 0 {
			return nil // complete already, or bad: the checksum decides
		}
		_ = os.Remove(j.Part)
		return StatusError(code)
	case code >= 500, code == http.StatusRequestTimeout, code == http.StatusTooManyRequests:
		return StatusError(code)
	default:
		return goneError{StatusError(code)}
	}
	// An error page, or another file. What a mirror sends has to say its size.
	if strings.HasPrefix(resp.Header.Get("Content-Type"), "text/html") || s.mirror && total <= 0 {
		return goneError{ErrSize}
	}
	limit := cmp.Or(j.Size, j.MaxSize)
	if j.Size > 0 && total > 0 && total != j.Size || limit > 0 && total > limit {
		return goneError{ErrSize}
	}

	// Written at its place, not appended: two windows downloading the same
	// file write the same bytes.
	f, err := os.OpenFile(j.Part, os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return fileError{err}
	}
	defer f.Close()
	if offset == 0 {
		if err := f.Truncate(0); err != nil {
			return fileError{err}
		}
	}
	if total <= 0 {
		total = j.Size
	}

	done := offset
	var speed float64
	lastT, lastB := time.Now(), done
	report := func(force bool) {
		if j.OnProgress == nil {
			return
		}
		dt := time.Since(lastT).Seconds()
		if !force && dt < 0.25 {
			return
		}
		if dt > 0 {
			inst := float64(done-lastB) / dt
			if speed == 0 {
				speed = inst
			} else {
				speed = speed*0.7 + inst*0.3
			}
		}
		lastT, lastB = time.Now(), done
		j.OnProgress(Progress{Bytes: done, Total: total, Speed: speed})
	}
	report(true)
	slowT, slowB := time.Now(), done
	buf := make([]byte, 256<<10)
	for {
		n, rerr := resp.Body.Read(buf)
		if n > 0 {
			alive()
			if limit > 0 && done+int64(n) > limit {
				f.Close()
				_ = os.Remove(j.Part)
				return goneError{ErrSize}
			}
			if _, werr := f.WriteAt(buf[:n], done); werr != nil {
				return fileError{werr}
			}
			done += int64(n)
			report(false)
		}
		if rerr == io.EOF {
			break
		}
		if rerr != nil {
			return rerr
		}
		if time.Since(slowT) > slowWindow {
			if others && !s.timed && done-slowB < slowBytes {
				return errSlow
			}
			slowT, slowB = time.Now(), done
		}
	}
	report(true)
	if total > 0 && done < total {
		return io.ErrUnexpectedEOF
	}
	return nil
}

// contentRange reads "bytes 100-999/1000" (total -1 for "/*").
func contentRange(h string) (from, total int64, ok bool) {
	span, all, ok := strings.Cut(strings.TrimPrefix(h, "bytes "), "/")
	first, _, dash := strings.Cut(span, "-")
	from, err := strconv.ParseInt(first, 10, 64)
	if !ok || !dash || err != nil {
		return 0, 0, false
	}
	if all == "*" {
		return from, -1, true
	}
	total, err = strconv.ParseInt(all, 10, 64)
	return from, total, err == nil
}

func fileSize(path string) int64 {
	fi, err := os.Stat(path)
	if err != nil {
		return 0
	}
	return fi.Size()
}

func fileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// FileSHA256 hashes a file (the helper checks the installer again before
// running it).
func FileSHA256(path string) (string, error) { return fileSHA256(path) }
