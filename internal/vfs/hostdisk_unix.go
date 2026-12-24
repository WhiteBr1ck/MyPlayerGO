//go:build ios || hosttest

package vfs

import (
	"io/fs"
	"syscall"
)

// blocksOnDisk is what a sparse file takes.
func blocksOnDisk(fi fs.FileInfo) int64 {
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		return st.Blocks * 512
	}
	return fi.Size()
}
