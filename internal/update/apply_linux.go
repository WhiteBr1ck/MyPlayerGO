package update

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// An AppImage updates itself: the new one takes its place, under the same
// name, so whatever starts it still does. The running one is untouched by
// that (it holds its own file). A package belongs to the system's package
// manager: its updates are only announced.

// HelperFlag is unused here: a shell waits for the app to end.
const HelperFlag = "--apply-update"

// ResultFile is never written here: StartApply reports by itself.
const ResultFile = "result.json"

type Result struct {
	Version string    `json:"version"`
	Code    int       `json:"code"`
	Error   string    `json:"error,omitempty"`
	Time    time.Time `json:"time"`
}

// appImage is the file this program runs from, "" for any other way. The
// variables are also there for a package started from within an AppImage of
// another program.
func appImage() string {
	image, dir := os.Getenv("APPIMAGE"), os.Getenv("APPDIR")
	exe, err := os.Executable()
	if err != nil || image == "" || dir == "" {
		return ""
	}
	if d, err := filepath.EvalSymlinks(dir); err == nil {
		dir = d
	}
	if !strings.HasPrefix(exe, dir+"/") {
		return ""
	}
	if f, err := filepath.EvalSymlinks(image); err == nil {
		image = f
	}
	if fi, err := os.Stat(image); err != nil || !fi.Mode().IsRegular() {
		return ""
	}
	return image
}

// CanSelfUpdate reports an AppImage in a folder the user may write to.
func CanSelfUpdate() bool {
	image := appImage()
	if image == "" {
		return false
	}
	f, err := os.CreateTemp(filepath.Dir(image), ".myplayergo-write-check-*")
	if err != nil {
		return false
	}
	_ = f.Close()
	_ = os.Remove(f.Name())
	return true
}

// StartApply puts the downloaded AppImage in the place of the running one, and
// has it start once this process has ended if relaunch is set.
func StartApply(installer, sum, version string, relaunch bool, title string) error {
	image := appImage()
	if image == "" {
		return errors.New("not running from an AppImage")
	}
	if err := replaceFile(installer, image, sum); err != nil {
		return err
	}
	if !relaunch {
		return nil
	}
	return startAfter(os.Getpid(), image)
}

// replaceFile has dst be a copy of src with that SHA-256, or stay as it is.
func replaceFile(src, dst, sum string) error {
	if !validSHA(sum) {
		return ErrChecksum
	}
	old, err := os.Stat(dst)
	if err != nil {
		return err
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.CreateTemp(filepath.Dir(dst), ".myplayergo-update-*")
	if err != nil {
		return err
	}
	defer os.Remove(out.Name()) // once it is dst, there is none
	h := sha256.New()
	_, err = io.Copy(io.MultiWriter(out, h), in)
	if err == nil && !strings.EqualFold(hex.EncodeToString(h.Sum(nil)), sum) {
		err = ErrChecksum
	}
	if err == nil {
		err = out.Chmod(old.Mode().Perm() | 0o500)
	}
	if err == nil {
		err = out.Sync()
	}
	if cerr := out.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return err
	}
	return os.Rename(out.Name(), dst)
}

// startAfter starts a program once the process pid has ended, for a minute at
// most.
func startAfter(pid int, program string) error {
	// The AppImage's folder stays mounted while anyone has the descriptor its
	// start left us: the new one must not get it.
	if fds, err := os.ReadDir("/proc/self/fd"); err == nil {
		for _, e := range fds {
			if fd, err := strconv.Atoi(e.Name()); err == nil && fd > 2 {
				syscall.CloseOnExec(fd)
			}
		}
	}
	cmd := exec.Command("/bin/sh", "-c", `i=0; while kill -0 "$1" 2>/dev/null; do i=$((i+1)); [ $i -gt 600 ] && exit 1; sleep 0.1; done; exec "$2"`, "sh", strconv.Itoa(pid), program)
	cmd.Dir = filepath.Dir(program)
	cmd.Env = startEnv()
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		return err
	}
	return cmd.Process.Release()
}

// startEnv is the environment this process was started with, without what the
// AppImage added and what the app has set since.
func startEnv() []string {
	b, err := os.ReadFile("/proc/self/environ")
	env := strings.Split(strings.TrimRight(string(b), "\x00"), "\x00")
	if err != nil || len(b) == 0 {
		env = os.Environ()
	}
	return slices.DeleteFunc(env, func(kv string) bool {
		k, _, _ := strings.Cut(kv, "=")
		return k == "APPIMAGE" || k == "APPDIR" || k == "ARGV0" || k == "OWD"
	})
}

func RunHelper(args []string) int { return 2 }

func ReadResult(dir string) (Result, bool) { return Result{}, false }
