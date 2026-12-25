package speech

import (
	"path/filepath"

	"golang.org/x/sys/windows"
)

// load opens the engine; its own libraries lie beside it.
func load(dir string) (uintptr, error) {
	engine, _ := library("windows-")
	h, err := windows.LoadLibraryEx(filepath.Join(dir, engine), 0, windows.LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|windows.LOAD_LIBRARY_SEARCH_SYSTEM32)
	return uintptr(h), err
}
