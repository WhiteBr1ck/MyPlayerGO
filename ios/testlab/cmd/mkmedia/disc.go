package main

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

// A disc is a decrypted Blu-ray folder of our own clips: a main title of
// two clips and an extra of its own, with chapters. Good enough for players
// that read playlists; there is no menu (index.bdmv and MovieObject.bdmv
// only say "play the first playlist").
type disc struct {
	title string
	uhd   bool
	dovi  string // "", "mel", "fel": a second HEVC stream on PID 0x1015
	theme int
}

type discClip struct {
	name string
	dur  float64
	file string
	st   uint32 // first and last picture, 45 kHz
	en   uint32
}

const (
	pidVideo = 0x1011
	pidEL    = 0x1015
	pidAudio = 0x1100
	pidSub   = 0x1200
)

func (d disc) folder(out string) error {
	for _, p := range []string{"STREAM", "PLAYLIST", "CLIPINF", "META/DL", "AUXDATA", "BDJO", "JAR", "BACKUP/PLAYLIST", "BACKUP/CLIPINF"} {
		check(os.MkdirAll(filepath.Join(out, "BDMV", p), 0o755))
	}
	check(os.MkdirAll(filepath.Join(out, "CERTIFICATE/BACKUP"), 0o755))
	clips := []*discClip{{name: "00001", dur: 75}, {name: "00002", dur: 75}, {name: "00003", dur: 70}}
	parts := []string{"正片 第一段", "正片 第二段", "花絮"}
	for i, c := range clips {
		c.file = filepath.Join(out, "BDMV/STREAM", c.name+".m2ts")
		if err := d.stream(c, parts[i], i); err != nil {
			return err
		}
		if err := c.times(); err != nil {
			return err
		}
		d.put(out, "CLIPINF/"+c.name+".clpi", d.clpi(c))
	}
	d.put(out, "PLAYLIST/00800.mpls", d.mpls(clips[:2], 25))
	d.put(out, "PLAYLIST/00801.mpls", d.mpls(clips[2:], 35))
	d.put(out, "index.bdmv", d.index())
	d.put(out, "MovieObject.bdmv", movieObject())
	write(filepath.Join(out, "BDMV/META/DL/bdmt_eng.xml"), fmt.Sprintf(`<?xml version="1.0" encoding="utf-8"?>
<disclib xmlns="urn:BDA:bdmv;disclib"><di:discinfo xmlns:di="urn:BDA:bdmv;discinfo"><di:title><di:name>%s</di:name></di:title></di:discinfo></disclib>
`, esc(d.title)))
	return nil
}

func (d disc) put(out, rel string, b []byte) {
	check(os.WriteFile(filepath.Join(out, "BDMV", rel), b, 0o644))
	check(os.WriteFile(filepath.Join(out, "BDMV/BACKUP", rel), b, 0o644))
}

// stream makes one .m2ts with Blu-ray's PIDs.
func (d disc) stream(c *discClip, part string, i int) error {
	pic := picture{W: 1920, H: 1080, Num: 24000, Den: 1001, Dur: c.dur, Title: d.title, Lines: []string{part + "  " + c.name + ".m2ts"}, Theme: d.theme + i}
	v := x264("21", "-bf", "2", "-x264-params", "bluray-compat=1:level=41:vbv-maxrate=40000:vbv-bufsize=30000:keyint=24:slices=4:open-gop=0")
	if d.uhd {
		pic.W, pic.H, pic.Depth, pic.Transfer, pic.Matrix = 3840, 2160, 10, "pq", "2020"
		v = []string{"-c:v", "libx265", "-preset", "superfast", "-crf", "22", "-pix_fmt", "yuv420p10le", "-x265-params", "log-level=error:keyint=24:aud=1:" + hdr10Params}
		pic.Lines = append(pic.Lines, "UHD Blu-ray, Dolby Vision Profile 7 "+strings.ToUpper(d.dovi))
	}
	mid := temp("disc-" + c.name + ".mkv")
	defer os.Remove(mid)
	tr := []track{voice("en", "eng", "Main sound, Dolby Digital", "", 6, ac3("640k")), voice("zh", "chi", "国语，杜比数字", "", 2, ac3("256k"))}
	if err := (clip{picture: pic, V: v}).with(tr...).encode(mid); err != nil {
		return err
	}
	sup, sup2 := temp("disc-zh.sup"), temp("disc-en.sup")
	defer os.Remove(sup)
	defer os.Remove(sup2)
	check(pgs(sup, cues(c.dur, 5, 3, said(linesZh)), 1920, 1080))
	check(pgs(sup2, cues(c.dur, 5, 3, said(linesEn)), 1920, 1080))
	args := []string{"-i", mid, "-i", sup, "-i", sup2}
	maps := []string{"-map", "0:v", "-map", "0:a", "-map", "1:s", "-map", "2:s"}
	ids := []string{"-streamid", fmt.Sprintf("0:%d", pidVideo), "-streamid", fmt.Sprintf("1:%d", pidAudio), "-streamid", fmt.Sprintf("2:%d", pidAudio+1),
		"-streamid", fmt.Sprintf("3:%d", pidSub), "-streamid", fmt.Sprintf("4:%d", pidSub+1)}
	if d.dovi != "" {
		// The enhancement layer as a stream of its own, RPU inside.
		el := temp("disc-el.hevc")
		defer os.Remove(el)
		if err := enhancement(mid, el, pic, d.dovi); err != nil {
			return err
		}
		elk := temp("disc-el.mkv")
		defer os.Remove(elk)
		if err := tool("mkvmerge", "-q", "-o", elk, "--default-duration", "0:24000/1001p", el); err != nil {
			return err
		}
		args = append(args, "-i", elk)
		maps = append(maps, "-map", "3:v")
		ids = append(ids, "-streamid", fmt.Sprintf("5:%d", pidEL))
	}
	args = append(args, maps...)
	args = append(args, "-c", "copy")
	args = append(args, ids...)
	args = append(args, "-metadata:s:a:0", "language=eng", "-metadata:s:a:1", "language=chi", "-metadata:s:s:0", "language=chi", "-metadata:s:s:1", "language=eng",
		"-mpegts_pmt_start_pid", "256", "-mpegts_m2ts_mode", "1", "-muxrate", map[bool]string{true: "80M", false: "40M"}[d.uhd], "-f", "mpegts", c.file)
	return ff(args...)
}

// times reads when the clip's first and last picture are shown.
func (c *discClip) times() error {
	b, err := exec.Command("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts", "-of", "csv=p=0", c.file).Output()
	if err != nil {
		return err
	}
	var first, last int64 = 1 << 62, -1
	for _, l := range strings.Fields(string(b)) {
		if n, err := strconv.ParseInt(strings.Trim(l, ","), 10, 64); err == nil {
			first, last = min(first, n), max(last, n)
		}
	}
	if last < 0 {
		return fmt.Errorf("%s has no pictures", c.file)
	}
	c.st, c.en = uint32(first/2), uint32((last+3754)/2)
	return nil
}

type packer struct{ bytes.Buffer }

func (p *packer) n(size int, v uint32) *packer {
	for i := size - 1; i >= 0; i-- {
		p.WriteByte(byte(v >> (8 * i)))
	}
	return p
}
func (p *packer) s(s string) *packer { p.WriteString(s); return p }
func (p *packer) zero(n int) *packer { p.Write(make([]byte, n)); return p }

// sized puts a length of size bytes in front of what f writes.
func (p *packer) sized(size int, f func(*packer)) *packer {
	var q packer
	f(&q)
	p.n(size, uint32(q.Len()))
	p.Write(q.Bytes())
	return p
}

func (d disc) version() string {
	if d.uhd {
		return "0300"
	}
	return "0200"
}

func (d disc) videoAttr() []byte {
	if d.uhd {
		return []byte{0x24, 0x81, 0x12, 0} // HEVC, 2160p 23.976, HDR10 BT.2020
	}
	return []byte{0x1B, 0x61} // AVC, 1080p 23.976
}

// mpls is a playlist of clips with a chapter every step seconds.
func (d disc) mpls(clips []*discClip, step float64) []byte {
	var app, list, marks packer
	app.sized(4, func(p *packer) { p.zero(1).n(1, 1).zero(2).zero(8).zero(2) }) // sequential playback, no restrictions
	entry := func(p *packer, pid uint32, attr []byte) {
		p.sized(1, func(q *packer) { q.n(1, 1).n(2, pid).zero(6) })
		p.sized(1, func(q *packer) { q.Write(attr); q.zero(5 - len(attr)) })
	}
	list.sized(4, func(p *packer) {
		p.zero(2).n(2, uint32(len(clips))).n(2, 0)
		for i, c := range clips {
			p.sized(2, func(p *packer) {
				p.s(c.name).s("M2TS")
				conn := uint32(1)
				if i > 0 {
					conn = 5 // seamless
				}
				p.n(2, conn).n(1, 0).n(4, c.st).n(4, c.en).zero(8).n(1, 0).n(1, 0).n(2, 0)
				p.sized(2, func(p *packer) {
					nEL := uint32(0)
					if d.dovi != "" {
						nEL = 1
					}
					p.zero(2).n(1, 1).n(1, 2).n(1, 2).n(1, 0).n(1, 0).n(1, 0).n(1, 0).n(1, nEL).zero(4)
					entry(p, pidVideo, d.videoAttr())
					entry(p, pidAudio, append([]byte{0x81, 0x61}, "eng"...))
					entry(p, pidAudio+1, append([]byte{0x81, 0x31}, "zho"...))
					entry(p, pidSub, append([]byte{0x90}, "zho"...))
					entry(p, pidSub+1, append([]byte{0x90}, "eng"...))
					if nEL > 0 {
						entry(p, pidEL, []byte{0x24, 0x61, 0x22, 0})
					}
				})
			})
		}
	})
	n := uint32(0)
	var ms packer
	for i, c := range clips {
		for t := 0.0; t < c.dur-5; t += step {
			ms.n(1, 0).n(1, 1).n(2, uint32(i)).n(4, c.st+uint32(t*45000)).n(2, 0xFFFF).n(4, 0)
			n++
		}
	}
	marks.sized(4, func(p *packer) { p.n(2, n); p.Write(ms.Bytes()) })
	var out packer
	plAt := uint32(40 + app.Len())
	out.s("MPLS").s(d.version()).n(4, plAt).n(4, plAt+uint32(list.Len())).n(4, 0).zero(20)
	out.Write(app.Bytes())
	out.Write(list.Bytes())
	out.Write(marks.Bytes())
	return out.Bytes()
}

// clpi is a clip's information: one time sequence, its streams, and an
// entry point map with every key frame (one a second).
func (d disc) clpi(c *discClip) []byte {
	fi, err := os.Stat(c.file)
	check(err)
	packets := uint32(fi.Size() / 192)
	rate := uint32(fi.Size() / 192 * 188 * 8 / int64(c.dur) / 8)
	var ci, seq, prog, cpi, mark packer
	ci.sized(4, func(p *packer) {
		p.zero(2).n(1, 1).n(1, 1).n(4, 0).n(4, rate).n(4, packets).zero(128)
		p.sized(2, func(p *packer) { p.n(1, 0x80).s("HDMV").zero(25) })
	})
	seq.sized(4, func(p *packer) {
		p.zero(1).n(1, 1).n(4, 0).n(1, 1).n(1, 0)
		p.n(2, 0x1001).n(4, 0).n(4, c.st).n(4, c.en)
	})
	stream := func(p *packer, pid uint32, attr []byte) {
		p.n(2, pid)
		p.sized(1, func(q *packer) { q.Write(attr); q.zero(21 - len(attr)) })
	}
	prog.sized(4, func(p *packer) {
		n := uint32(5)
		if d.dovi != "" {
			n = 6
		}
		p.zero(1).n(1, 1).n(4, 0).n(2, 0x100).n(1, n).n(1, 0)
		stream(p, pidVideo, d.videoAttr())
		if d.dovi != "" {
			stream(p, pidEL, []byte{0x24, 0x61, 0x22, 0})
		}
		stream(p, pidAudio, append([]byte{0x81, 0x61}, "eng"...))
		stream(p, pidAudio+1, append([]byte{0x81, 0x31}, "zho"...))
		stream(p, pidSub, append([]byte{0x90}, "zho"...))
		stream(p, pidSub+1, append([]byte{0x90}, "eng"...))
	})
	keys := keyPackets(c.file)
	cpi.sized(4, func(p *packer) {
		p.n(2, 1).zero(1).n(1, 1)
		// One stream's entry: pid, 10 reserved bits, type 1, coarse and
		// fine counts, then the map's address.
		type fine struct{ pts, spn uint32 }
		var fines []fine
		type coarse struct{ ref, pts, spn uint32 }
		var coarses []coarse
		for i, k := range keys {
			p45 := uint32(k.pts / 2)
			co := coarse{uint32(i), p45 >> 18 & 0x3FFF, k.spn}
			if len(coarses) == 0 || coarses[len(coarses)-1].pts != co.pts || coarses[len(coarses)-1].spn>>17 != co.spn>>17 {
				coarses = append(coarses, co)
			}
			fines = append(fines, fine{p45 >> 8 & 0x7FF, k.spn & 0x1FFFF})
		}
		p.n(2, pidVideo)
		v := uint64(1)<<34 | uint64(len(coarses))<<18 | uint64(len(fines))
		p.n(2, uint32(v>>32)).n(4, uint32(v)).n(4, 14)
		p.n(4, uint32(4+8*len(coarses)))
		for _, co := range coarses {
			p.n(4, co.ref<<14|co.pts).n(4, co.spn)
		}
		for _, f := range fines {
			p.n(4, 1<<28|f.pts<<17|f.spn)
		}
	})
	mark.n(4, 0)
	var out packer
	at := []uint32{40 + uint32(ci.Len())}
	for _, b := range []*packer{&seq, &prog, &cpi} {
		at = append(at, at[len(at)-1]+uint32(b.Len()))
	}
	out.s("HDMV").s(d.version()).n(4, at[0]).n(4, at[1]).n(4, at[2]).n(4, at[3]).n(4, 0).zero(12)
	for _, b := range []*packer{&ci, &seq, &prog, &cpi, &mark} {
		out.Write(b.Bytes())
	}
	return out.Bytes()
}

type keyPacket struct {
	pts int64
	spn uint32
}

func keyPackets(file string) []keyPacket {
	b, err := exec.Command("ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "packet=pts,pos,flags", "-of", "csv=p=0", file).Output()
	check(err)
	var out []keyPacket
	for _, l := range strings.Split(string(b), "\n") {
		f := strings.Split(strings.TrimSpace(l), ",")
		if len(f) < 3 || !strings.HasPrefix(f[2], "K") {
			continue
		}
		var k keyPacket
		var pos int64
		if _, err := fmt.Sscan(f[0], &k.pts); err != nil {
			continue
		}
		if _, err := fmt.Sscan(f[1], &pos); err != nil {
			continue
		}
		k.spn = uint32(pos / 192)
		out = append(out, k)
	}
	return out
}

// index says: first playback and the only title are movie object 0.
func (d disc) index() []byte {
	var app, idx packer
	app.sized(4, func(p *packer) { p.zero(34) })
	idx.sized(4, func(p *packer) {
		object := func() { p.n(4, 1<<30).n(2, 0).n(2, 0).zero(4) }
		object() // first playback
		object() // top menu
		p.n(2, 1)
		object()
	})
	var out packer
	out.s("INDX").s(d.version()).n(4, 40+uint32(app.Len())).n(4, 0).zero(24)
	out.Write(app.Bytes())
	out.Write(idx.Bytes())
	return out.Bytes()
}

// movieObject has one object: play playlist 800.
func movieObject() []byte {
	var body packer
	body.sized(4, func(p *packer) {
		p.zero(4).n(2, 1)
		p.n(2, 0x8000).n(2, 1)
		p.n(4, 0x22800000).n(4, 800).n(4, 0)
	})
	var out packer
	out.s("MOBJ").s("0200").n(4, 0).zero(28)
	out.Write(body.Bytes())
	return out.Bytes()
}

// iso makes a UDF image of a disc folder with macOS's own tool.
func (d disc) iso(out string) error {
	dir := temp("iso-" + fmt.Sprintf("%x", hash(d.title)))
	_ = os.RemoveAll(dir)
	defer os.RemoveAll(dir)
	if err := d.folder(dir); err != nil {
		return err
	}
	return tool("hdiutil", "makehybrid", "-quiet", "-udf", "-udf-volume-name", "BDROM", "-o", out, dir)
}
