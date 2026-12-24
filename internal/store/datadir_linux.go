//go:build linux

package store

import (
	"os"
	"path/filepath"
)

// defaultDataHome is $XDG_DATA_HOME/MyPlayerGO (~/.local/share/MyPlayerGO)
// for a package or an AppImage, whose own folder is read-only.
func defaultDataHome(root string, installed bool) (home, def string) {
	if !installed {
		return root, filepath.Join(root, "data")
	}
	base := os.Getenv("XDG_DATA_HOME")
	if !filepath.IsAbs(base) {
		h, err := os.UserHomeDir()
		if err != nil || h == "" {
			h = os.TempDir()
		}
		base = filepath.Join(h, ".local", "share")
	}
	dir := filepath.Join(base, "MyPlayerGO")
	return dir, dir
}
