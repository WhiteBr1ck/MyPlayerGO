package mpv

import (
	"path"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 音量均衡: quiet dialogue louder, loud effects quieter (ffmpeg's dynaudnorm,
// which raises and lowers slowly, so nothing pumps). On a clip with speech at
// -45 dB and effects at -11 dB "on" leaves about half of the distance and
// "strong" 7 dB. Films only: music keeps its dynamics. Bitstream passthrough
// takes no filters.

const levelingLabel = "@mpgleveling"

var levelings = map[string]string{
	"on":     "dynaudnorm=f=250:g=11:p=0.9:m=6:r=0.2",
	"strong": "dynaudnorm=f=200:g=9:p=0.9:m=12:r=0.15",
}

// IsLeveling says whether mode is one ("" is off).
func IsLeveling(mode string) bool { return mode == "" || levelings[mode] != "" }

func levelingFilter(mode string) string { return levelingLabel + ":lavfi=[" + levelings[mode] + "]" }

// levelingFor is the mode req plays with.
func levelingFor(s store.SoftwareSettings, req PlayRequest) string {
	p := req.DisplayPath
	if p == "" {
		p = req.Path
	}
	if levelings[s.AudioLeveling] == "" || vfs.IsAudioFile(path.Base(strings.ReplaceAll(p, `\`, "/"))) {
		return ""
	}
	return s.AudioLeveling
}

// ApplyLeveling gives mpv the filter the settings and the file ask for.
func (c *Controller) ApplyLeveling() {
	if c.store == nil {
		return
	}
	s := c.store.Snapshot().Settings
	c.mu.Lock()
	want := levelingFor(s, c.currentReq)
	if c.passthrough {
		want = ""
	}
	same := want == c.leveled
	c.leveled, c.levelMode = want, s.AudioLeveling
	c.dirty = true
	c.mu.Unlock()
	if same {
		return
	}
	_ = c.send("af", "remove", levelingLabel)
	if want != "" {
		_ = c.send("af", "add", levelingFilter(want))
	}
}

// startVolume is the volume a new player starts at: the one it was left at.
func startVolume(s store.SoftwareSettings) int {
	if s.PlayerVolume < 1 || s.PlayerVolume > 150 {
		return 100
	}
	return s.PlayerVolume
}

// SetLoopAB plays between two points over and over; -1 takes one away.
func (c *Controller) SetLoopAB(from, to float64) error {
	val := func(v float64) any {
		if v < 0 {
			return "no"
		}
		return v
	}
	if from >= 0 && to >= 0 && to < from {
		from, to = to, from
	}
	_ = c.send("set_property", "ab-loop-a", val(from))
	err := c.send("set_property", "ab-loop-b", val(to))
	if from >= 0 && to >= 0 {
		// Past the end by the time it is set, mpv would play on.
		err = c.send("seek", from, "absolute+exact")
	}
	c.mu.Lock()
	c.snap.LoopA, c.snap.LoopB = max(-1, from), max(-1, to)
	c.dirty = true
	c.mu.Unlock()
	return err
}

// SetSleep shows when playback will stop (the caller stops it).
func (c *Controller) SetSleep(at int64, atEnd bool) {
	c.mu.Lock()
	c.sleepAt, c.sleepEnd = at, atEnd
	c.dirty = true
	c.mu.Unlock()
}

// SleepsAtEnd says that playback stops once this file ends.
func (c *Controller) SleepsAtEnd() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.sleepEnd
}
