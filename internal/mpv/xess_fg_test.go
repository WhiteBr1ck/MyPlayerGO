package mpv

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestLateWatch(t *testing.T) {
	// play runs ticks of half a second; dropped is the frames lost a second.
	play := func(w *lateWatch, at *time.Time, drops *float64, sec int, dropped float64, steady, runs bool) (string, int) {
		for i := 1; i <= sec*2; i++ {
			*at = at.Add(500 * time.Millisecond)
			*drops += dropped / 2
			if why := w.see(*at, *drops, 48, steady, func() bool { return runs }); why != "" {
				return why, i / 2
			}
		}
		return "", sec
	}
	at, drops := time.Unix(1700000000, 0), 100.0
	var w lateWatch
	if why, _ := play(&w, &at, &drops, 60, 2, true, true); why != "" {
		t.Fatalf("a few lost frames: %q", why)
	}
	// A hiccup of three seconds, then well again, over and over.
	for range 5 {
		if why, _ := play(&w, &at, &drops, 3, 30, true, true); why != "" {
			t.Fatalf("a hiccup: %q", why)
		}
		play(&w, &at, &drops, 3, 0, true, true)
	}
	if why, sec := play(&w, &at, &drops, 30, 35, true, true); why != "slow" || sec > 7 {
		t.Fatalf("too slow: %q after %d s", why, sec)
	}
	// Seeks and pauses begin anew.
	w = lateWatch{}
	for range 10 {
		play(&w, &at, &drops, 1, 40, false, true)
		if why, _ := play(&w, &at, &drops, 4, 40, true, true); why != "" {
			t.Fatalf("while seeking: %q", why)
		}
	}
	w = lateWatch{}
	if why, sec := play(&w, &at, &drops, 60, 0, true, false); why != "failed" || sec < 20 {
		t.Fatalf("no worker: %q after %d s", why, sec)
	}
	// It ran, and gave up.
	w = lateWatch{}
	play(&w, &at, &drops, 10, 0, true, true)
	if why, sec := play(&w, &at, &drops, 30, 0, true, false); why != "slow" || sec > 7 {
		t.Fatalf("gave up: %q after %d s", why, sec)
	}
	// mpv counts from nothing again.
	w = lateWatch{}
	play(&w, &at, &drops, 10, 0, true, true)
	drops = 0
	if why, _ := play(&w, &at, &drops, 10, 0, true, true); why != "" {
		t.Fatalf("a new count: %q", why)
	}
}

func TestXessOff(t *testing.T) {
	k4, hd := 3840.0*2160*24, 1920.0*1080*24
	x := xessOff{load: k4}
	if x.why(k4) != "slow" || x.why(hd) != "" || (xessOff{}).why(k4) != "" || (xessOff{failed: true}).why(hd) != "failed" {
		t.Fatal(x.why(k4), x.why(hd))
	}
}

func TestXessMemory(t *testing.T) {
	if hd, uhd := xessMemory(1920*1080), xessMemory(3840*2160); hd > 2_500_000_000 || uhd < 4_500_000_000 || uhd > 5_000_000_000 {
		t.Fatal(hd, uhd)
	}
}

func TestXessMode(t *testing.T) {
	e := Enhance{Interp: "xess", InterpRate: 4}.Normalized()
	if e.Interp != "xess" || e.InterpRate != 0 {
		t.Fatalf("%+v", e)
	}
	for _, c := range []struct {
		dovi         bool
		fps, display float64
		w, h         int
		want         string
	}{
		{false, 23.976, 60, 1920, 1080, "xess:2"},
		{false, 24, 48, 3840, 2160, "xess:2"},
		{false, 60, 60, 1920, 1080, ""},
		{true, 24, 120, 1920, 1080, ""},
		{false, 24, 120, 7680, 4320, ""},
	} {
		if g := interpMode(e, c.dovi, c.fps, c.display, 0, c.w, c.h); g != c.want {
			t.Errorf("%+v: %q", c, g)
		}
	}
	for hz, want := range map[int]string{60: "xess:2", 120: "xess:2/2@120", 240: "xess:2/4@240"} {
		if g := interpMode(e, false, 23.976, float64(hz), hz, 1920, 1080); g != want || !isXess(g) {
			t.Errorf("%d Hz: %q", hz, g)
		}
	}
}

// A larger film after a small one needs what it takes more.
func TestXessMore(t *testing.T) {
	const hd, uhd = 1920 * 1080, 3840 * 2160
	if xessMore(0, uhd) != xessMemory(uhd) || xessMore(uhd, hd) != 0 || xessMore(hd, hd) != 0 {
		t.Error("from nothing, or not larger")
	}
	if m := xessMore(hd, uhd); m < 2e9 || m > 3e9 {
		t.Error(m)
	}
}

// Either extension's VapourSynth serves both scripts.
func TestVsscriptPath(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("Windows only")
	}
	root := t.TempDir()
	put := func(dir string, names ...string) {
		for _, n := range append(names, vapourFiles...) {
			p := filepath.Join(dir, n)
			_ = os.MkdirAll(filepath.Dir(p), 0o755)
			_ = os.WriteFile(p, []byte("x"), 0o644)
		}
	}
	if p := vsscriptPath(root); p != "" {
		t.Fatal(p)
	}
	put(XessInterpDir(root), xessWorker, "xefg.vpy", `intel\libxess_fg.dll`, `intel\libxell.dll`, `intel\LICENSE.txt`)
	if p := vsscriptPath(root); !XessInterpReady(root) || !strings.HasPrefix(p, XessInterpDir(root)) {
		t.Fatal(XessInterpReady(root), p)
	}
	if f := workerFilter(root, "xess:2", 7); !strings.HasSuffix(f, "user-data=7") || !strings.Contains(f, "xess-interp/xefg.vpy") || !strings.HasPrefix(f, "@mpgnvfg:") {
		t.Fatal(f)
	}
	put(NvidiaInterpDir(root), nvidiaWorker, "vfg.vpy")
	if p := vsscriptPath(root); !strings.HasPrefix(p, NvidiaInterpDir(root)) {
		t.Fatal(p)
	}
}
