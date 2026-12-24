package main

import (
	"bytes"
	"fmt"
	"strings"
	"testing"
	"time"
)

// Over the end of a loop the window moves on by whole segments, never
// back, and the numbers of discontinuities stay right.
func TestHLSWindow(t *testing.T) {
	var l []tsSegment
	for at := 0.0; at < loopSec; at += 4 {
		l = append(l, tsSegment{at: at, dur: 4})
	}
	start := time.Unix(1766448000/loopSec*loopSec+loopSec-40, 0)
	last := int64(0)
	for s := range 90 {
		now := start.Add(time.Duration(s) * time.Second)
		var b bytes.Buffer
		hlsWindow(&b, l, now)
		var first, disc int64
		lines := strings.Split(b.String(), "\n")
		tagged, segs := -1, 0
		for i, x := range lines {
			fmt.Sscanf(x, "#EXT-X-MEDIA-SEQUENCE:%d", &first)
			fmt.Sscanf(x, "#EXT-X-DISCONTINUITY-SEQUENCE:%d", &disc)
			if x == "#EXT-X-DISCONTINUITY" {
				tagged = segs
			}
			if strings.HasSuffix(x, ".ts") {
				if want := fmt.Sprintf("%d.ts", first+int64(segs)); x != want {
					t.Fatalf("%s in line %d, not %s", x, i, want)
				}
				segs++
			}
		}
		n := int64(len(l))
		if segs != windowSegs || first < last || first > last+1 && last != 0 {
			t.Fatalf("at %v: %d segments from %d, before from %d", now, segs, first, last)
		}
		last = first
		if end := time.Unix((first+int64(segs))/n*loopSec, 0).Add(time.Duration((first+int64(segs))%n*4) * time.Second); end.After(now) || now.Sub(end) >= 4*time.Second {
			t.Fatalf("at %v the window ends at %v", now, end)
		}
		// Loops begun before the window's first segment.
		if want := (first + n - 1) / n; disc != want {
			t.Fatalf("discontinuities %d, not %d", disc, want)
		}
		if seam := (n - first%n) % n; seam < windowSegs && tagged != int(seam) || seam >= windowSegs && tagged >= 0 {
			t.Fatalf("at %v: discontinuity at %d, seam at %d", now, tagged, seam)
		}
	}
}
