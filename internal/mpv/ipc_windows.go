//go:build windows

package mpv

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"golang.org/x/sys/windows"
)

func ipcAddress(kind string, id int64) (string, func()) {
	if id == 0 {
		return fmt.Sprintf(`\\.\pipe\myplayergo-%s-%d`, kind, os.Getpid()), func() {}
	}
	return fmt.Sprintf(`\\.\pipe\myplayergo-%s-%d-%d`, kind, os.Getpid(), id), func() {}
}

func dialIPC(path string, timeout time.Duration) (io.ReadWriteCloser, error) {
	deadline := time.Now().Add(timeout)
	for {
		f, err := os.OpenFile(path, os.O_RDWR, 0)
		if err == nil {
			return f, nil
		}
		if time.Now().After(deadline) {
			return nil, err
		}
		time.Sleep(40 * time.Millisecond)
	}
}

// lendVulkan lets mpv find the Vulkan loader that comes with it. mpv.exe asks
// for one just to start, though we draw with Direct3D, and it is there only
// where a graphics driver put it. At the end of PATH, so that Windows' own,
// which knows newer drivers, goes first.
func lendVulkan(mpvExe string) {
	dir := filepath.Join(filepath.Dir(mpvExe), "vulkan")
	if _, err := os.Stat(filepath.Join(dir, "vulkan-1.dll")); err != nil {
		return
	}
	cur := strings.TrimSuffix(os.Getenv("PATH"), ";")
	if !strings.HasSuffix(strings.ToLower(cur), strings.ToLower(";"+dir)) {
		_ = os.Setenv("PATH", cur+";"+dir)
	}
}

// exitCode is what a process ended with, and whether it has.
func exitCode(p *os.Process) (uint32, bool) {
	h, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION|windows.SYNCHRONIZE, false, uint32(p.Pid))
	if err != nil {
		return 0, false
	}
	defer windows.CloseHandle(h)
	if s, err := windows.WaitForSingleObject(h, 0); err != nil || s != windows.WAIT_OBJECT_0 {
		return 0, false
	}
	var code uint32
	return code, windows.GetExitCodeProcess(h, &code) == nil
}

func locateMpv(portableRoot string) string {
	candidates := []string{
		filepath.Join(portableRoot, "runtime", "mpv", "mpv.exe"),
		filepath.Join(portableRoot, "mpv.exe"),
	}
	for _, p := range candidates {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	if p, err := exec.LookPath("mpv.exe"); err == nil {
		return p
	}
	return ""
}

func gpuAPIArgs() []string {
	return []string{"--gpu-api=d3d11"}
}

func hwdecArg(mode string) string { return mode }

func shaderRoot(portableRoot, _ string) string { return portableRoot }

func locateLibmpv(portableRoot string) string { return "" }

func probeLibmpvVersion(libPath string) string { return "" }

func startLibmpv(libPath string, opts []string) (mpvProc, error) {
	return nil, errors.New("in-process libmpv not used on Windows")
}

// colorspaceHint tells the display about HDR (--target-colorspace-hint).
const colorspaceHint = "yes"
