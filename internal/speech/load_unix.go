//go:build (darwin && !ios) || linux

package speech

import (
	"path/filepath"
	"runtime"

	"github.com/ebitengine/purego"
)

// load opens the engine; the runtime it needs lies beside it.
func load(dir string) (uintptr, error) {
	engine, rt := library(runtime.GOOS + "-")
	if _, err := purego.Dlopen(filepath.Join(dir, rt), purego.RTLD_NOW|purego.RTLD_GLOBAL); err != nil {
		return 0, err
	}
	return purego.Dlopen(filepath.Join(dir, engine), purego.RTLD_NOW|purego.RTLD_GLOBAL)
}
