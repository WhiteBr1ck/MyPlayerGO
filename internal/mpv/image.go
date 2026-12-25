package mpv

import (
	"math"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// imageOpts are the per-file options of a picture: it stays until the next,
// in its own size when it is smaller than the window, untouched by what the
// user set for films (a forced ratio, cropping).
func imageOpts(req PlayRequest) []string {
	if !vfs.IsImageFile(req.Path) {
		return nil
	}
	return append([]string{
		"image-display-duration=inf", "loop-file=inf", "hwdec=no", "sub-auto=no", "stop-screensaver=no",
		"video-unscaled=downscale-big", "keepaspect=yes", "panscan=0", "video-aspect-override=no",
	}, req.SourceOpts...)
}

// Announce shows a picture as on its way while it is made ready.
func (c *Controller) Announce(req PlayRequest) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.snap.Running {
		c.snap.Loading, c.snap.Error = true, ""
		c.snap.Title, c.snap.Path = req.Title, req.Path
		c.dirty = true
	}
}

// Fail shows why a file can't be shown, before mpv has seen it.
func (c *Controller) Fail(req PlayRequest, msg string) {
	c.mu.Lock()
	c.snap.Loading, c.snap.Error = false, msg
	c.snap.Title, c.snap.Path = req.Title, req.Path
	c.dirty = true
	c.mu.Unlock()
	c.flushNow()
}

// ImageView is how a picture lies in the window: Zoom in powers of two over
// its first size, PanX and PanY in parts of its size as shown, Rotate the
// quarter turns to the right.
type ImageView struct {
	Zoom   float64 `json:"zoom"`
	PanX   float64 `json:"panX"`
	PanY   float64 `json:"panY"`
	Rotate int     `json:"rotate"`
}

// SetImageView lays out the picture shown. The next file starts plain: the
// options are the file's own. Only what changed is sent, so that mpv draws
// one picture for a step, not four.
func (c *Controller) SetImageView(v ImageView) error {
	in := func(x, lim float64) float64 {
		if math.IsNaN(x) {
			return 0
		}
		return min(lim, max(-lim, x))
	}
	v = ImageView{Zoom: in(v.Zoom, 8), PanX: in(v.PanX, 3), PanY: in(v.PanY, 3), Rotate: (v.Rotate%4 + 4) % 4}
	c.mu.Lock()
	if !vfs.IsImageFile(c.snap.Path) || c.snap.Loading {
		c.mu.Unlock()
		return nil
	}
	was := c.imageView
	c.imageView = v
	if c.snap.ImageTurn != v.Rotate {
		c.snap.ImageTurn, c.dirty = v.Rotate, true
	}
	c.mu.Unlock()
	for _, o := range []struct {
		name string
		on   bool
		v    any
	}{
		{"video-rotate", was.Rotate != v.Rotate, v.Rotate * 90},
		{"video-pan-x", was.PanX != v.PanX, v.PanX},
		{"video-pan-y", was.PanY != v.PanY, v.PanY},
		{"video-zoom", was.Zoom != v.Zoom, v.Zoom},
	} {
		if !o.on {
			continue
		}
		if err := c.send("set_property", "file-local-options/"+o.name, o.v); err != nil {
			return err
		}
	}
	return nil
}
