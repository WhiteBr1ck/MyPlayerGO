//go:build !linux

package mpv

import "fmt"

// windowArgs have mpv draw into the player window.
func windowArgs(wid uintptr) []string { return []string{fmt.Sprintf("--wid=%d", int64(wid))} }

func windowEnv(uintptr) []string { return nil }
