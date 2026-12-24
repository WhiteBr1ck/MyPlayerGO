//go:build linux

package store

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLayoutPortableAndInstalled(t *testing.T) {
	t.Setenv("MPG_DATA_DIR", "")
	root := t.TempDir()
	if l := ResolveLayout(root); l.Installed || l.DataDir != filepath.Join(root, "data") || l.Home != root {
		t.Fatalf("portable: %+v", l)
	}
	if err := os.WriteFile(filepath.Join(root, InstalledMarker), nil, 0o644); err != nil {
		t.Fatal(err)
	}
	xdg := t.TempDir()
	t.Setenv("XDG_DATA_HOME", xdg)
	if l := ResolveLayout(root); !l.Installed || l.DataDir != filepath.Join(xdg, "MyPlayerGO") {
		t.Fatalf("installed: %+v", l)
	}
	// The specification says a relative path is to be ignored.
	home := t.TempDir()
	t.Setenv("HOME", home)
	for _, v := range []string{"", "data"} {
		t.Setenv("XDG_DATA_HOME", v)
		if l := ResolveLayout(root); l.DataDir != filepath.Join(home, ".local", "share", "MyPlayerGO") {
			t.Fatalf("XDG_DATA_HOME=%q: %+v", v, l)
		}
	}
}
