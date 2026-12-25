package mpv

import (
	"strconv"
	"testing"
)

// HDR 分析's panels make room for the islands, not for a card or menu
// floating over the picture; the blur still covers both.
func TestIslandBlurPadsIgnoreFloats(t *testing.T) {
	c := &Controller{}
	opt := func(k string) float64 {
		v, err := strconv.ParseFloat(c.shOpts[k], 64)
		if err != nil {
			t.Fatalf("%s: %q", k, c.shOpts[k])
		}
		return v
	}
	card := []float64{0.70, 0.40, 0.28, 0.45, 0.02, 1}  // a card above the bottom bar
	bar := []float64{0.05, 0.88, 0.90, 0.10, 0.03, 1}   // the bottom bar's island
	title := []float64{0.05, 0.02, 0.30, 0.06, 0.03, 1} // a top island
	rects := append(append(append([]float64{}, card...), bar...), title...)

	_ = c.sendIslandBlur(IslandBlur{Mode: "show", Rects: rects, Floats: 1, Level: 1}, osdDims{})
	if got := opt("haPadB"); got < 0.119 || got > 0.121 {
		t.Errorf("haPadB = %v, want the bar's 0.12 (not the card's)", got)
	}
	if got := opt("haPadT"); got < 0.079 || got > 0.081 {
		t.Errorf("haPadT = %v, want the top island's 0.08", got)
	}
	// The card's rows are blurred: the skipped band ends above it.
	if got := opt("ibS1"); got > 0.40 {
		t.Errorf("ibS1 = %v, want at most the card's top 0.40", got)
	}

	// Without floats every rectangle is an island (older pages).
	_ = c.sendIslandBlur(IslandBlur{Mode: "show", Rects: rects, Level: 1}, osdDims{})
	if got := opt("haPadB"); got < 0.399 {
		t.Errorf("haPadB = %v, want the card's room (capped at 0.4)", got)
	}

	// Only floats (the windowed popup layer): no room kept.
	_ = c.sendIslandBlur(IslandBlur{Mode: "show", Rects: card, Floats: 1, Level: 1}, osdDims{})
	if opt("haPadB") != 0 || opt("haPadT") != 0 {
		t.Errorf("floats alone: haPadT %v, haPadB %v, want 0", opt("haPadT"), opt("haPadB"))
	}
	if got := opt("ibS1"); got > 0.40 {
		t.Errorf("floats alone: ibS1 = %v, want at most the card's top 0.40", got)
	}

	// The Mac's page blurs by itself: no blur here, but room for the bars.
	_ = c.sendIslandBlur(IslandBlur{Mode: "show", Rects: append(append([]float64{}, bar...), title...), Level: 0}, osdDims{})
	if got := opt("ibOn"); got != 0 {
		t.Errorf("room only: ibOn = %v, want 0", got)
	}
	if b, t2 := opt("haPadB"), opt("haPadT"); b < 0.119 || b > 0.121 || t2 < 0.079 || t2 > 0.081 {
		t.Errorf("room only: haPadB %v, haPadT %v, want 0.12 and 0.08", b, t2)
	}
}

// A picture larger than the window (zoomed in, or filling it) reaches past
// its edges: the hook sees the window's part, where the islands stay put.
func TestIslandBlurOnZoomedPicture(t *testing.T) {
	c := &Controller{}
	bar := []float64{0.05, 0.88, 0.90, 0.10, 0.03, 1}
	for _, d := range []osdDims{
		{W: 1920, H: 1080, ML: -6000, MR: -4000, MT: -3000, MB: -3500},
		{W: 1920, H: 1080, MT: -140, MB: -140},
	} {
		_ = c.sendIslandBlur(IslandBlur{Mode: "show", Rects: bar, Level: 1}, d)
		for i, k := range []string{"x", "y", "w", "h", "r"} {
			if got, _ := strconv.ParseFloat(c.shOpts["ib0"+k], 64); got != bar[i] {
				t.Errorf("%+v: %s = %v, want %v", d, k, got, bar[i])
			}
		}
	}
}
