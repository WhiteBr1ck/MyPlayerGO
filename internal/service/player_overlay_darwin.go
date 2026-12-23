//go:build darwin

package service

import (
	"strconv"
	"strings"
	"syscall"
)

// On macOS, WKWebView composites directly above the layer-backed video NSView
// in the same NSWindow, so no separate transparent overlay window is needed.
const (
	playerNeedsOverlay = false
	playerNeedsCurtain = false
)

// The first macOS whose web view blurs the picture under it (backdrop-filter
// reaches mpv's layer). On older ones the page's glass stays clear, and mpv
// blurs the picture itself.
const systemGlassSince = 26

var playerPageURL = playerPage(macOSVersion())

func playerPage(version string) string {
	const page = "/?mode=player&unified=1"
	major, _, _ := strings.Cut(version, ".")
	if n, err := strconv.Atoi(major); err == nil && n >= systemGlassSince {
		return page + "&glass=1"
	}
	return page
}

func macOSVersion() string {
	v, _ := syscall.Sysctl("kern.osproductversion")
	return v
}
