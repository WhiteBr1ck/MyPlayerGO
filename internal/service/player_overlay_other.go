//go:build !darwin && !linux

package service

import "github.com/egoist/mygo"

const (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
	playerTransparent  = false
)

func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) { w.SetWindowButtonsTheme(t) }

func beforeOverlayShows(*mygo.Window) {}

func libraryWindowMade(*mygo.Window) {}
