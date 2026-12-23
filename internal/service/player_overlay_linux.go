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

var darkButtonsOnce sync.Once

// darkWindowButtons: GTK draws the title buttons in the desktop's theme, and
// a light one's are lost on the player's dark bar.
func darkWindowButtons(w *mygo.Window) {
	darkButtonsOnce.Do(func() { _ = mygo.Theme.SetGTKCSS(winx.DarkButtonsCSS) })
	mygo.RunOnMain(func() { winx.DarkButtons(w.NativeHandle()) })
}
