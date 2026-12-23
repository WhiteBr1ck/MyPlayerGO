//go:build linux

package service

import (
	"path/filepath"

	"github.com/egoist/mygo"
)

func revealInFileManager(path string) error {
	mygo.Shell.ShowItemInFolder(filepath.Clean(path))
	return nil
}
