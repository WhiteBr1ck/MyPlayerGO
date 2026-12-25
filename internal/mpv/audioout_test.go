package mpv

import (
	"slices"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestAudioDevices(t *testing.T) {
	list := parseAudioDevices("List of detected audio devices:\r\n  'auto' (Autoselect device)\r\n  'wasapi/{1-a}' (扬声器 (Realtek(R) Audio))\r\n  'avfoundation/1-a' (扬声器 (Realtek(R) Audio))\r\n  'openal' (Default (openal))\r\n")
	want := []AudioDevice{{Name: "auto", Description: "Autoselect device"}, {Name: "wasapi/{1-a}", Description: "扬声器 (Realtek(R) Audio)"}}
	if !slices.Equal(list, want) {
		t.Fatalf("%v", list)
	}
	list = append(list, parseAudioDevices("  'alsa' (Default (alsa))\n  'alsa/upmix' (Plugin for channel upmix)\n  'alsa/hdmi:CARD=NVidia,DEV=0' (HDMI)\n")...)
	if len(list) != 4 || list[2].Name != "alsa" || list[3].Name != "alsa/hdmi:CARD=NVidia,DEV=0" {
		t.Errorf("%v", list)
	}
	for _, c := range [][2]string{{"", ""}, {"wasapi/{1-a}", "wasapi/{1-a}"}, {"wasapi/{gone}", "auto"}} {
		if got := deviceFor(c[0], list); got != c[1] {
			t.Errorf("%q: %q, want %q", c[0], got, c[1])
		}
	}
	if a := audioOutArgs(store.SoftwareSettings{}); len(a) != 0 {
		t.Errorf("nothing chosen: %v", a)
	}
	if a := audioOutArgs(store.SoftwareSettings{AudioDevice: "wasapi/x", AudioPassthrough: true}); len(a) != 2 || a[0] != "--audio-device=wasapi/x" {
		t.Errorf("%v", a)
	}
}
