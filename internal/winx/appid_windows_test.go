package winx

import (
	"os"
	"path/filepath"
	"testing"
)

func TestStartEntry(t *testing.T) {
	dir := t.TempDir()
	file := func(name string) string {
		p := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte("MZ"), 0o644); err != nil {
			t.Fatal(err)
		}
		return p
	}
	exe, moved := file(`a\MyPlayerGO.exe`), file(`b\MyPlayerGO.exe`)
	own, installed := filepath.Join(dir, "MyPlayerGO.lnk"), filepath.Join(dir, "setup.lnk")
	entries := []string{own, installed}
	ensure := func(exe string, added, want bool, why string) {
		t.Helper()
		if made, err := ensureStartEntry(entries, exe, added); err != nil || made != want {
			t.Fatalf("%s: wrote %v, %v", why, made, err)
		}
	}
	points := func(to string) {
		t.Helper()
		got, id := readLink(own)
		a, _ := os.Stat(got) // the shell writes a short path out in full
		if b, _ := os.Stat(to); !os.SameFile(a, b) || id != AppID {
			t.Fatalf("%q %q, want %q", got, id, to)
		}
	}

	ensure(exe, false, true, "none yet")
	points(exe)
	ensure(exe, true, false, "there")
	ensure(moved, false, false, "another copy has one")
	os.Remove(exe)
	ensure(moved, true, true, "its folder was moved")
	points(moved)
	os.Remove(own)
	ensure(moved, true, false, "the user deleted it")
	if isFile(own) {
		t.Fatal("it came back")
	}

	// The installer's does as well.
	if err := writeLink(installed, moved); err != nil {
		t.Fatal(err)
	}
	ensure(file(`c\MyPlayerGO.exe`), false, false, "installed")
}

func TestOnFixedDrive(t *testing.T) {
	for _, p := range []string{filepath.Join(os.TempDir(), "x", "MyPlayerGO.exe"), `\\nas\share\MyPlayerGO.exe`} {
		if OnFixedDrive(p) {
			t.Error(p)
		}
	}
	if win := filepath.Join(os.Getenv("SystemRoot"), "explorer.exe"); !OnFixedDrive(win) {
		t.Error(win)
	}
}
