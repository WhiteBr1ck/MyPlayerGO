package mpv

import (
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

/*
 * XeSS 插帧: Intel XeSS Frame Generation in mpv's filter chain, on any
 * vendor's card with Shader Model 6.4, twice the film's rate. It goes the way
 * of NVIDIA AI 插帧 (nvidia_vfg.go): the same filter, started with another
 * script, and a program of its own (build/tools/xefg) that alone loads
 * Intel's libraries, which are in the extension.
 */

const xessWorker = "xefg-worker.exe"

// XessInterpDir is the extension's folder.
func XessInterpDir(dataDir string) string {
	return filepath.Join(dataDir, "extensions", "xess-interp")
}

// XessWorker is the program that runs Intel's libraries.
func XessWorker(dataDir string) string { return filepath.Join(XessInterpDir(dataDir), xessWorker) }

// XessInterpValid checks the extension's files.
func XessInterpValid(dir string) bool {
	return runtime.GOOS == "windows" && filesPresent(dir, append([]string{
		xessWorker, "xefg.vpy", filepath.Join("intel", "libxess_fg.dll"), filepath.Join("intel", "libxell.dll"), filepath.Join("intel", "LICENSE.txt"),
	}, vapourFiles...))
}

// XessInterpReady says everything XeSS 插帧 needs is on disk.
func XessInterpReady(dataDir string) bool { return XessInterpValid(XessInterpDir(dataDir)) }

// madeByWorker says an interpolation is one of the filter's, whose frames
// come from a program of its own ("nvidia:2", "xess:2").
func madeByWorker(mode string) bool {
	return strings.HasPrefix(mode, "nvidia:") || isXess(mode)
}

func isXess(mode string) bool { return strings.HasPrefix(mode, "xess:") }

// workerReady says what a mode of the filter's needs is there.
func workerReady(dataDir, mode string) bool {
	if isXess(mode) {
		return XessInterpReady(dataDir)
	}
	return NvidiaInterpReady(dataDir)
}

/* ---------- A card that can't keep up ---------- */

// Nothing says so when the worker is too slow or gives up: mpv drops frames,
// or the filter goes on repeating the film's own. The watch looks for both.
const (
	watchWindow  = time.Second
	watchWarmup  = 5 * time.Second  // the first frames after a start or a seek
	watchSlow    = 5                // windows in a row
	watchDropped = 0.1              // of the frames shown
	watchStart   = 25 * time.Second // the worker's own limit is 20
)

// lateWatch follows one interpolation while it is in place.
type lateWatch struct {
	placed time.Time // when it was put in place, or went on after a pause
	at     time.Time // the window's start, with the frames dropped by then
	drops  float64
	bad    int
	// ran: the worker was up; gone: windows in a row without it since.
	ran  bool
	gone int
}

// see takes mpv's count of dropped frames. steady: the film plays, no seek
// and no wait for data. shown is how many frames a second there should be,
// runs whether the worker is up. It returns "slow", "failed", or "".
func (w *lateWatch) see(now time.Time, drops, shown float64, steady bool, runs func() bool) string {
	if !steady || w.placed.IsZero() {
		*w = lateWatch{placed: now}
		return ""
	}
	if now.Sub(w.placed) < watchWarmup {
		return ""
	}
	if w.at.IsZero() || drops < w.drops {
		w.at, w.drops = now, drops
		return ""
	}
	took := now.Sub(w.at)
	if took < watchWindow {
		return ""
	}
	if shown > 0 && (drops-w.drops)/took.Seconds() > shown*watchDropped {
		w.bad++
	} else {
		w.bad = 0
	}
	w.at, w.drops = now, drops
	if w.bad >= watchSlow {
		return "slow"
	}
	switch {
	case runs():
		w.ran, w.gone = true, 0
	case w.ran:
		// It is started again after a failure, but not for ever: taking too
		// long for a frame counts as one.
		if w.gone++; w.gone >= watchSlow {
			return "slow"
		}
	case now.Sub(w.placed) > watchStart:
		return "failed"
	}
	return ""
}

// xessOff is why XeSS isn't used although it is chosen.
type xessOff struct {
	failed bool
	// load is the least a film asked of the card (pixels a second) that was
	// too much for it; 0: none yet.
	load float64
	// film is the one there wasn't the memory for.
	film string
}

// xessMore is what a film of so many pixels takes beyond the one XeSS is at
// already (0: none).
func xessMore(was, pixels float64) uint64 {
	switch {
	case was <= 0:
		return xessMemory(pixels)
	case pixels > was:
		return xessMemory(pixels) - xessMemory(was)
	}
	return 0
}

// xessMemory is what XeSS takes for a film of so many pixels, in bytes: the
// filter's frames, the worker and the card's share (1.9 GB more at 1080p and
// 3 GB at 4K were measured), with something left over. Without it graphics
// drivers fail, and the player with them.
func xessMemory(pixels float64) uint64 { return uint64(1.5e9 + 400*pixels) }

// why is "failed", "slow" or "" for a film that asks this much.
func (x xessOff) why(load float64) string {
	switch {
	case x.failed:
		return "failed"
	case x.load > 0 && load > x.load*0.9:
		return "slow"
	}
	return ""
}

// watchXess says whether XeSS goes on for a film of so many pixels and frames
// a second (its own, as played): its mode, or "" and why not. r.mu is held.
func (c *Controller) watchXess(r *enhRun, cc *cmdConn, mode string, pixels, fps float64) (string, string) {
	load, shown := pixels*fps, fps*2
	if why := r.off.why(load); why != "" {
		return "", why
	}
	was := r.xessPixels
	if !isXess(r.interp) {
		was = 0
	}
	if was != pixels {
		// Just chosen, or the next film has another size.
		c.mu.Lock()
		film := c.snap.Path
		c.mu.Unlock()
		if r.off.film == film && film != "" {
			return "", "memory"
		}
		if free, ok := winx.FreeMemory(); ok && free < xessMore(was, pixels) {
			r.off.film = film
			c.Notify(i18n.T("mpv.interp.xessMemory"))
			return "", "memory"
		}
		r.xessPixels = pixels
	}
	if !isXess(r.interp) {
		return mode, ""
	}
	raw, err := cc.call(time.Second, "get_property", "frame-drop-count")
	if err != nil {
		return mode, ""
	}
	c.mu.Lock()
	s := &c.snap
	steady := s.Playing && !s.Seeking && !s.Loading && !s.Buffering
	c.mu.Unlock()
	switch why := r.late.see(time.Now(), rawFloat(raw), shown, steady, func() bool { return c.workerRuns(mode) }); why {
	case "slow":
		r.off.load = load
		c.Notify(i18n.T("mpv.interp.xessSlow"))
		return "", why
	case "failed":
		r.off.failed = true
		c.Notify(i18n.T("mpv.interp.xessFailed"))
		return "", why
	}
	return mode, ""
}

// setInterpOff tells the pages why the interpolation chosen isn't at work.
func (c *Controller) setInterpOff(why string) {
	c.mu.Lock()
	if c.snap.InterpOff != why {
		c.snap.InterpOff, c.dirty = why, true
	}
	c.mu.Unlock()
}

// workerRuns says the program for a mode is up. The filter shows the film's
// own frames again without it, at the same doubled rate.
func (c *Controller) workerRuns(mode string) bool {
	c.mu.Lock()
	pid := 0
	if c.cmd != nil && c.cmd.Process != nil {
		pid = c.cmd.Process.Pid
	}
	c.mu.Unlock()
	name := nvidiaWorker
	if isXess(mode) {
		name = xessWorker
	}
	return pid != 0 && winx.HasChild(pid, name)
}
