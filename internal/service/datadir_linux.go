//go:build linux

package service

import (
	"math"
	"os"
	"syscall"

	"github.com/egoist/mygo"
)

func freeBytes(dir string) (int64, bool) {
	var st syscall.Statfs_t
	if err := syscall.Statfs(dir, &st); err != nil || st.Bsize <= 0 {
		return 0, false
	}
	if st.Bavail > math.MaxInt64/uint64(st.Bsize) {
		return math.MaxInt64, true
	}
	return int64(st.Bavail) * st.Bsize, true
}

// userDir is one of the user's folders, the home folder without it.
func userDir(name mygo.PathName) string {
	if p, err := mygo.App.Path(name); err == nil && p != "" {
		return p
	}
	if h, err := os.UserHomeDir(); err == nil && h != "" {
		return h
	}
	return os.TempDir()
}
