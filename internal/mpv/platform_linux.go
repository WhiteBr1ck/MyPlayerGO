//go:build linux

package mpv

import (
	"errors"
	"strings"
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

// colorspaceHint: no HDR output, X11 has none. HDR and Dolby Vision are tone
// mapped.
const colorspaceHint = "no"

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
