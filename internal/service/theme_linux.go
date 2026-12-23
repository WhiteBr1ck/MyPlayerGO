//go:build linux

package service

import "github.com/egoist/mygo"

func appsUseLightTheme() bool { return systemLight() }

// systemLight is the desktop's choice. It is only asked while the theme
// follows the system, when mygo's own answer is the desktop's.
func systemLight() bool { return !mygo.Theme.IsDark() }
