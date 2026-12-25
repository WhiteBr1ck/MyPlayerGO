//go:build !windows

package sysproc

import (
	"bytes"
	"io"
	"os/exec"
	"testing"
	"time"
)

// TestTiedPreservesStdinAndKillsInPlace checks that Tied mutates cmd in place
// (like Windows), keeps stdin connected for piped workers (--speech-worker),
// and KillTied ends both the wrapper and its child promptly.
func TestTiedPreservesStdinAndKillsInPlace(t *testing.T) {
	cmd := exec.Command("/bin/cat")
	Tied(cmd) // intentionally discard return value to verify in-place mutation
	in, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := StartTied(cmd); err != nil {
		t.Fatal(err)
	}
	const want = "speech-frame-ok\n"
	if _, err := io.WriteString(in, want); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, len(want))
	if _, err := io.ReadFull(out, buf); err != nil {
		t.Fatalf("read piped stdout: %v", err)
	}
	if !bytes.Equal(buf, []byte(want)) {
		t.Fatalf("got %q, want %q", string(buf), want)
	}

	// Child is still blocked reading stdin; KillTied must terminate it promptly.
	KillTied(cmd)
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		_ = in.Close()
		t.Fatal("KillTied did not terminate tied child within 3s")
	}
}

// TestKillTiedEndsSigtermIgnoringChild verifies KillTied terminates a child
// that traps SIGTERM (such as mpv --o=- blocked on a full pipe).
func TestKillTiedEndsSigtermIgnoringChild(t *testing.T) {
	cmd := exec.Command("/bin/sh", "-c", "trap '' TERM; echo ready; sleep 60")
	Tied(cmd)
	out, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	if err := StartTied(cmd); err != nil {
		t.Fatal(err)
	}
	buf := make([]byte, 6)
	if _, err := io.ReadFull(out, buf); err != nil {
		t.Fatalf("wait ready: %v", err)
	}
	KillTied(cmd)
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("KillTied did not terminate SIGTERM-ignoring child within 2s")
	}
}
