package main

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"strings"
)

/* ---------- Dolby Vision ---------- */

// rpu makes the dynamic metadata of n pictures: profile 5, 8.1, 8.4, or
// "mel" / "fel", profile 7 with a minimal or a full enhancement layer.
func rpu(profile string, n int, out string) error {
	gen := profile
	if gen == "mel" || gen == "fel" {
		gen = "8.1"
	}
	pq := func(nits float64) int { return int(pqEncode(nits) * 4095) }
	conf := map[string]any{
		"cm_version": "V40", "length": n,
		"level5":                  map[string]int{"active_area_left_offset": 0, "active_area_right_offset": 0, "active_area_top_offset": 0, "active_area_bottom_offset": 0},
		"level6":                  map[string]int{"max_display_mastering_luminance": 1000, "min_display_mastering_luminance": 1, "max_content_light_level": 4000, "max_frame_average_light_level": 203},
		"default_metadata_blocks": []any{map[string]any{"Level1": map[string]int{"min_pq": 0, "max_pq": pq(4000), "avg_pq": pq(25)}}},
	}
	b, _ := json.Marshal(conf)
	js := temp("rpu.json")
	write(js, string(b))
	defer os.Remove(js)
	return tool("dovi_tool", "generate", "-j", js, "-p", gen, "-o", out)
}

// inject puts the metadata into an HEVC stream.
func inject(in, meta, out string) error {
	return tool("dovi_tool", "inject-rpu", "-i", in, "-r", meta, "-o", out)
}

// enhancement makes the second layer of profile 7 for pic: 1080p, neutral
// grey (it changes nothing), with the RPU in it.
func enhancement(_ string, out string, pic picture, kind string) error {
	n := pic.frames()
	base, first, conv, meta := temp("el0.hevc"), temp("el1.hevc"), temp("el2.hevc"), temp("el.rpu")
	for _, p := range []string{base, first, conv, meta} {
		defer os.Remove(p)
	}
	err := ff("-f", "lavfi", "-i", fmt.Sprintf("color=c=gray:s=1920x1080:r=%d/%d", pic.Num, pic.Den), "-frames:v", fmt.Sprint(n),
		"-vf", "format=yuv420p10le,geq=lum=512:cb=512:cr=512", "-c:v", "libx265", "-preset", "ultrafast", "-crf", "30",
		"-x265-params", "log-level=error:keyint=24:aud=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:range=limited", "-f", "hevc", base)
	if err != nil {
		return err
	}
	if kind == "fel" {
		// A full layer's composing data comes from FFmpeg's sample, repeated.
		if err := felRPU(n, meta); err != nil {
			return err
		}
		return inject(base, meta, out)
	}
	if err := rpu("mel", n, meta); err != nil {
		return err
	}
	if err := inject(base, meta, first); err != nil {
		return err
	}
	if err := tool("dovi_tool", "-m", "1", "extract-rpu", first, "-o", meta); err != nil {
		return err
	}
	return inject(base, meta, out)
}

// felRPU repeats the first picture's metadata of FFmpeg's profile 7 sample
// (a full enhancement layer) n times.
func felRPU(n int, out string) error {
	src := filepath.Join(labDir, "downloads/fate/mkv-dovi-p7-hvce.mkv")
	raw, one, js := temp("fel.hevc"), temp("fel.rpu"), temp("fel.json")
	defer os.Remove(raw)
	defer os.Remove(one)
	defer os.Remove(js)
	if err := ff("-i", src, "-map", "0:v:0", "-c", "copy", "-bsf:v", "hevc_mp4toannexb", "-f", "hevc", raw); err != nil {
		return err
	}
	if err := tool("dovi_tool", "extract-rpu", raw, "-o", one); err != nil {
		return err
	}
	// Its colour mapping and black bars belong to another film's picture.
	write(js, fmt.Sprintf(`{"remove_mapping":true,"active_area":{"crop":true},"duplicate":[{"source":0,"offset":0,"length":%d}]}`, n-1))
	return tool("dovi_tool", "editor", "-i", one, "-j", js, "-o", out)
}

// raw takes the video of a file as an HEVC stream.
func raw(in, out string) error {
	return ff("-i", in, "-map", "0:v:0", "-c", "copy", "-bsf:v", "hevc_mp4toannexb", "-f", "hevc", out)
}

// reworked is a film whose HEVC stream is worked on between encoding and
// muxing. An .mp4 is made from the Matroska file, so that the Dolby Vision
// configuration is written.
func reworked(c clip, m mkv, work func(in, out string) error) func(string) error {
	return func(out string) error {
		id := fmt.Sprintf("%x", hash(out))
		mid, v1, v2, k := temp(id+".mkv"), temp(id+"-1.hevc"), temp(id+"-2.hevc"), temp(id+"-k.mkv")
		for _, p := range []string{mid, v1, v2, k} {
			defer os.Remove(p)
		}
		if err := c.encode(mid); err != nil {
			return err
		}
		if err := raw(mid, v1); err != nil {
			return err
		}
		if err := work(v1, v2); err != nil {
			return err
		}
		m.InExtra = append(m.InExtra, "--default-duration", fmt.Sprintf("0:%d/%dp", c.Num, c.Den))
		// mux puts the sounds in as one more input, without its picture.
		m.Subs = append([]sub{}, m.Subs...)
		target := out
		if strings.HasSuffix(out, ".mp4") {
			target = k
		}
		if c.Transfer == "pq" {
			m.InExtra = append(m.InExtra, masteringArgs...)
		}
		if err := m.muxWith(v2, mid, target); err != nil {
			return err
		}
		if target == out {
			return nil
		}
		tag := "hvc1"
		if c.Transfer == "dv5" {
			tag = "dvh1"
		}
		return ff("-i", k, "-map", "0", "-c", "copy", "-tag:v", tag, "-strict", "unofficial", "-movflags", "+faststart", out)
	}
}

func dovi(profile string, frames int) func(in, out string) error {
	return func(in, out string) error {
		meta := temp("dv.rpu")
		defer os.Remove(meta)
		if err := rpu(profile, frames, meta); err != nil {
			return err
		}
		return inject(in, meta, out)
	}
}

// layered puts the enhancement layer into the base layer's stream, as
// Matroska files of UHD discs have it.
func layered(pic picture, kind string) func(in, out string) error {
	return func(in, out string) error {
		el := temp("layer.hevc")
		defer os.Remove(el)
		if err := enhancement("", el, pic, kind); err != nil {
			return err
		}
		return tool("dovi_tool", "mux", "--bl", in, "--el", el, "-o", out)
	}
}

/* ---------- HDR10+ ---------- */

func hdr10plus(frames int) func(in, out string) error {
	return func(in, out string) error {
		var scenes []any
		const scene = 48 // pictures of one scene, each with another brightness
		var firsts, counts []int
		for i := range frames {
			s := i / scene
			if i%scene == 0 {
				firsts = append(firsts, i)
				counts = append(counts, min(scene, frames-i))
			}
			peak := []int{40000, 20000, 10000}[s%3]
			var dist []int
			for _, p := range []float64{0.001, 0.01, 0.02, 0.05, 0.08, 0.2, 0.4, 0.7, 1} {
				dist = append(dist, int(float64(peak)*p))
			}
			scenes = append(scenes, map[string]any{
				"BezierCurveData":                       map[string]any{"Anchors": []int{102, 205, 307, 410, 512, 614, 717, 819, 922}, "KneePointX": 200, "KneePointY": 300},
				"LuminanceParameters":                   map[string]any{"AverageRGB": 250, "LuminanceDistributions": map[string]any{"DistributionIndex": []int{1, 5, 10, 25, 50, 75, 90, 95, 99}, "DistributionValues": dist}, "MaxScl": []int{peak, peak, peak}},
				"NumberOfWindows":                       1,
				"SceneFrameIndex":                       i % scene,
				"SceneId":                               s,
				"SequenceFrameIndex":                    i,
				"TargetedSystemDisplayMaximumLuminance": 400,
			})
		}
		b, err := json.Marshal(map[string]any{
			"JSONInfo":         map[string]string{"HDR10plusProfile": "B", "Version": "1.0"},
			"SceneInfo":        scenes,
			"SceneInfoSummary": map[string]any{"SceneFirstFrameIndex": firsts, "SceneFrameNumbers": counts},
			"ToolInfo":         map[string]string{"Tool": "mkmedia", "Version": "1"},
		})
		check(err)
		js := temp("hdr10plus.json")
		defer os.Remove(js)
		write(js, string(b))
		return tool(filepath.Join(labDir, "downloads/tools/hdr10plus/hdr10plus_tool"), "inject", "-i", in, "-j", js, "-o", out)
	}
}

/* ---------- Profile 5's own colours ---------- */

type mat3 [3][3]float64

func (m mat3) mul(v [3]float64) [3]float64 {
	var o [3]float64
	for i := range 3 {
		o[i] = m[i][0]*v[0] + m[i][1]*v[1] + m[i][2]*v[2]
	}
	return o
}

func (m mat3) times(n mat3) mat3 {
	var o mat3
	for i := range 3 {
		for j := range 3 {
			o[i][j] = m[i][0]*n[0][j] + m[i][1]*n[1][j] + m[i][2]*n[2][j]
		}
	}
	return o
}

func (m mat3) inverse() mat3 {
	var o mat3
	det := 0.0
	for i := range 3 {
		det += m[0][i] * (m[1][(i+1)%3]*m[2][(i+2)%3] - m[1][(i+2)%3]*m[2][(i+1)%3])
	}
	for i := range 3 {
		for j := range 3 {
			o[j][i] = (m[(i+1)%3][(j+1)%3]*m[(i+2)%3][(j+2)%3] - m[(i+1)%3][(j+2)%3]*m[(i+2)%3][(j+1)%3]) / det
		}
	}
	return o
}

// What a profile 5 RPU says a player shall do (dovi_tool's matrices), and
// the way back.
var (
	dvYCC    = mat3{{8192. / 8192, 799. / 8192, 1681. / 8192}, {1, -933. / 8192, 1091. / 8192}, {1, 267. / 8192, -5545. / 8192}}
	dvLinear = mat3{{17081. / 16384, -349. / 16384, -349. / 16384}, {-349. / 16384, 17081. / 16384, -349. / 16384}, {-349. / 16384, -349. / 16384, 17081. / 16384}}
	dvToRGB  = mat3{{3.06441879, -2.16597676, 0.10155818}, {-0.65612108, 1.78554118, -0.12943749}, {0.01736321, -0.04725154, 1.03004253}}
	dvBack   = dvToRGB.times(dvLinear).inverse()
	dvIPT    = dvYCC.inverse()
)

// dv5 is a BT.2020 colour in nits as IPT-PQ-C2, full range, 10 bit.
func dv5(r, g, b float64) [3]uint16 {
	lms := dvBack.mul([3]float64{r, g, b})
	for i := range lms {
		lms[i] = pqEncode(lms[i])
	}
	ipt := dvIPT.mul(lms)
	q := func(v float64) uint16 { return uint16(math.Round(math.Max(0, math.Min(1, v)) * 1023)) }
	return [3]uint16{q(ipt[0]), q(ipt[1] + 0.5), q(ipt[2] + 0.5)}
}
