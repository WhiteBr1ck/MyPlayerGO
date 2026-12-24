//go:build darwin

package service

import (
	"strconv"
	"strings"
	"testing"
)

func TestPlayerPageGlass(t *testing.T) {
	const old, glass = "/?mode=player&unified=1", "/?mode=player&unified=1&glass=1"
	since := strconv.Itoa(systemGlassSince)
	before := strconv.Itoa(systemGlassSince - 1)
	for v, want := range map[string]string{
		"": old, "x": old, "14.0": old, "15.8.3": old, before + ".9": old,
		since: glass, since + ".0": glass, "27.2": glass,
	} {
		if got := playerPage(v); got != want {
			t.Errorf("playerPage(%q) = %q, want %q", v, got, want)
		}
	}
	if v := macOSVersion(); !strings.Contains(v, ".") {
		t.Errorf("macOSVersion() = %q", v)
	}
}
