package mpv

import "testing"

// A preview is never asked for at or past the end of the film.
func TestBucketOfStaysInside(t *testing.T) {
	for _, c := range []struct {
		sec, duration float64
		want          int
	}{
		{0, 7200, 0},
		{-3, 7200, 0},
		{3604, 7200, 3600},
		{7199.5, 7200, 7199},
		{599, 599.4, 598},
		{601, 601, 600},
		{1.1, 1.2, 0},
		{0.4, 0.5, 0},
		{42, 0, 42}, // length not known
	} {
		if got := bucketOf(c.sec, c.duration); got != c.want {
			t.Errorf("bucketOf(%v, %v) = %d, want %d", c.sec, c.duration, got, c.want)
		}
	}
}
