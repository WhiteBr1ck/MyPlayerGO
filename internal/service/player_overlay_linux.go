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

var titleButtonsOnce sync.Once

// playerButtonsTheme: mygo leaves the title buttons in the desktop's theme on
// Linux, and a light one's are lost on the player's dark bar.
func playerButtonsTheme(w *mygo.Window, t mygo.ThemeSource) {
	titleButtonsOnce.Do(func() { _ = mygo.Theme.SetGTKCSS(winx.TitleButtonsCSS) })
	mygo.RunOnMain(func() { winx.TitleButtons(w.NativeHandle(), t == mygo.ThemeDark) })
}
