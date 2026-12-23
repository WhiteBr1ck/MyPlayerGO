//go:build linux

package service

import (
	"sync"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// On X11 the controls over the picture are a window of their own. On Wayland
// (HDR, winx.UseWayland) the picture lies under the player's page, as on macOS.
var (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
	playerTransparent  = false
)

// UseWayland is called at the start when the app runs on Wayland itself.
func UseWayland() {
	winx.UseWayland()
	playerPageURL = "/?mode=player&unified=1"
	playerNeedsOverlay, playerNeedsCurtain, playerTransparent = false, false, true
}

// beforeOverlayShows: a card opens in the overlay window while the keyboard stays with
// the player page, which closes it by the same key and handles all others.
// Window managers would give it to a window that appears.
func beforeOverlayShows(w *mygo.Window) {
	mygo.RunOnMain(func() { winx.ShowWithoutFocus(w.NativeHandle()) })
}

// libraryWindowMade gives the library's page the mouse's back button, as the
// event it knows it by (lib/back.ts).
func libraryWindowMade(w *mygo.Window) {
	mygo.RunOnMain(func() {
		winx.OnBackButton(w.NativeHandle(), func() {
			go func() {
				if !w.IsDestroyed() && w.Page() != nil {
					_, _ = w.Page().Eval("window.dispatchEvent(new MouseEvent('mouseup', { button: 3, cancelable: true })), 1")
				}
			}()
		})
	})
}

var titleButtonsOnce sync.Once

// windowButtonsTheme: mygo leaves the title buttons in the desktop's theme on
// Linux, and a light one's are lost on a dark bar.
func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) {
	titleButtonsOnce.Do(func() { _ = mygo.Theme.SetGTKCSS(winx.TitleButtonsCSS) })
	tone := map[mygo.ThemeSource]string{mygo.ThemeDark: "dark", mygo.ThemeLight: "light"}[t]
	mygo.RunOnMain(func() { winx.TitleButtons(w.NativeHandle(), tone) })
}
