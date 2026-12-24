//go:build linux

package mpv

import (
	"errors"
	"fmt"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// gpuAPIArgs choose how mpv draws. The picture is an X11 window: Vulkan
// first, OpenGL (EGL) where Vulkan doesn't work or runs on the processor
// only, and plain X11 without either. mpv tries them in this order by itself.
func gpuAPIArgs() []string {
	return []string{
		// Nothing of the user's own mpv: its scripts and key bindings would
		// run inside our player.
		"--no-config",
		"--vo=gpu-next,gpu,x11",
		"--gpu-context=x11vk,x11egl",
	}
}

// colorspaceHint: X11 has no HDR output. HDR and Dolby Vision are tone mapped.
const colorspaceHint = "no"

// windowArgs have mpv draw into the player window: an X11 window, or on an
// HDR screen a Wayland surface (winx.UseWayland), where mpv tells the
// compositor what colours it sends.
func windowArgs(wid uintptr) []string {
	if winx.WaylandSocket(wid) == "" {
		return []string{fmt.Sprintf("--wid=%d", int64(wid))}
	}
	return []string{
		"--vo=gpu-next,gpu,wlshm",
		"--gpu-context=waylandvk,wayland",
		"--target-colorspace-hint=auto",
		"--clipboard-backends-clr",
	}
}

// windowEnv is what mpv needs in its environment to find the window.
func windowEnv(wid uintptr) []string {
	if s := winx.WaylandSocket(wid); s != "" {
		return []string{"WAYLAND_DISPLAY=" + s}
	}
	return nil
}

func hwdecArg(mode string) string {
	switch strings.ToLower(strings.TrimSpace(mode)) {
	case "software", "no", "off":
		return "no"
	case "auto-copy", "d3d11va-copy", "videotoolbox-copy":
		return "auto-copy"
	}
	return "auto" // Vulkan, VA-API or NVDEC, whichever the card has
}

// shaderRoot: the program folder is read-only (a package, an AppImage).
func shaderRoot(portableRoot, dataDir string) string {
	if dataDir != "" {
		return dataDir
	}
	return portableRoot
}

func locateLibmpv(portableRoot string) string { return "" }

func probeLibmpvVersion(libPath string) string { return "" }

func startLibmpv(libPath string, opts []string) (mpvProc, error) {
	return nil, errors.New("in-process libmpv not used on Linux")
}
