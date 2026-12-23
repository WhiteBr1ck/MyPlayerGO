package subsync

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
)

const ID = "ext-subtitle-sync"

func Dir(root string) string {
	return filepath.Join(root, "extensions", "subtitle-sync")
}

func executable(dir, platform string) string {
	name := "lapse"
	if strings.HasPrefix(platform, "windows-") {
		name += ".exe"
	}
	return filepath.Join(dir, name)
}

// Valid reports whether dir holds the engine, its library and its model.
func Valid(dir, platform string) bool {
	library := "libonnxruntime.so"
	switch {
	case strings.HasPrefix(platform, "windows-"):
		library = "onnxruntime.dll"
	case strings.HasPrefix(platform, "darwin-"):
		library = "libonnxruntime.dylib"
	}
	for _, path := range []string{executable(dir, platform), filepath.Join(dir, library), filepath.Join(dir, "silero_vad.onnx")} {
		st, err := os.Stat(path)
		if err != nil || !st.Mode().IsRegular() || st.Size() == 0 {
			return false
		}
	}
	return true
}

var (
	ErrUnsure   = errors.New("LAPSE could not establish a reliable match")
	ErrTooShort = errors.New("LAPSE needs at least ten subtitle cues")
	// ErrMedia: the engine could not read the sound itself.
	ErrMedia = errors.New("LAPSE could not read the sound")
)

type Result struct {
	OffsetMS  int    `json:"offset_ms"`
	Verdict   string `json:"verdict"`
	Written   bool   `json:"written"`
	Unchanged bool   `json:"unchanged"`
}

var heard = regexp.MustCompile(`(\d+)%`)

// Align writes the subtitle, moved to fit the sound of media (its audio
// track number audio, from 0), to output. It reads local files only.
// progress gets the share of the sound listened to, 0 to 1.
func Align(ctx context.Context, dir, media, subtitle, output string, audio int, progress func(float64)) (Result, error) {
	var result Result
	if err := ctx.Err(); err != nil {
		return result, err
	}
	program := executable(dir, runtime.GOOS+"-"+runtime.GOARCH)
	if runtime.GOOS != "windows" {
		_ = os.Chmod(program, 0o755) // a zip packed on Windows doesn't say so
	}
	cmd := exec.Command(program,
		"--json", "--no-sidecar", "--no-backup", "--no-embedded", "--no-cache", "--encoding", "utf8",
		"--audio-track", strconv.Itoa(audio), "--min-shift", "80", "--output", output, media, subtitle)
	sysproc.Background(cmd, true, sysproc.CreateNoWindow|sysproc.BelowNormalPriority)
	cmd.Env = append(os.Environ(), "LAPSE_PROGRESS=1")
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &tail{buf: &stderr, line: func(s string) {
		if m := heard.FindStringSubmatch(s); m != nil && progress != nil {
			n, _ := strconv.Atoi(m[1])
			progress(float64(min(n, 100)) / 100)
		}
	}}
	// Tied: it must not go on after the app quits or crashes.
	cmd = sysproc.Tied(cmd)
	if err := sysproc.StartTied(cmd); err != nil {
		return result, fmt.Errorf("LAPSE: %w", err)
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	var err error
	select {
	case <-ctx.Done():
		sysproc.KillTied(cmd)
		<-done
		return result, ctx.Err()
	case err = <-done:
	}
	raw := stdout.Bytes()
	if ctx.Err() != nil {
		return result, ctx.Err()
	}
	var exit *exec.ExitError
	if errors.As(err, &exit) {
		switch exit.ExitCode() {
		case 1:
			return result, fmt.Errorf("%w: %s", ErrMedia, strings.TrimSpace(stderr.String()))
		case 2:
			return result, ErrTooShort
		case 3:
			return result, ErrUnsure
		}
	}
	if err != nil {
		return result, fmt.Errorf("LAPSE: %w: %s", err, strings.TrimSpace(stderr.String()))
	}
	if err := json.Unmarshal(raw, &result); err != nil {
		return result, fmt.Errorf("LAPSE JSON: %w", err)
	}
	if result.Verdict != "solid" {
		return result, ErrUnsure
	}
	if !result.Written && !result.Unchanged {
		return result, errors.New("LAPSE returned no subtitle")
	}
	if result.Written {
		info, err := os.Stat(output)
		if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
			return result, errors.New("LAPSE output is missing or empty")
		}
	}
	return result, nil
}

// tail hands on each line as it comes and keeps the last few kilobytes.
type tail struct {
	buf  *bytes.Buffer
	line func(string)
}

func (t *tail) Write(p []byte) (int, error) {
	t.line(string(p))
	t.buf.Write(p)
	if n := t.buf.Len() - 4096; n > 0 {
		t.buf.Next(n)
	}
	return len(p), nil
}
