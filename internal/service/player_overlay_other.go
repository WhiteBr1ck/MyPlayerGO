//go:build !darwin && !linux

package service

import "github.com/egoist/mygo"

const (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
	playerTransparent  = false
	playerHidden       = false
)

func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) { w.SetWindowButtonsTheme(t) }

func beforeOverlayShows(*mygo.Window) {}

func libraryWindowMade(*mygo.Window) {}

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
