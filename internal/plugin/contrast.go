package plugin

import (
	"math"
	"strconv"
)

// The app's --ink-1 and --ink-2 (frontend/src/styles/tokens.css; a test
// keeps them the same).
var (
	lightInk = [2]string{"#16181d", "#555b67"}
	darkInk  = [2]string{"#eeeff2", "#a3a8b3"}
)

// luminance is a #rrggbb colour's relative luminance (WCAG 2).
func luminance(hex string) float64 {
	v, _ := strconv.ParseUint(hex[1:], 16, 32)
	ch := func(shift uint) float64 {
		s := float64(v>>shift&0xFF) / 255
		if s <= 0.04045 {
			return s / 12.92
		}
		return math.Pow((s+0.055)/1.055, 2.4)
	}
	return 0.2126*ch(16) + 0.7152*ch(8) + 0.0722*ch(0)
}

// contrast is the contrast ratio of two colours (1..21).
func contrast(a, b string) float64 {
	x, y := luminance(a), luminance(b)
	return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

// floor1 cuts to one decimal: a ratio just short of the limit doesn't read
// as the limit.
func floor1(v float64) float64 { return math.Floor(v*10) / 10 }
