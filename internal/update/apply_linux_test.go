package update

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestReplaceFile(t *testing.T) {
	dir := t.TempDir()
	src, dst := filepath.Join(dir, "new"), filepath.Join(dir, "MyPlayerGO.AppImage")
	write := func(p, s string, mode os.FileMode) {
		if err := os.WriteFile(p, []byte(s), mode); err != nil {
			t.Fatal(err)
		}
	}
	write(src, "new version", 0o644)
	write(dst, "old version", 0o755)
	running, err := os.Open(dst)
	if err != nil {
		t.Fatal(err)
	}
	defer running.Close()
	h := sha256.Sum256([]byte("new version"))
	good, bad := hex.EncodeToString(h[:]), hex.EncodeToString(make([]byte, 32))

	for _, sum := range []string{bad, ""} {
		if err := replaceFile(src, dst, sum); !errors.Is(err, ErrChecksum) {
			t.Fatalf("sum %q: %v", sum, err)
		}
	}
	if b, _ := os.ReadFile(dst); string(b) != "old version" {
		t.Fatalf("a wrong file took its place: %q", b)
	}
	if err := replaceFile(src, dst, good); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(dst)
	fi, _ := os.Stat(dst)
	if string(b) != "new version" || fi.Mode().Perm() != 0o755 {
		t.Fatalf("%q %v", b, fi.Mode())
	}
	old := make([]byte, 11)
	if _, err := running.Read(old); err != nil || string(old) != "old version" {
		t.Fatalf("the running one changed: %q %v", old, err)
	}
	if left, _ := filepath.Glob(filepath.Join(dir, ".myplayergo-*")); len(left) > 0 {
		t.Fatalf("left behind: %v", left)
	}
}

func TestAppImage(t *testing.T) {
	image := filepath.Join(t.TempDir(), "other.AppImage")
	if err := os.WriteFile(image, nil, 0o755); err != nil {
		t.Fatal(err)
	}
	exe, _ := os.Executable()
	t.Setenv("APPIMAGE", image)
	t.Setenv("APPDIR", "/tmp/.mount_other")
	if got := appImage(); got != "" || CanSelfUpdate() {
		t.Fatalf("another program's AppImage was taken: %s", got)
	}
	t.Setenv("APPDIR", filepath.Dir(exe))
	if got := appImage(); got != image || !CanSelfUpdate() {
		t.Fatalf("%q", got)
	}
	t.Setenv("APPIMAGE", "")
	if CanSelfUpdate() {
		t.Fatal("a package would update itself")
	}
}

// The new version starts after the old one has ended, not before.
func TestStartAfter(t *testing.T) {
	dir := t.TempDir()
	mark := filepath.Join(dir, "started")
	program := filepath.Join(dir, "new version")
	if err := os.WriteFile(program, []byte("#!/bin/sh\necho \"${APPIMAGE-none}\" > \""+mark+"\"\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	old := exec.Command("sleep", "0.7")
	if err := old.Start(); err != nil {
		t.Fatal(err)
	}
	if err := startAfter(old.Process.Pid, program); err != nil {
		t.Fatal(err)
	}
	time.Sleep(300 * time.Millisecond)
	if _, err := os.Stat(mark); err == nil {
		t.Fatal("started beside the old one")
	}
	_ = old.Wait()
	for range 40 {
		time.Sleep(50 * time.Millisecond)
		if b, _ := os.ReadFile(mark); len(b) > 0 {
			return
		}
	}
	t.Fatal("not started")
}
