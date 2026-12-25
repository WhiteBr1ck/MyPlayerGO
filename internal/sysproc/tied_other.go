//go:build !windows && !linux

package sysproc

import (
	"os"
	"os/exec"
	"strconv"
	"syscall"
)

// tiedScript runs the program and ends it once the process that started it
// is gone (macOS has no job objects), or when told to. <&0 keeps standard
// input open for the child (POSIX sh otherwise redirects a background job's
// stdin to /dev/null).
const tiedScript = `parent=$1; shift
"$@" <&0 & child=$!
trap 'kill $child 2>/dev/null; wait $child; exit' TERM INT HUP
while kill -0 $parent 2>/dev/null && kill -0 $child 2>/dev/null; do sleep 0.2; done
if kill -0 $child 2>/dev/null; then
  kill $child 2>/dev/null
  sleep 0.2
  kill -9 $child 2>/dev/null
fi
wait $child`

// Tied prepares cmd to end with this process, even after a crash: start it
// with StartTied and end it with KillTied. Mutates cmd in place (matching
// tied_windows.go) and returns it.
func Tied(cmd *exec.Cmd) *exec.Cmd {
	var rest []string
	if len(cmd.Args) > 1 {
		rest = cmd.Args[1:]
	}
	cmd.Args = append([]string{"/bin/sh", "-c", tiedScript, "sh", strconv.Itoa(os.Getpid()), cmd.Path}, rest...)
	cmd.Path = "/bin/sh"
	if cmd.SysProcAttr == nil {
		cmd.SysProcAttr = &syscall.SysProcAttr{}
	}
	cmd.SysProcAttr.Setpgid = true
	return cmd
}

// StartTied starts a command Tied prepared.
func StartTied(cmd *exec.Cmd) error { return cmd.Start() }

// KillTied ends it, the script and the program. SIGKILL matches
// tied_windows.go's TerminateProcess so a child blocked on a full pipe or
// catching SIGTERM (such as mpv --o=-) cannot hang teardown.
func KillTied(cmd *exec.Cmd) {
	if cmd == nil || cmd.Process == nil {
		return
	}
	if cmd.SysProcAttr != nil && cmd.SysProcAttr.Setpgid {
		_ = syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
		return
	}
	_ = cmd.Process.Kill()
}
