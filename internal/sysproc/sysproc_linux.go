//go:build linux

package sysproc

import (
	"os/exec"
	"syscall"
)

// Background has the kernel end the program when ours is gone, after a crash
// too: an mpv left behind would play on without a window.
func Background(cmd *exec.Cmd, hide bool, flags uint32) {
	if cmd.SysProcAttr == nil {
		cmd.SysProcAttr = &syscall.SysProcAttr{}
	}
	cmd.SysProcAttr.Pdeathsig = syscall.SIGTERM
}
