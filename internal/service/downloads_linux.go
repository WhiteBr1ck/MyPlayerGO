//go:build linux

package service

import (
	"path/filepath"

	"github.com/egoist/mygo"
)

// defaultDownloadDir is in the user's videos folder, whatever its name
// (user-dirs.dirs: ~/视频 on a Chinese desktop).
func defaultDownloadDir() string {
	return filepath.Join(userDir(mygo.PathVideos), "MyPlayerGO")
}
