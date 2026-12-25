package mpv

import (
	"errors"
	"fmt"
	"io"
	"os/exec"
	"sync"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/streamua"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
)

// SoundStream reads a film's sound track aid (of so many channels) from
// start seconds on, as fast as it is taken: mono, 16-bit, 16 kHz. It is for
// listening to what people say: from 5.1 that is mostly the centre. The
// first sample is that of start: a track that begins later, or has a hole,
// gets silence there.
func (c *Controller) SoundStream(path string, aid, channels int, start float64) (io.ReadCloser, error) {
	if c.mpvExe == "" {
		return nil, errors.New(i18n.T("mpv.err.probeNotFound"))
	}
	args := []string{
		"--no-config", "--idle=no", "--keep-open=no", "--msg-level=all=no",
		"--vid=no", "--sid=no", "--sub-auto=no", "--audio-file-auto=no", "--ytdl=no", "--audio-display=no",
		"--cache=yes", "--demuxer-max-bytes=48MiB", "--demuxer-max-back-bytes=0",
		fmt.Sprintf("--aid=%d", aid), "--hr-seek=yes", fmt.Sprintf("--start=%.3f", start),
		// Some files keep the sound far from its pictures: read from earlier on.
		"--hr-seek-demuxer-offset=15",
		"--audio-channels=mono", fmt.Sprintf("--audio-samplerate=%d", extractRate), "--audio-format=s16",
		"--of=s16le", "--oac=pcm_s16le", "--o=-",
	}
	filter := fmt.Sprintf("aresample=%d:async=1:first_pts=%.0f", extractRate, start*extractRate)
	if channels > 2 {
		filter = "pan=mono|c0=0.8*FC+0.15*FL+0.15*FR," + filter
	}
	args = append(args, "--af=lavfi=["+filter+"]")
	args = append(args, NoMediaControls()...)
	if ua := streamua.For(path); ua != "" {
		args = append(args, "--user-agent="+ua)
	}
	if id := streamua.Identity(path); id != "" {
		args = append(args, "--http-header-fields-append="+id)
	}
	if p := proxy.ForProgram(path); p != "" {
		args = append(args, "--http-proxy="+p)
	}
	cmd := exec.Command(c.mpvExe, append(args, "--", path)...)
	sysproc.Background(cmd, true, sysproc.BelowNormalPriority)
	cmd = sysproc.Tied(cmd)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := sysproc.StartTied(cmd); err != nil {
		return nil, err
	}
	return &soundStream{ReadCloser: out, cmd: cmd}, nil
}

type soundStream struct {
	io.ReadCloser
	cmd  *exec.Cmd
	once sync.Once
}

func (s *soundStream) Close() error {
	s.once.Do(func() {
		sysproc.KillTied(s.cmd)
		go func() { _ = s.cmd.Wait() }()
	})
	return nil
}
