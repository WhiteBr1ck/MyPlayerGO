//go:build windows

package mpv

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// An mpv that ends at once is noticed at once, with what it ended with.
func TestDialStarted(t *testing.T) {
	for code, want := range map[string]uint32{"-1073741515": 0xC0000135, "3": 3} {
		cmd := exec.Command("cmd", "/c", "exit "+code)
		if err := cmd.Start(); err != nil {
			t.Fatal(err)
		}
		at := time.Now()
		_, err := dialStarted(`\\.\pipe\myplayergo-none`, 6*time.Second, cmd)
		var se startError
		if !errors.Is(err, errNoStart) || !errors.As(err, &se) || se.code != want || time.Since(at) > 4*time.Second {
			t.Errorf("exit %s: %v after %v", code, err, time.Since(at))
		}
		_ = cmd.Wait()
	}
}

// The loader's folder is last in PATH, once, and only when it is there.
func TestLendVulkan(t *testing.T) {
	was := `C:\one;C:\two;`
	t.Setenv("PATH", was)
	exe := filepath.Join(t.TempDir(), "mpv.exe")
	if lendVulkan(exe); os.Getenv("PATH") != was {
		t.Error("PATH changed without a loader")
	}
	dir := filepath.Join(filepath.Dir(exe), "vulkan")
	_ = os.MkdirAll(dir, 0o755)
	_ = os.WriteFile(filepath.Join(dir, "vulkan-1.dll"), nil, 0o644)
	lendVulkan(exe)
	lendVulkan(exe)
	if p := os.Getenv("PATH"); p != strings.TrimSuffix(was, ";")+";"+dir {
		t.Error(p)
	}
}
