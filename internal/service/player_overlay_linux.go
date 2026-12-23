//go:build linux

package service

import (
	"sync"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

const (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
)

// beforeOverlayShows: a card opens in the overlay window while the keyboard stays with
// the player page, which closes it by the same key and handles all others.
// Window managers would give it to a window that appears.
func beforeOverlayShows(w *mygo.Window) {
	mygo.RunOnMain(func() { winx.ShowWithoutFocus(w.NativeHandle()) })
}

var titleButtonsOnce sync.Once

// windowButtonsTheme: mygo leaves the title buttons in the desktop's theme on
// Linux, and a light one's are lost on a dark bar.
func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) {
	titleButtonsOnce.Do(func() { _ = mygo.Theme.SetGTKCSS(winx.TitleButtonsCSS) })
	tone := map[mygo.ThemeSource]string{mygo.ThemeDark: "dark", mygo.ThemeLight: "light"}[t]
	mygo.RunOnMain(func() { winx.TitleButtons(w.NativeHandle(), tone) })
}
