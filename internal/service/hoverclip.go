package service

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/streamua"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 悬停预览: a few seconds from several places of a film (or of the trailer
// lying next to it), played without sound on its card while the pointer
// rests there. Each part is a small file of its own, made when it is asked
// for, so the first one shows after about a second; they are kept with the
// thumbnails. A card left again stops what is being made for it.

const clipParts = 4

var (
	clipStarts   = [clipParts]string{"18%", "38%", "58%", "76%"}
	trailerParts = [clipParts]string{"4%", "28%", "52%", "76%"}
)

const (
	// Counted in frames: from a keyframe well before the place, a length
	// would run on until the place is passed by it.
	clipFrames = "96"
	clipSDR    = "lavfi=[fps=24,scale=640:-2,format=yuv420p]"
	clipHDR    = "lavfi=[fps=24,scale=640:-2,zscale=t=linear:npl=203,format=gbrpf32le,tonemap=mobius:desat=0,zscale=p=bt709:t=bt709:m=bt709:r=tv,format=yuv420p]"
	// Dolby Vision without an HDR10 picture under it: only libplacebo reads it.
	clipDolby = "lavfi=[fps=24,libplacebo=w=640:h=-2:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p]"
)

// clipCodec is H.264, or VP9 on Linux: every WebKitGTK plays that, H.264 only
// where GStreamer's libav is installed, which Ubuntu and Fedora leave out.
func clipCodec() []string {
	if runtime.GOOS == "linux" {
		return []string{"--ovc=libvpx-vp9", "--ovcopts=deadline=realtime,cpu-used=8,row-mt=1,threads=4,crf=34,b=0,g=48"}
	}
	return []string{"--ovc=libx264", "--ovcopts=preset=veryfast,crf=27,profile=main,g=48"}
}

var clips = struct {
	sem  chan struct{}
	mu   sync.Mutex
	look map[string]string // the filter a file's picture takes
}{sem: make(chan struct{}, 2), look: map[string]string{}}

func (a *AppAPI) clipAllowed(serverID, path string) bool {
	if vfs.IsAudioFile(path) || vfs.IsImageFile(path) || strings.EqualFold(extOf(fileOf(path)), ".iso") {
		return false
	}
	switch a.store.Snapshot().Settings.HoverPreview {
	case "all":
		return true
	case "local":
		return isLocalFile(serverID, path) && !farAway(path)
	}
	return false
}

func (a *AppAPI) handleHoverClip(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	serverID, path := q.Get("server"), q.Get("path")
	n, err := strconv.Atoi(q.Get("n"))
	if path == "" || err != nil || n < 0 || n >= clipParts || a.frames == nil || !a.clipAllowed(serverID, path) {
		http.NotFound(w, r)
		return
	}
	file := filepath.Join(a.frames.dir, a.frames.key(serverID, path)+"-"+strconv.Itoa(n)+".mp4")
	if fi, err := os.Stat(file); err != nil || fi.Size() == 0 {
		if err := a.makeClip(r.Context(), serverID, path, n, file); err != nil {
			http.Error(w, err.Error(), http.StatusNotFound)
			return
		}
	} else {
		now := time.Now()
		_ = os.Chtimes(file, now, now)
	}
	w.Header().Set("Content-Type", "video/mp4")
	w.Header().Set("Cache-Control", "no-store") // kept by us, and dropped with the other thumbnails
	http.ServeFile(w, r, file)
}

func (a *AppAPI) makeClip(ctx context.Context, serverID, path string, n int, file string) error {
	exe := a.mpv.Exe()
	if exe == "" {
		return errors.New("no mpv")
	}
	select {
	case clips.sem <- struct{}{}:
		defer func() { <-clips.sem }()
	case <-ctx.Done():
		return ctx.Err()
	}
	ctx, cancel := context.WithTimeout(ctx, 40*time.Second)
	defer cancel()
	req, err := a.resolvePlayable(mpv.PlayRequest{Path: path, ServerID: serverID})
	if err != nil {
		return err
	}
	if req.DiscDevice != "" || strings.HasPrefix(req.Path, "edl://") {
		return errors.New("a disc has no preview")
	}
	src, start := req.Path, clipStarts[n]
	if t := trailerBeside(src); t != "" {
		src, start = t, trailerParts[n]
	}
	clips.mu.Lock()
	look := clips.look[src]
	clips.mu.Unlock()
	guess := look == ""
	if guess {
		look = clipSDR
	}
	// Written beside its name, so that half a clip is never taken for one.
	tmp := file + "." + strconv.FormatInt(time.Now().UnixNano(), 36) + ".tmp"
	defer os.Remove(tmp)
	seen, err := runClip(ctx, exe, src, start, look, tmp, guess)
	if seen != "" && seen != look {
		look = seen
		if look == clipHDR && runtime.GOOS == "darwin" {
			look = clipDolby // FFmpeg has no zscale there; libplacebo does it too
		}
		_, err = runClip(ctx, exe, src, start, look, tmp, false)
	}
	if err != nil {
		return err
	}
	if fi, err := os.Stat(tmp); err != nil || fi.Size() < 1000 {
		return errors.New("no clip")
	}
	clips.mu.Lock()
	clips.look[src] = look
	clips.mu.Unlock()
	return os.Rename(tmp, file)
}

// runClip makes one part. With guess it listens for what the picture is,
// and stops at once when it takes another filter, which it returns.
func runClip(ctx context.Context, exe, src, start, look, dst string, guess bool) (string, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	args := []string{
		"--no-config", "--no-audio", "--no-sub", "--audio-display=no", "--sub-auto=no", "--audio-file-auto=no", "--ytdl=no",
		"--hwdec=no", "--hr-seek=no", "--start=" + start, "--frames=" + clipFrames, "--vf=" + look,
		"--of=mp4", "--ofopts=movflags=+faststart",
		"--msg-level=all=no,vd=v", "--o=" + dst,
	}
	args = append(args, clipCodec()...)
	args = append(args, mpv.NoMediaControls()...)
	if ua := streamua.For(src); ua != "" {
		args = append(args, "--user-agent="+ua)
	}
	if id := streamua.Identity(src); id != "" {
		args = append(args, "--http-header-fields-append="+id)
	}
	if p := proxy.ForProgram(src); p != "" {
		args = append(args, "--http-proxy="+p)
	}
	cmd := exec.CommandContext(ctx, exe, append(args, "--", src)...)
	sysproc.Background(cmd, true, sysproc.BelowNormalPriority)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return "", err
	}
	if err := cmd.Start(); err != nil {
		return "", err
	}
	want := ""
	sc := bufio.NewScanner(out)
	for sc.Scan() {
		if l := sc.Text(); guess && strings.Contains(l, "Decoder format:") {
			if want = clipLook(l); want != look {
				cancel()
				break
			}
		}
	}
	_, _ = io.Copy(io.Discard, out)
	err = cmd.Wait()
	return want, err
}

// clipLook is the filter for the picture mpv's decoder line describes.
func clipLook(line string) string {
	l := strings.ToLower(line)
	switch {
	case strings.Contains(l, "dolbyvision"):
		return clipDolby
	case strings.Contains(l, "/pq/"), strings.Contains(l, "/hlg/"):
		return clipHDR
	}
	return clipSDR
}

// trailerBeside is the trailer lying next to a film of this PC, as Kodi,
// Jellyfin and Emby name it: "<film>-trailer.mp4", or "trailer.mp4" or a
// trailers folder where the film has its folder to itself.
func trailerBeside(film string) string {
	if !onThisPC(film) {
		return ""
	}
	dir := filepath.Dir(film)
	es, err := os.ReadDir(dir)
	if err != nil {
		return ""
	}
	own := strings.ToLower(strings.TrimSuffix(filepath.Base(film), filepath.Ext(film)))
	isVideo := func(name string) bool {
		return vfs.IsMediaFile(name) && !vfs.IsAudioFile(name) && !strings.EqualFold(filepath.Ext(name), ".iso")
	}
	films, plain, folder := 0, "", ""
	for _, e := range es {
		name := strings.ToLower(e.Name())
		if e.IsDir() {
			if name == "trailers" || name == "trailer" {
				folder = filepath.Join(dir, e.Name())
			}
			continue
		}
		if !isVideo(e.Name()) {
			continue
		}
		switch stem := strings.TrimSuffix(name, filepath.Ext(name)); {
		case strings.HasSuffix(stem, "-trailer") || strings.HasSuffix(stem, ".trailer") || strings.HasSuffix(stem, "_trailer"):
			if stem[:len(stem)-len("-trailer")] == own {
				return filepath.Join(dir, e.Name())
			}
		case stem == "trailer" || stem == "movie-trailer":
			plain = filepath.Join(dir, e.Name())
		default:
			films++
		}
	}
	if films != 1 {
		return ""
	}
	if plain == "" && folder != "" {
		es, _ := os.ReadDir(folder)
		for _, e := range es {
			if !e.IsDir() && isVideo(e.Name()) {
				return filepath.Join(folder, e.Name())
			}
		}
	}
	return plain
}
