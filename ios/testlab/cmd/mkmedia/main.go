// Command mkmedia makes the test lab's media library: short clips with a
// burnt-in timecode and their own name, encoded with the ffmpeg of this
// Mac, and the files next to them. A file that is there already is left
// alone, so running it again only makes what is missing.
//
//	mkmedia -lab <folder> [-only <part of a path>] [-force] [-list]
package main

import (
	"flag"
	"fmt"
	"hash/fnv"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

var (
	labDir string
	media  string
	force  bool
)

func check(err error) {
	if err != nil {
		panic(err)
	}
}

func hash(s string) uint64 { h := fnv.New64a(); _, _ = h.Write([]byte(s)); return h.Sum64() }

// A step makes one file (or folder) of the library.
type step struct {
	path string
	make func(out string) error // out is a temporary name with the same extension
}

func main() {
	flag.StringVar(&labDir, "lab", "", "the lab folder")
	only := flag.String("only", "", "only paths that contain this (several: a|b)")
	flag.BoolVar(&force, "force", false, "make them again")
	list := flag.Bool("list", false, "list the paths")
	flag.Parse()
	if labDir == "" {
		log.Fatal("-lab is needed")
	}
	media = filepath.Join(labDir, "media")
	check(os.MkdirAll(filepath.Join(labDir, "cache"), 0o755))
	failed := 0
	for _, s := range steps() {
		if *only != "" && !containsAny(s.path, strings.Split(*only, "|")) {
			continue
		}
		if *list {
			fmt.Println(s.path)
			continue
		}
		out := filepath.Join(media, s.path)
		if strings.HasPrefix(s.path, "../") {
			out = filepath.Join(labDir, s.path[3:])
		}
		if _, err := os.Stat(out); err == nil && !force {
			continue
		}
		start := time.Now()
		if err := run(s, out); err != nil {
			failed++
			fmt.Printf("FAILED  %s: %v\n", s.path, err)
			continue
		}
		fmt.Printf("%6.1fs %s\n", time.Since(start).Seconds(), s.path)
	}
	if failed > 0 {
		os.Exit(1)
	}
}

func containsAny(s string, l []string) bool {
	for _, x := range l {
		if x != "" && strings.Contains(s, x) {
			return true
		}
	}
	return false
}

func run(s step, out string) (err error) {
	defer func() {
		if r := recover(); r != nil {
			err = fmt.Errorf("%v", r)
		}
	}()
	check(os.MkdirAll(filepath.Dir(out), 0o755))
	// Made in the cache folder and moved: the servers never show a half file.
	tmp := filepath.Join(labDir, "cache", fmt.Sprintf("making-%x%s", hash(out), filepath.Ext(out)))
	_ = os.RemoveAll(tmp)
	if err := s.make(tmp); err != nil {
		_ = os.RemoveAll(tmp)
		return err
	}
	if force {
		_ = os.RemoveAll(out)
	}
	return os.Rename(tmp, out)
}

/* ---------- Tools ---------- */

func tool(name string, args ...string) error {
	cmd := exec.Command(name, args...)
	b, err := cmd.CombinedOutput()
	if err != nil {
		// mkvmerge says 1 for a warning.
		if x, ok := err.(*exec.ExitError); ok && filepath.Base(name) == "mkvmerge" && x.ExitCode() == 1 {
			return nil
		}
		return fmt.Errorf("%s: %w\n%s", name, err, tail(string(b), 1500))
	}
	return nil
}

func tail(s string, n int) string {
	if len(s) > n {
		return "…" + s[len(s)-n:]
	}
	return s
}

func ff(args ...string) error {
	return tool("ffmpeg", append([]string{"-hide_banner", "-loglevel", "error", "-nostdin", "-y"}, args...)...)
}

func temp(name string) string { return filepath.Join(labDir, "cache", "tmp-"+name) }

func write(p, text string) { check(os.WriteFile(p, []byte(text), 0o644)) }

/* ---------- Clips ---------- */

// A track is one sound of a clip with its encoder arguments.
type track struct {
	sound
	Codec []string // ffmpeg arguments without the stream specifier: "-c", "ac3", "-b", "448k"
	Name  string   // the track's title
	Tag   string   // ISO 639-2
	Off   bool     // not the default
}

// A clip is a picture with its sounds, encoded by one ffmpeg.
type clip struct {
	picture
	V      []string // video encoder arguments
	Pre    []string // filters between the picture and the encoder, as -vf
	Tracks []track
	Mux    []string // before the output name
}

func pixFmt(p picture) string {
	if p.Depth > 8 {
		return "yuv420p10le"
	}
	return "yuv420p"
}

func (c clip) colour() []string {
	switch {
	case c.Transfer == "dv5":
		return []string{"-color_range", "pc"}
	case c.Transfer == "pq":
		return []string{"-color_primaries", "bt2020", "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-color_range", "tv"}
	case c.Transfer == "hlg":
		return []string{"-color_primaries", "bt2020", "-color_trc", "arib-std-b67", "-colorspace", "bt2020nc", "-color_range", "tv"}
	case c.Matrix == "601":
		return []string{"-color_primaries", "smpte170m", "-color_trc", "smpte170m", "-colorspace", "smpte170m", "-color_range", "tv"}
	}
	return []string{"-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv"}
}

// encode makes out with ffmpeg: frames and samples come through pipes.
func (c clip) encode(out string) error {
	col := c.colour()
	args := []string{"-hide_banner", "-loglevel", "error", "-nostdin", "-y",
		"-f", "rawvideo", "-pix_fmt", pixFmt(c.picture), "-s", fmt.Sprintf("%dx%d", c.W, c.H), "-r", fmt.Sprintf("%d/%d", c.Num, c.Den)}
	args = append(args, col...)
	args = append(args, "-i", "pipe:0")
	for i, t := range c.Tracks {
		args = append(args, "-f", "f32le", "-ar", fmt.Sprint(t.Rate), "-ac", fmt.Sprint(t.Channels), "-channel_layout", layoutOf(t.Channels),
			"-i", fmt.Sprintf("pipe:%d", 3+i))
	}
	args = append(args, "-map", "0:v")
	for i := range c.Tracks {
		args = append(args, "-map", fmt.Sprintf("%d:a", i+1))
	}
	if len(c.Pre) > 0 {
		args = append(args, "-vf", strings.Join(c.Pre, ","))
	}
	args = append(args, "-threads", "6")
	args = append(args, c.V...)
	args = append(args, col...)
	for i, t := range c.Tracks {
		for j := 0; j < len(t.Codec); j += 2 {
			args = append(args, fmt.Sprintf("%s:a:%d", t.Codec[j], i), t.Codec[j+1])
		}
		args = append(args, fmt.Sprintf("-metadata:s:a:%d", i), "language="+t.Tag, fmt.Sprintf("-metadata:s:a:%d", i), "title="+t.Name)
		disp := "default"
		if t.Off {
			disp = "0"
		}
		args = append(args, fmt.Sprintf("-disposition:a:%d", i), disp)
	}
	args = append(args, "-strict", "-2")
	args = append(args, c.Mux...)
	args = append(args, out)

	cmd := exec.Command("ffmpeg", args...)
	var errs strings.Builder
	cmd.Stderr = &errs
	stdin, err := cmd.StdinPipe()
	check(err)
	var ends []*os.File
	var pipes []io.WriteCloser
	for range c.Tracks {
		r, w, err := os.Pipe()
		check(err)
		cmd.ExtraFiles = append(cmd.ExtraFiles, r)
		ends = append(ends, r)
		pipes = append(pipes, w)
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	for _, r := range ends {
		_ = r.Close()
	}
	for i, t := range c.Tracks {
		go func() {
			_ = t.write(pipes[i])
			_ = pipes[i].Close()
		}()
	}
	werr := newPainter(c.picture).write(stdin)
	_ = stdin.Close()
	if err := cmd.Wait(); err != nil {
		return fmt.Errorf("ffmpeg: %w (%v)\n%s", err, werr, tail(errs.String(), 1500))
	}
	return nil
}

/* ---------- Matroska ---------- */

type sub struct {
	File    string
	Tag     string
	Name    string
	Default bool
	Forced  bool
}

type chapter struct {
	At   float64
	Name string
}

type mkv struct {
	Subs     []sub
	Chapters []chapter
	Fonts    []string
	Title    string
	Extra    []string // mkvmerge options before the first input
	InExtra  []string // options for the first input
}

func stampOf(t float64) string {
	return fmt.Sprintf("%02d:%02d:%06.3f", int(t)/3600, int(t)/60%60, t-float64(int(t)/60*60))
}

// mux puts in (made by ffmpeg) and the rest into a Matroska file.
func (m mkv) mux(in, out string) error { return m.muxWith(in, "", out) }

// muxWith takes the sounds from another file than the picture.
func (m mkv) muxWith(in, sounds, out string) error {
	args := []string{"-q", "-o", out}
	if m.Title != "" {
		args = append(args, "--title", m.Title)
	}
	if len(m.Chapters) > 0 {
		var b strings.Builder
		for i, c := range m.Chapters {
			fmt.Fprintf(&b, "CHAPTER%02d=%s\nCHAPTER%02dNAME=%s\n", i+1, stampOf(c.At), i+1, c.Name)
		}
		p := temp(fmt.Sprintf("chapters-%x.txt", hash(out)))
		write(p, b.String())
		defer os.Remove(p)
		args = append(args, "--chapter-charset", "UTF-8", "--chapters", p)
	}
	args = append(args, m.Extra...)
	for _, f := range m.Fonts {
		args = append(args, "--attachment-mime-type", "font/ttf", "--attach-file", f)
	}
	args = append(args, m.InExtra...)
	args = append(args, in)
	if sounds != "" {
		args = append(args, "--no-video", sounds)
	}
	for _, s := range m.Subs {
		yes := func(b bool) string {
			if b {
				return "0:yes"
			}
			return "0:no"
		}
		args = append(args, "--language", "0:"+s.Tag, "--track-name", "0:"+s.Name, "--default-track-flag", yes(s.Default), "--forced-display-flag", yes(s.Forced), "--sub-charset", "0:UTF-8", s.File)
	}
	return tool("mkvmerge", args...)
}

// film makes a Matroska file of a clip in one go.
func film(c clip, m mkv) func(string) error {
	return func(out string) error {
		mid := temp(fmt.Sprintf("mid-%x.mkv", hash(out)))
		defer os.Remove(mid)
		if err := c.encode(mid); err != nil {
			return err
		}
		if c.Transfer == "pq" {
			m.InExtra = append(append([]string{}, m.InExtra...), masteringArgs...)
		}
		return m.mux(mid, out)
	}
}

// masteringArgs say in the Matroska header what the stream's own HDR10
// metadata says (hdr10Params), as releases do.
var masteringArgs = []string{"--max-content-light", "0:4000", "--max-frame-light", "0:203", "--max-luminance", "0:1000", "--min-luminance", "0:0.0001",
	"--chromaticity-coordinates", "0:0.68,0.32,0.265,0.69,0.15,0.06", "--white-colour-coordinates", "0:0.3127,0.329"}
