//go:build linux

package winx

import "testing"

func TestFillsPart(t *testing.T) {
	area := [4]int32{0, 32, 1920, 1048} // under a panel
	for _, c := range []struct {
		name string
		r    [4]int32
		want bool
	}{
		{"left half", [4]int32{0, 32, 960, 1048}, true},
		{"right third", [4]int32{1280, 32, 640, 1048}, true},
		{"upper half", [4]int32{0, 32, 1920, 524}, true},
		{"lower right quarter", [4]int32{960, 556, 960, 524}, true},
		{"free", [4]int32{320, 130, 1280, 780}, false},
		{"pushed into a corner", [4]int32{0, 32, 1280, 780}, false},
		{"full height, free", [4]int32{300, 32, 960, 1048}, false},
	} {
		if got := fillsPart(c.r, area); got != c.want {
			t.Errorf("%s: %v", c.name, got)
		}
	}
}
