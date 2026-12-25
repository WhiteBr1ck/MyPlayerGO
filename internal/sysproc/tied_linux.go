//go:build linux

package sysproc

import (
	"os/exec"
	"syscall"
	"time"
)

// Tied prepares cmd to end with this process, even after a crash: start it
// with StartTied and end it with KillTied. The kernel sees to it here, without
// a shell between: dash gives what it runs in the background no input.
func Tied(cmd *exec.Cmd) *exec.Cmd {
	Background(cmd, true, 0)
	cmd.SysProcAttr.Setpgid = true
	return cmd
}

// StartTied starts a command Tied prepared.
func StartTied(cmd *exec.Cmd) error { return cmd.Start() }

// killAfter is what a program gets to end by itself: OpenList closes its
// database.
const killAfter = 1500 * time.Millisecond

// KillTied ends it and what it started. An mpv whose output nobody takes any
// more waits in the middle of a write and doesn't hear the request.
func KillTied(cmd *exec.Cmd) {
	pid := cmd.Process.Pid
	_ = syscall.Kill(-pid, syscall.SIGTERM)
	time.AfterFunc(killAfter, func() {
		if cmd.Process.Signal(syscall.Signal(0)) == nil { // not gone: the number is still its own
			_ = syscall.Kill(-pid, syscall.SIGKILL)
		}
	})
}
