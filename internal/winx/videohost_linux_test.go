//go:build linux

package winx

import "testing"

func TestSurfaceRect(t *testing.T) {
	for _, c := range []struct {
		pw, ph     int32
		scale      float64
		in         Insets
		x, y, w, h int32
	}{
		{1280, 780, 1, Insets{Top: 50, Bottom: 92}, 0, 50, 1280, 638},
		// A scale factor of 2: X11's pixels, the page's insets.
		{2560, 1560, 2, Insets{Top: 50, Right: 300.5, Bottom: 92}, 0, 100, 1959, 1276},
		{1920, 1080, 1, Insets{}, 0, 0, 1920, 1080},
		// Smaller than the bars: X11 has no empty windows.
		{100, 60, 1, Insets{Top: 50, Bottom: 92}, 0, 50, 100, 1},
	} {
		if x, y, w, h := surfaceRect(c.pw, c.ph, c.scale, c.in); x != c.x || y != c.y || w != c.w || h != c.h {
			t.Errorf("%+v: %d,%d %dx%d", c, x, y, w, h)
		}
	}
}
