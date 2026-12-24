//go:build !darwin && !linux

package service

import _ "embed"

// trayPNG is the logo at the tray's size (32 px; Windows scales it to the
// notification area's 16 to 32 px).
//
//go:embed assets/tray.png
var trayPNG []byte

const (
	trayIconIsTemplate     = false
	trayLeftClickOpensMenu = false
	trayHasMenu            = false
)

func trayShown() bool { return true }
