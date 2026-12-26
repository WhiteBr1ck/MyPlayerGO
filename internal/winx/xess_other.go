//go:build !windows

package winx

// XessFG is for Windows only.
func XessFG() bool { return false }

// FreeMemory is for Windows only.
func FreeMemory() (uint64, bool) { return 0, false }
