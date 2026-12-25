package mpv

import (
	"context"
	"os/exec"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
)

// The sound's way out: the device and the passthrough chosen in the player
// or the settings are kept (store: AudioDevice, AudioPassthrough) and every
// film starts with them. A device that isn't there leaves the sound to the
// system's own until it is back.

const autoDevice = "auto"

func spdifCodecs() string {
	if runtime.GOOS == "darwin" {
		return "ac3,eac3,dts"
	}
	return "ac3,eac3,dts,dts-hd,truehd"
}

// audioOutArgs starts mpv with the output the settings name.
func audioOutArgs(s store.SoftwareSettings) []string {
	var args []string
	if s.AudioDevice != "" {
		args = append(args, "--audio-device="+s.AudioDevice)
	}
	if s.AudioPassthrough {
		args = append(args, "--audio-spdif="+spdifCodecs())
	}
	return args
}

// offered leaves out the drivers mpv lists that lead nowhere else; on macOS
// each device comes a second time by AVFoundation, which can't pass through,
// and ALSA's are its plugins (alsa/upmix) unless they name a card
// (alsa/hdmi:CARD=...).
func offered(list []AudioDevice) []AudioDevice {
	return slices.DeleteFunc(list, func(d AudioDevice) bool {
		return d.Name == "openal" || d.Name == "sdl" || strings.HasPrefix(d.Name, "avfoundation/") ||
			strings.HasPrefix(d.Name, "alsa/") && !strings.Contains(d.Name, ":")
	})
}

// deviceFor is the device to play on when want is chosen and list is there.
func deviceFor(want string, list []AudioDevice) string {
	if want == "" || slices.ContainsFunc(list, func(d AudioDevice) bool { return d.Name == want }) {
		return want
	}
	return autoDevice
}

// followDevice goes to the chosen device when it is there, to the system's
// when it isn't. Call with c.mu held.
func (c *Controller) followDevice(s *LiveSnapshot) {
	to := deviceFor(c.wantDevice, s.AudioDevices)
	if to == "" || to == s.AudioDevice || len(s.AudioDevices) == 0 {
		return
	}
	go func() { _ = c.send("set_property", "audio-device", to) }()
}

// UseAudioOutput applies the output the settings name to what plays.
func (c *Controller) UseAudioOutput(device string, passthrough bool) error {
	c.mu.Lock()
	c.wantDevice = device
	delay := c.snap.AudioDelayMs
	to := deviceFor(device, c.snap.AudioDevices)
	c.mu.Unlock()
	if to == "" {
		to = autoDevice
	}
	return c.SetAudioOptions(to, passthrough, delay)
}

var reAudioDevice = regexp.MustCompile(`^\s+'([^']+)' \((.*)\)\s*$`)

func parseAudioDevices(text string) []AudioDevice {
	list := []AudioDevice{}
	for _, l := range strings.Split(text, "\n") {
		if m := reAudioDevice.FindStringSubmatch(strings.TrimRight(l, "\r")); m != nil {
			list = append(list, AudioDevice{Name: m[1], Description: m[2]})
		}
	}
	return offered(list)
}

// AudioOutputs lists the devices there are: as the running player knows
// them, else as mpv finds them.
func (c *Controller) AudioOutputs() []AudioDevice {
	if s := c.Snapshot(); s.Running && len(s.AudioDevices) > 0 {
		return s.AudioDevices
	}
	if c.mpvExe == "" {
		return []AudioDevice{}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, c.mpvExe, append([]string{"--no-config", "--audio-device=help"}, NoMediaControls()...)...)
	sysproc.Background(cmd, true, 0)
	out, _ := cmd.Output()
	return parseAudioDevices(string(out))
}
