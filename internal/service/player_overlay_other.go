//go:build !darwin && !linux

package service

import "github.com/egoist/mygo"

const (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
)

func darkWindowButtons(*mygo.Window) {}
