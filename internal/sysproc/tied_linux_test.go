//go:build linux

package sysproc

import (
	"io"
	"os/exec"
	"testing"
	"time"
)

// A program that reads its input and one that doesn't hear SIGTERM, both used
// as the callers do that go on with the command they had.
func TestTied(t *testing.T) {
	cat := exec.Command("cat")
	Tied(cat)
	in, _ := cat.StdinPipe()
	out, _ := cat.StdoutPipe()
	if err := StartTied(cat); err != nil {
		t.Fatal(err)
	}
	_, _ = io.WriteString(in, "there")
	b := make([]byte, 5)
	if _, err := io.ReadFull(out, b); err != nil || string(b) != "there" {
		t.Fatalf("%q %v", b, err)
	}
	KillTied(cat)
	_ = cat.Wait()

	deaf := exec.Command("sh", "-c", "trap '' TERM; echo on; while :; do sleep 0.1; done")
	Tied(deaf)
	out, _ = deaf.StdoutPipe()
	if err := StartTied(deaf); err != nil {
		t.Fatal(err)
	}
	if _, err := io.ReadFull(out, b[:2]); err != nil {
		t.Fatal(err)
	}
	KillTied(deaf)
	done := make(chan struct{})
	go func() { _ = deaf.Wait(); close(done) }()
	select {
	case <-done:
	case <-time.After(killAfter + 3*time.Second):
		_ = deaf.Process.Kill()
		t.Fatal("still running")
	}
}
