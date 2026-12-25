//go:build !windows

package winx

// WindowDisplay is Windows-only.
func WindowDisplay(uintptr) *Display { return nil }

// WindowRefresh is Windows-only.
func WindowRefresh(uintptr) int { return 0 }

// OnNetwork is Windows-only: elsewhere a mounted share looks like a folder.
func OnNetwork(string) bool { return false }

// NameMediaControls is Windows-only.
func NameMediaControls() {}

// EnsureStartEntry is Windows-only.
func EnsureStartEntry(exe string, added bool) (bool, error) { return false, errUnsupported }

// OnFixedDrive is Windows-only.
func OnFixedDrive(exe string) bool { return false }
