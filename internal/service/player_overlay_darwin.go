//go:build darwin

package service

import (
	"strconv"
	"strings"
	"syscall"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// On macOS, WKWebView composites directly above the layer-backed video NSView
// in the same NSWindow, so no separate transparent overlay window is needed.
const (
	playerNeedsOverlay = false
	playerNeedsCurtain = false
	playerTransparent  = false
	playerHidden       = false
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

func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) { w.SetWindowButtonsTheme(t) }

func beforeOverlayShows(*mygo.Window) {}

// libraryWindowMade lets the library scroll at the screen's own rate.
func libraryWindowMade(w *mygo.Window) {
	mygo.RunOnMain(func() { winx.SmoothPage(w.NativeHandle()) })
}

func overlayMade(*mygo.Window) {}

func roundWindow(*mygo.Window, string, int32) {}

func pageBounds(w *mygo.Window) mygo.Rectangle { return w.ContentBounds() }

func fullScreenBounds(w *mygo.Window) mygo.Rectangle { return w.Bounds() }

// WindowKey is the StateKey of a window.
func WindowKey(name string) string { return name }

// LibraryTitleBar is the height of the library window's title bar.
const LibraryTitleBar = 46

// captionTheme draws the library's title buttons for the app's theme, or for a
// film's dark page.
func captionTheme(w *mygo.Window, app mygo.ThemeSource, film bool) {
	if film {
		app = mygo.ThemeDark
	}
	windowButtonsTheme(w, app)
}
