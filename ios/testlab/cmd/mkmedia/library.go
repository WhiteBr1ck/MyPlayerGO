package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"golang.org/x/text/encoding/simplifiedchinese"
	"golang.org/x/text/encoding/traditionalchinese"
)

// steps is the whole library.
func steps() []step {
	var l []step
	l = append(l, firstSet()...)
	l = append(l, formats()...)
	l = append(l, sounds()...)
	l = append(l, subtitles()...)
	l = append(l, hdr()...)
	l = append(l, broken()...)
	l = append(l, films()...)
	l = append(l, series()...)
	l = append(l, music()...)
	l = append(l, others()...)
	l = append(l, channels()...)
	l = append(l, big()...)
	return l
}

func fateFile(n string) string { return filepath.Join(labDir, "downloads/fate", n) }
func fontFile(n string) string { return filepath.Join(labDir, "downloads/fonts", n) }

const (
	fontMain  = "ZCOOL KuaiLe"
	fontFancy = "Pacifico"
)

func bothFonts() []string {
	return []string{fontFile("zcoolkuaile-ZCOOLKuaiLe-Regular.ttf"), fontFile("pacifico-Pacifico-Regular.ttf")}
}

// pic is a 1080p picture at film speed.
func pic(dur float64, theme int, title string, lines ...string) picture {
	return picture{W: 1920, H: 1080, Num: 24000, Den: 1001, Dur: dur, Title: title, Lines: lines, Theme: theme}
}

func (p picture) size(w, h int) picture { p.W, p.H = w, h; return p }
func (p picture) rate(num, den int) picture {
	p.Num, p.Den = num, den
	return p
}
func (p picture) hdr(transfer string) picture {
	p.Transfer, p.Matrix, p.Depth = transfer, "2020", 10
	return p
}
func (p picture) ten() picture { p.Depth = 10; return p }

// texts writes subtitle files into the cache for muxing; made when a step runs.
type text struct {
	ext, tag, name string
	lines          []string
	def, forced    bool
}

func withTexts(c clip, m mkv, texts ...text) func(string) error {
	return func(out string) error {
		for i, t := range texts {
			p := temp(fmt.Sprintf("sub-%x-%d.%s", hash(out), i, t.ext))
			defer os.Remove(p)
			step, on := 4.0, 3.0
			if t.forced {
				step = 20
			}
			l := cues(c.Dur, step, on, said(t.lines))
			switch t.ext {
			case "ass":
				write(p, ass(c.Dur, c.W, c.H, fontMain, fontFancy, l))
			case "sup":
				check(pgs(p, l, 1920, 1080))
			default:
				write(p, srt(l))
			}
			m.Subs = append(m.Subs, sub{File: p, Tag: t.tag, Name: t.name, Default: t.def, Forced: t.forced})
		}
		return film(c, m)(out)
	}
}

func h264hw(rate string) []string {
	return []string{"-c:v", "h264_videotoolbox", "-b:v", rate, "-g", "96", "-pix_fmt", "yuv420p"}
}
func hevchw(rate string) []string {
	return []string{"-c:v", "hevc_videotoolbox", "-b:v", rate, "-g", "96", "-pix_fmt", "yuv420p", "-tag:v", "hvc1"}
}

/* ---------- 测试 ---------- */

func formats() []step {
	d := "测试/格式/"
	zh := func(k []string) track { return voice("zh", "chi", "国语", "国语", 2, k) }
	name := func(n string) string { return n }
	mk := func(n string, c clip) step { return step{d + n, film(c, mkv{})} }
	vc1 := func(src, title string) func(string) error {
		// No VC-1 encoder: FFmpeg's sample, repeated, with our sound.
		return func(out string) error {
			wav := temp("vc1.wav")
			defer os.Remove(wav)
			w, err := os.Create(temp("vc1.f32"))
			check(err)
			defer os.Remove(w.Name())
			t := zh(ac3("256k"))
			t.Dur = 30
			check(t.write(w))
			_ = w.Close()
			long := temp("vc1-long.vc1")
			defer os.Remove(long)
			b, err := os.ReadFile(fateFile(src))
			check(err)
			var all []byte
			for len(all) < 12<<20 && len(all) < 25*len(b) {
				all = append(all, b...)
			}
			check(os.WriteFile(long, all, 0o644))
			return ff("-f", "vc1", "-r", "24000/1001", "-i", long, "-f", "f32le", "-ar", "48000", "-ac", "2", "-i", w.Name(),
				"-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "ac3", "-b:a", "256k", "-bsf:v", "setts=ts=N*1001/24000/TB", "-shortest", "-metadata:s:a:0", "language=chi", "-metadata", "title="+title, out)
		}
	}
	return []step{
		mk("H264 Hi10P 1080p24.mkv", clip{picture: pic(40, 1, "H.264 10-bit", "H264 Hi10P 1080p24.mkv", "High 10 profile: decoded in software on Apple devices").ten(),
			V: []string{"-c:v", "libx264", "-preset", "fast", "-crf", "21", "-pix_fmt", "yuv420p10le", "-g", "96"}}.with(zh(codec("flac")))),
		mk("AV1 8bit 1080p24.mkv", clip{picture: pic(40, 2, "AV1 8-bit", "AV1 8bit 1080p24.mkv", "AV1 8-bit, Opus stereo"),
			V: []string{"-c:v", "libsvtav1", "-preset", "9", "-crf", "32", "-pix_fmt", "yuv420p", "-g", "240", "-svtav1-params", "lp=6"}}.with(zh(opus("128k")))),
		mk("VP9 10bit 1080p24.mkv", clip{picture: pic(40, 3, "VP9 10-bit", "VP9 10bit 1080p24.mkv", "VP9 profile 2, Opus stereo").ten(),
			V: []string{"-c:v", "libvpx-vp9", "-b:v", "0", "-crf", "34", "-deadline", "realtime", "-cpu-used", "6", "-row-mt", "1", "-pix_fmt", "yuv420p10le", "-g", "120"}}.with(zh(opus("128k")))),
		{d + "HEVC 60p 2160p.mp4", clip{picture: pic(30, 4, "HEVC 2160p60", "HEVC 60p 2160p.mp4", "HEVC 8-bit, 59.94 fps, AAC 5.1").size(3840, 2160).rate(60000, 1001),
			V: hevchw("30M"), Mux: []string{"-movflags", "+faststart"}}.with(voice("en", "eng", "English, A A C, five point one", "AAC 5.1", 6, aac("384k"))).encode},
		{d + "H264 PCM 1080p24.m2ts", clip{picture: pic(40, 5, "M2TS", "H264 PCM 1080p24.m2ts", "H.264, Blu-ray LPCM 5.1, AC-3"),
			V: x264("21"), Mux: []string{"-f", "mpegts", "-mpegts_m2ts_mode", "1"}}.with(voice("en", "eng", "English, P C M, five point one", "", 6, codec("pcm_bluray")), zh(ac3("256k"))).encode},
		{d + "H264 1080i50 MP2.ts", clip{picture: pic(40, 6, "H.264 1080i50", "H264 1080i50 MP2.ts", "H.264 interlaced, top field first, MP2 stereo").rate(50, 1),
			Pre: []string{"interlace=scan=tff:lowpass=complex"}, V: x264("21", "-flags", "+ildct+ilme", "-x264opts", "tff=1")}.with(zh([]string{"-c", "mp2", "-b", "256k"})).encode},
		{d + "WMV2 WMA 720p25.wmv", clip{picture: pic(40, 0, "WMV", "WMV2 WMA 720p25.wmv", "Windows Media Video 8, WMA 2").size(1280, 720).rate(25, 1),
			V: []string{"-c:v", "wmv2", "-b:v", "4M", "-g", "100", "-pix_fmt", "yuv420p"}}.with(zh([]string{"-c", "wmav2", "-b", "192k"})).encode},
		{d + "H264 AAC 720p25.flv", clip{picture: pic(40, 1, "FLV", "H264 AAC 720p25.flv", "H.264 and AAC in Flash Video").size(1280, 720).rate(25, 1), V: x264("22")}.with(zh(aac("128k"))).encode},
		{d + "MPEG2 PAL 16x9 576i25.mpg", clip{picture: picture{W: 720, H: 576, Num: 50, Den: 1, Dur: 40, Title: "MPEG-2 PAL", Lines: []string{"MPEG2 PAL 16x9 576i25.mpg", "720 × 576, pixels wider than high: shown 16:9"}, Theme: 2, Matrix: "601"},
			Pre: []string{"interlace=scan=tff:lowpass=complex", "setsar=64/45"},
			V:   []string{"-c:v", "mpeg2video", "-b:v", "6M", "-maxrate", "8M", "-bufsize", "1835k", "-g", "15", "-bf", "2", "-flags", "+ildct+ilme", "-pix_fmt", "yuv420p"}, Mux: []string{"-f", "vob"}}.with(zh(ac3("192k"))).encode},
		{d + "ProRes 422 PCM 1080p25.mov", clip{picture: pic(15, 3, "ProRes 422", "ProRes 422 PCM 1080p25.mov", "ProRes 422 10-bit, PCM 24-bit").rate(25, 1).ten(),
			V: []string{"-c:v", "prores_ks", "-profile:v", "2", "-pix_fmt", "yuv422p10le"}}.with(zh(codec("pcm_s24le"))).encode},
		{d + "VC1 AC3 480i.mkv", vc1("vc1-SA10143.vc1", "VC-1")},
		{"测试/画面/竖屏 1080x1920.mp4", clip{picture: picture{W: 1080, H: 1920, Num: 30, Den: 1, Dur: 40, Title: "竖屏视频", Lines: []string{"竖屏 1080x1920.mp4", "H.264, 30 fps"}, Theme: 3}, V: x264("22"), Mux: []string{"-movflags", "+faststart"}}.with(zh(aac("128k"))).encode},
		{"测试/画面/手机横拍 旋转90度.mov", func(out string) error {
			mid := temp("rot.mov")
			defer os.Remove(mid)
			c := clip{picture: pic(30, 4, "旋转标记 90°", name("手机横拍 旋转90度.mov"), "Stored on its side: the file says to turn it by 90°").rate(30, 1), V: x264("22"), Pre: []string{"transpose=2"}}.with(zh(aac("128k")))
			if err := c.encode(mid); err != nil {
				return err
			}
			return ff("-display_rotation", "270", "-i", mid, "-c", "copy", out)
		}},
		{"测试/画面/21比9 2560x1080.mkv", film(clip{picture: pic(40, 5, "21:9", "21比9 2560x1080.mkv", "H.264, 2.37:1, no bars in the picture").size(2560, 1080), V: x264("22")}.with(zh(aac("128k"))), mkv{})},
		{"测试/画面/4比3 1440x1080.mkv", film(clip{picture: pic(40, 6, "4:3", "4比3 1440x1080.mkv", "H.264, 1.33:1").size(1440, 1080), V: x264("22")}.with(zh(aac("128k"))), mkv{})},
		{"测试/画面/黑边 2.39 在16比9里.mkv", film(clip{picture: pic(40, 0, "上下黑边", "黑边 2.39 在16比9里.mkv", "Black bars in the picture itself").size(1920, 804), Pre: []string{"pad=1920:1080:0:138:black"}, V: x264("22")}.with(zh(aac("128k"))), mkv{})},
	}
}

// sounds has a file for each kind of sound.
func sounds() []step {
	d := "测试/音频/"
	base := func(n, what string, theme int) clip {
		return clip{picture: pic(60, theme, what, n+".mkv").size(1280, 720), V: x264("24")}
	}
	one := func(n, what string, theme int, t track) step {
		return step{d + n + ".mkv", film(base(n, what, theme).with(t), mkv{})}
	}
	// ready takes a sound from the FFmpeg suite, repeated until it is as
	// long as the picture.
	ready := func(n, what, src, name string, theme, repeat int) step {
		return step{d + n + ".mkv", func(out string) error {
			mid, snd := temp("ready.mkv"), temp("ready"+filepath.Ext(src))
			defer os.Remove(mid)
			defer os.Remove(snd)
			c := base(n, what, theme)
			c.Lines = append(c.Lines, "The sound is a sample of FFmpeg's test suite, repeated")
			if err := c.encode(mid); err != nil {
				return err
			}
			b, err := os.ReadFile(fateFile(src))
			check(err)
			var all []byte
			for range repeat {
				all = append(all, b...)
			}
			check(os.WriteFile(snd, all, 0o644))
			return tool("mkvmerge", "-q", "-o", out, mid, "--language", "0:eng", "--track-name", "0:"+name, snd)
		}}
	}
	en := func(say, name string, ch int, k []string) track { return voice("en", "eng", say, name, ch, k) }
	return []step{
		one("AAC 7.1", "AAC 7.1", 0, en("A A C, seven point one", "AAC 7.1", 8, aac("512k"))),
		one("AC3 5.1", "Dolby Digital 5.1", 1, voice("zh", "chi", "杜比数字，五点一声道", "Dolby Digital 5.1", 6, ac3("640k"))),
		one("EAC3 5.1", "Dolby Digital Plus 5.1", 2, voice("zh", "chi", "杜比数字加，五点一声道", "Dolby Digital Plus 5.1", 6, eac3("640k"))),
		one("TrueHD 5.1", "Dolby TrueHD 5.1", 3, voice("zh", "chi", "杜比真高清，五点一声道", "Dolby TrueHD 5.1", 6, []string{"-c", "truehd", "-sample_fmt", "s32p"})),
		one("DTS 5.1", "DTS 5.1", 4, voice("zh", "chi", "五点一声道", "DTS 5.1", 6, dts("1509k"))),
		one("FLAC 7.1 24bit", "FLAC 7.1 24-bit", 5, en("Flack, seven point one", "FLAC 7.1", 8, []string{"-c", "flac", "-sample_fmt", "s32"})),
		one("PCM 7.1 24bit", "PCM 7.1 24-bit", 6, en("P C M, seven point one", "PCM 7.1", 8, codec("pcm_s24le"))),
		one("Opus 7.1", "Opus 7.1", 0, en("Opus, seven point one", "Opus 7.1", 8, opus("450k"))),
		one("MP3 2.0", "MP3", 1, en("M P three", "MP3", 2, mp3("320k"))),
		one("PCM 单声道", "PCM 单声道", 2, voice("zh", "chi", "单声道", "单声道", 1, codec("pcm_s16le"))),
		ready("TrueHD Atmos 7.1", "Dolby TrueHD + Atmos", "truehd-atmos.thd", "Dolby TrueHD 7.1 Atmos", 3, 60),
		ready("DTS-HD MA 7.1", "DTS-HD Master Audio 7.1", "dts-master_audio_7.1_24bit.dts", "DTS-HD MA 7.1", 4, 3),
		ready("DTS X 7.1.4", "DTS:X", "dts-dtsx_7.1.4_24bit.dts", "DTS:X 7.1.4", 5, 300),
		ready("EAC3 Atmos 7.1", "Dolby Digital Plus + Atmos", "eac3-the_great_wall_7.1.eac3", "Dolby Digital Plus 7.1 Atmos", 6, 10),
	}
}

func gbk(s string) []byte {
	b, err := simplifiedchinese.GBK.NewEncoder().String(s)
	check(err)
	return []byte(b)
}
func big5(s string) []byte {
	b, err := traditionalchinese.Big5.NewEncoder().String(s)
	check(err)
	return []byte(b)
}

func srtStep(p string, dur float64, lines []string, enc func(string) []byte) step {
	return step{p, func(out string) error {
		b := []byte(srt(cues(dur, 4, 3, said(lines))))
		if enc != nil {
			b = enc(string(b))
		}
		return os.WriteFile(out, b, 0o644)
	}}
}

func assStep(p string, dur float64, w, h int, font string) step {
	return step{p, func(out string) error {
		write(out, ass(dur, w, h, font, font, cues(dur, 4, 3, said(linesZh))))
		return nil
	}}
}

func supStep(p string, dur float64, lines []string) step {
	return step{p, func(out string) error { return pgs(out, cues(dur, 4, 3, said(lines)), 1920, 1080) }}
}

func subtitles() []step {
	d := "测试/字幕/"
	zh := voice("zh", "chi", "国语", "国语", 2, aac("128k"))
	c := func(n, what string, theme int) clip {
		return clip{picture: pic(90, theme, what, n), V: x264("23")}.with(zh)
	}
	ext := func(n string, theme int) step {
		return step{d + n + ".mp4", func() clip {
			k := c(n+".mp4", "外挂字幕", theme)
			k.Mux = []string{"-movflags", "+faststart"}
			return k
		}().encode}
	}
	return []step{
		{d + "ASS 特效 内嵌字体.mkv", withTexts(c("ASS 特效 内嵌字体.mkv", "ASS 特效", 1), mkv{Fonts: bothFonts()},
			text{ext: "ass", tag: "chi", name: "简体特效", lines: linesZh, def: true}, text{ext: "ass", tag: "jpn", name: "日本語", lines: linesJa})},
		{d + "PGS 图形字幕.mkv", withTexts(c("PGS 图形字幕.mkv", "PGS 图形字幕", 2), mkv{},
			text{ext: "sup", tag: "chi", name: "简体中文 PGS", lines: linesZh, def: true}, text{ext: "sup", tag: "eng", name: "English PGS", lines: linesEn}, text{ext: "sup", tag: "eng", name: "Forced PGS", lines: linesEn[:1], forced: true})},
		{d + "VobSub 图形字幕.mkv", func(out string) error {
			k := c("VobSub 图形字幕.mkv", "VobSub 图形字幕", 3)
			k.W, k.H, k.Matrix = 720, 480, "601"
			mid, sup := temp("vob.mkv"), temp("vob.sup")
			defer os.Remove(mid)
			defer os.Remove(sup)
			if err := k.encode(mid); err != nil {
				return err
			}
			check(pgs(sup, cues(90, 4, 3, said(linesZh)), 720, 480))
			return ff("-i", mid, "-fix_sub_duration", "-i", sup, "-map", "0", "-map", "1", "-c", "copy", "-c:s", "dvdsub", "-metadata:s:s:0", "language=chi", "-metadata:s:s:0", "title=简体中文 VobSub", out)
		}},
		ext("外挂 GBK 与 Big5", 4),
		srtStep(d+"外挂 GBK 与 Big5.chs.srt", 90, linesZh, gbk),
		srtStep(d+"外挂 GBK 与 Big5.cht.srt", 90, linesHant, big5),
		srtStep(d+"外挂 GBK 与 Big5.en.srt", 90, linesEn, nil),
		ext("外挂 ASS SUP VTT", 5),
		assStep(d+"外挂 ASS SUP VTT.zh-CN.ass", 90, 1920, 1080, "PingFang SC"),
		supStep(d+"外挂 ASS SUP VTT.zh.sup", 90, linesZh),
		textStep(d+"外挂 ASS SUP VTT.en.vtt", vtt(cues(90, 4, 3, said(linesEn)))),
		ext("外挂 VobSub", 6),
		{d + "外挂 VobSub.idx", func(out string) error { // .sub lands beside it
			sup, m := temp("ext.sup"), temp("ext.mkv")
			defer os.Remove(sup)
			defer os.Remove(m)
			check(pgs(sup, cues(90, 4, 3, said(linesZh)), 720, 480))
			if err := ff("-fix_sub_duration", "-i", sup, "-c:s", "dvdsub", "-metadata:s:s:0", "language=chi", m); err != nil {
				return err
			}
			if err := tool("mkvextract", m, "tracks", "0:"+strings.TrimSuffix(out, ".idx")); err != nil {
				return err
			}
			return os.Rename(strings.TrimSuffix(out, ".idx")+".sub", filepath.Join(media, d+"外挂 VobSub.sub"))
		}},
	}
}

func hdr() []step {
	d := "测试/HDR/"
	en := voice("en", "eng", "English, Dolby Digital Plus", "Dolby Digital Plus 5.1", 6, eac3("448k"))
	p := func(n, what, line, transfer string) picture {
		return pic(40, 1, what, n, line).size(3840, 2160).hdr(transfer)
	}
	q := func(params string) []string {
		return []string{"-c:v", "libx265", "-preset", "superfast", "-crf", "20", "-pix_fmt", "yuv420p10le", "-x265-params", "log-level=error:keyint=48:aud=1:" + params}
	}
	p5 := q("repeat-headers=1:range=full")
	pq := q(hdr10Params)
	made := func(n, what, line, transfer string, v []string, work func(int) func(in, out string) error) step {
		c := clip{picture: p(n, what, line, transfer), V: v}.with(en)
		return step{d + n, reworked(c, mkv{}, work(c.frames()))}
	}
	dv := func(profile string) func(int) func(in, out string) error {
		return func(n int) func(in, out string) error { return dovi(profile, n) }
	}
	layers := func(what string) func(int) func(in, out string) error {
		return func(int) func(in, out string) error { return layered(p("", "", "", "pq"), what) }
	}
	copied := func(n, src string) step {
		return step{d + n, func(out string) error {
			return exec.Command("cp", "-c", filepath.Join(labDir, "downloads/hdr", src), out).Run()
		}}
	}
	return []step{
		{d + "HLG 2160p.mp4", clip{picture: p("HLG 2160p.mp4", "HLG", "HEVC 10-bit, HLG, BT.2020", "hlg"), V: append(q(hlgParams), "-tag:v", "hvc1"), Mux: []string{"-movflags", "+faststart"}}.with(voice("en", "eng", "English", "English", 2, aac("192k"))).encode},
		made("HDR10+ 2160p.mkv", "HDR10+", "HEVC 10-bit, PQ, dynamic metadata: a scene every two seconds", "pq", pq, func(n int) func(in, out string) error { return hdr10plus(n) }),
		made("Dolby Vision P5 2160p.mp4", "Dolby Vision Profile 5", "IPT-PQ-C2, no fallback: green and purple where it isn't understood", "dv5", p5, dv("5")),
		made("Dolby Vision P5 2160p.mkv", "Dolby Vision Profile 5", "IPT-PQ-C2, no fallback: green and purple where it isn't understood", "dv5", p5, dv("5")),
		made("Dolby Vision P8.1 2160p.mkv", "Dolby Vision Profile 8.1", "HDR10 underneath", "pq", pq, dv("8.1")),
		made("Dolby Vision P8.1 2160p.mp4", "Dolby Vision Profile 8.1", "HDR10 underneath", "pq", pq, dv("8.1")),
		made("Dolby Vision P8.4 2160p.mp4", "Dolby Vision Profile 8.4", "HLG underneath, as iPhones record", "hlg", q(hlgParams), dv("8.4")),
		made("Dolby Vision P7 MEL 2160p.mkv", "Dolby Vision Profile 7 MEL", "HDR10 underneath, minimal enhancement layer in the same stream", "pq", pq, layers("mel")),
		made("Dolby Vision P7 FEL 2160p.mkv", "Dolby Vision Profile 7 FEL", "HDR10 underneath, full enhancement layer (neutral) in the same stream", "pq", pq, layers("fel")),
		copied("Test Jellyfin 1080p DV P5.mp4", "Test Jellyfin 1080p DV P5.mp4"),
		copied("Test Jellyfin 1080p DV P8.1.mp4", "Test Jellyfin 1080p DV P8.1.mp4"),
		copied("Test Jellyfin 1080p DV P8.4.mp4", "Test Jellyfin 1080p DV P8.4.mp4"),
		copied("Test Jellyfin 4K DV P5.mp4", "Test Jellyfin 4K DV P5.mp4"),
		copied("Test Jellyfin 1080p AV1 HDR10 10M.mp4", "Test Jellyfin 1080p AV1 HDR10 10M.mp4"),
		copied("Test Jellyfin 4K HEVC HDR10 50M.mp4", "Test Jellyfin 4K HEVC HDR10 50M.mp4"),
	}
}

func broken() []step {
	d := "测试/损坏/"
	zh := voice("zh", "chi", "国语", "国语", 2, aac("128k"))
	c := func(n, what string) clip {
		return clip{picture: pic(90, 4, what, n), V: x264("21")}.with(zh)
	}
	cut := func(n, what string, keep float64, more ...string) step {
		return step{d + n, func(out string) error {
			full := temp("full" + filepath.Ext(n))
			defer os.Remove(full)
			k := c(n, what)
			k.Mux = more
			if err := k.encode(full); err != nil {
				return err
			}
			b, err := os.ReadFile(full)
			check(err)
			return os.WriteFile(out, b[:int(float64(len(b))*keep)], 0o644)
		}}
	}
	return []step{
		{d + "没有索引 no cues.mkv", film(c("没有索引 no cues.mkv", "没有 Cues"), mkv{Extra: []string{"--no-cues"}})},
		cut("截断的 60%.mkv", "截断的 MKV", 0.6),
		cut("截断的 moov 在前.mp4", "截断的 MP4", 0.6, "-movflags", "+faststart"),
		cut("截断的 没有 moov.mp4", "没有 moov", 0.6),
		{d + "数据损坏.mkv", func(out string) error {
			full := temp("damaged.mkv")
			defer os.Remove(full)
			if err := film(c("数据损坏.mkv", "数据损坏"), mkv{})(full); err != nil {
				return err
			}
			b, err := os.ReadFile(full)
			check(err)
			for i := len(b) / 4; i < len(b)*3/4; i += len(b) / 40 { // twenty holes of 2 KB
				for j := range 2048 {
					b[i+j] = byte(hash(fmt.Sprint(i, j)))
				}
			}
			return os.WriteFile(out, b, 0o644)
		}},
		{d + "不是视频.mkv", func(out string) error {
			b := make([]byte, 3<<20)
			for i := range b {
				b[i] = byte(i * i >> 3)
			}
			return os.WriteFile(out, b, 0o644)
		}},
		{d + "空文件.mp4", func(out string) error { return os.WriteFile(out, nil, 0o644) }},
	}
}
