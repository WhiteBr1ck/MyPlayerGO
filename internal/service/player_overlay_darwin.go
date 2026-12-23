//go:build darwin

package service

import "github.com/egoist/mygo"

// On macOS, WKWebView composites directly above the layer-backed video NSView
// in the same NSWindow, so no separate transparent overlay window is needed.
const (
	playerPageURL      = "/?mode=player&unified=1"
	playerNeedsOverlay = false
	playerNeedsCurtain = false
	playerTransparent  = false
	playerHidden       = false
)

func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) { w.SetWindowButtonsTheme(t) }

func beforeOverlayShows(*mygo.Window) {}

func libraryWindowMade(*mygo.Window) {}

func roundWindow(*mygo.Window, string, int32) {}

func pageBounds(w *mygo.Window) mygo.Rectangle { return w.ContentBounds() }

func fullScreenBounds(w *mygo.Window) mygo.Rectangle { return w.Bounds() }

// WindowKey is the StateKey of a window.
func WindowKey(name string) string { return name }
