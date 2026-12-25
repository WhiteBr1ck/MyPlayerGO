//go:build !windows

package winx

// WindowDisplay is Windows-only.
func WindowDisplay(uintptr) *Display { return nil }

// OnNetwork is Windows-only: elsewhere a mounted share looks like a folder.
func OnNetwork(string) bool { return false }

// NameMediaControls is Windows-only.
func NameMediaControls() {}

// StartEntry is Windows-only.
func StartEntry(exe string) bool { return false }

// SetStartEntry is Windows-only.
func SetStartEntry(exe string, on bool) error { return errUnsupported }
