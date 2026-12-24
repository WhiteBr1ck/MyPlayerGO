package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// A sound has a beep at the start of every second (higher every tenth), a
// quiet chord below it so that a gap is heard, and speech: the language and
// title of the track every ten seconds, or with more than two channels the
// name of each channel out of that channel.
type sound struct {
	Channels int
	Rate     int
	Dur      float64
	Lang     string // zh, en, ja, yue: who speaks
	Say      string // every ten seconds
	Key      int    // of the chord, half tones
	Music    bool   // a little tune, no beeps (albums)
}

// Channel names in the order of ffmpeg's 5.1 and 7.1 layouts.
var channelNames = map[string]map[int][]string{
	"zh": {
		6: {"左前", "右前", "中置", "低音", "左环绕", "右环绕"},
		8: {"左前", "右前", "中置", "低音", "左后", "右后", "左环绕", "右环绕"},
	},
	"en": {
		6: {"front left", "front right", "center", "bass", "surround left", "surround right"},
		8: {"front left", "front right", "center", "bass", "back left", "back right", "side left", "side right"},
	},
}

var voices = map[string]string{"zh": "Tingting", "en": "Samantha", "ja": "Kyoko", "yue": "Sinji"}

// speech is a phrase spoken by the Mac, mono at rate, cached.
func speech(lang, text string, rate int) []float32 {
	name := fmt.Sprintf("say-%s-%d-%x.wav", lang, rate, hash(text))
	p := filepath.Join(labDir, "cache", name)
	if _, err := os.Stat(p); err != nil {
		out, err := exec.Command("say", "-v", voices[lang], "-o", p, fmt.Sprintf("--data-format=LEI16@%d", rate), text).CombinedOutput()
		if err != nil {
			fmt.Printf("no speech for %q: %v %s\n", text, err, out)
			return nil
		}
	}
	b, err := os.ReadFile(p)
	if err != nil {
		return nil
	}
	i := bytes.Index(b, []byte("data"))
	if i < 0 {
		return nil
	}
	b = b[i+8:]
	out := make([]float32, len(b)/2)
	for i := range out {
		out[i] = float32(int16(binary.LittleEndian.Uint16(b[2*i:]))) / 32768
	}
	return out
}

func (s sound) write(w io.Writer) error {
	names := channelNames[s.Lang]
	if names == nil {
		names = channelNames["en"]
	}
	var perChannel [][]float32
	if s.Channels > 2 && !s.Music {
		lang := s.Lang
		if channelNames[lang] == nil {
			lang = "en"
		}
		for _, n := range names[s.Channels] {
			perChannel = append(perChannel, speech(lang, n, s.Rate))
		}
	}
	var line []float32
	if s.Say != "" {
		line = speech(s.Lang, s.Say, s.Rate)
	}
	total := int(s.Dur * float64(s.Rate))
	base := 110 * math.Pow(2, float64(s.Key)/12)
	chord := []float64{base, base * math.Pow(2, 4.0/12), base * math.Pow(2, 7.0/12)}
	tune := []int{0, 4, 7, 12, 11, 7, 9, 5, 4, 0, 2, 7, 5, 4, 2, 0}
	block := s.Rate / 10
	buf := make([]float32, block*s.Channels)
	raw := make([]byte, len(buf)*4)
	for start := 0; start < total; start += block {
		n := min(block, total-start)
		for i := range n {
			at := start + i
			t := float64(at) / float64(s.Rate)
			sec, in := at/s.Rate, at%s.Rate
			var all float64
			for k, h := range chord {
				all += 0.012 * math.Sin(2*math.Pi*h*t+float64(k))
			}
			if s.Music {
				step := int(t * 2)
				ph := t*2 - float64(step)
				note := base * 2 * math.Pow(2, float64(tune[(step+s.Key)%len(tune)])/12)
				all = all*4 + 0.25*math.Exp(-3*ph)*(math.Sin(2*math.Pi*note*t)+0.3*math.Sin(4*math.Pi*note*t))
				all *= math.Min(1, math.Min(t, s.Dur-t)*2)
			} else if in < s.Rate*8/100 {
				hz := 1000.0
				if sec%10 == 0 {
					hz = 1500
				}
				env := math.Sin(math.Pi * float64(in) / (float64(s.Rate) * 0.08))
				all += 0.25 * env * math.Sin(2*math.Pi*hz*t)
			}
			for c := range s.Channels {
				v := all
				if c == 3 && s.Channels > 2 {
					v = all * 0.3
				}
				if perChannel != nil {
					// After the line: one channel after the other, 1.5 s each.
					cycle := float64(s.Channels)*1.5 + 4
					ct := math.Mod(t, cycle) - 4
					if ct >= 0 && int(ct/1.5) == c {
						j := int((ct - float64(c)*1.5 - 0.15) * float64(s.Rate))
						if sp := perChannel[c]; j >= 0 && j < len(sp) {
							v += 0.8 * float64(sp[j])
						}
					}
					if j := int((math.Mod(t, cycle) - 0.2) * float64(s.Rate)); c == 2 && j >= 0 && j < len(line) {
						v += 0.8 * float64(line[j])
					}
				} else if j := int((math.Mod(t, 10) - 0.2) * float64(s.Rate)); !s.Music && j >= 0 && j < len(line) {
					v += 0.7 * float64(line[j])
				}
				buf[i*s.Channels+c] = float32(math.Max(-0.98, math.Min(0.98, v)))
			}
		}
		for i := range n * s.Channels {
			binary.LittleEndian.PutUint32(raw[4*i:], math.Float32bits(buf[i]))
		}
		if _, err := w.Write(raw[:n*s.Channels*4]); err != nil {
			return err
		}
	}
	return nil
}

func layoutOf(channels int) string {
	switch channels {
	case 1:
		return "mono"
	case 6:
		return "5.1"
	case 8:
		return "7.1"
	}
	return "stereo"
}

func joinNonEmpty(sep string, l ...string) string {
	var out []string
	for _, s := range l {
		if s != "" {
			out = append(out, s)
		}
	}
	return strings.Join(out, sep)
}
