//go:build !windows

package winx

// WindowDisplay is Windows-only.
func WindowDisplay(uintptr) *Display { return nil }

// OnNetwork is Windows-only: elsewhere a mounted share looks like a folder.
func OnNetwork(string) bool { return false }

// NameMediaControls and ForgetMediaControls are Windows-only.
func NameMediaControls(name, icon string) {}

func ForgetMediaControls() {}
