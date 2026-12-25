package mpv

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/streamua"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
)

const extractRate = 16000

// ExtractSound writes the sound track aid of path to out, a 16 kHz WAV, as
// fast as the file can be read (all of it: the sound lies between the
// pictures). Every moment keeps its place: a track that starts late or has a
// hole gets silence there. progress gets the share written, 0 to 1.
func (c *Controller) ExtractSound(ctx context.Context, path string, aid, channels int, duration float64, out string, progress func(float64)) error {
	if c.mpvExe == "" {
		return errors.New(i18n.T("mpv.err.probeNotFound"))
	}
	// From 5.1 the centre stays on its own: that is where people talk.
	layout, n := "mono", 1
	if channels > 2 {
		layout, n = "3.0", 3
	}
	args := []string{
		"--no-config", "--idle=no", "--keep-open=no", "--msg-level=all=no",
		"--vid=no", "--sid=no", "--cache=yes", "--demuxer-max-bytes=128MiB",
		fmt.Sprintf("--lavfi-complex=[aid%d]aresample=async=1:first_pts=0[ao]", aid),
		"--ao=pcm", "--ao-pcm-file=" + out,
		"--audio-channels=" + layout, fmt.Sprintf("--audio-samplerate=%d", extractRate), "--audio-format=s16",
	}
	args = append(args, NoMediaControls()...)
	if ua := streamua.For(path); ua != "" {
		args = append(args, "--user-agent="+ua)
	}
	if id := streamua.Identity(path); id != "" {
		args = append(args, "--http-header-fields-append="+id)
	}
	// Tied: a film read for minutes must not go on being read after the app.
	cmd := sysproc.Tied(exec.Command(c.mpvExe, append(args, "--", path)...))
	if err := sysproc.StartTied(cmd); err != nil {
		return err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	want := duration * extractRate * 2 * float64(n)
	tick := time.NewTicker(400 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			sysproc.KillTied(cmd)
			<-done
			return ctx.Err()
		case err := <-done:
			// A read that broke off leaves a short file.
			fi, serr := os.Stat(out)
			if err != nil || serr != nil || float64(fi.Size()) < want*0.95 {
				return i18n.Error("subsync.read")
			}
			return nil
		case <-tick.C:
			if fi, err := os.Stat(out); err == nil && progress != nil && want > 0 {
				progress(min(1, float64(fi.Size())/want))
			}
		}
	}
}
