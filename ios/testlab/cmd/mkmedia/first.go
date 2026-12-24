package main

func aac(k string) []string   { return []string{"-c", "aac", "-b", k} }
func ac3(k string) []string   { return []string{"-c", "ac3", "-b", k} }
func eac3(k string) []string  { return []string{"-c", "eac3", "-b", k} }
func dts(k string) []string   { return []string{"-c", "dca", "-b", k} }
func opus(k string) []string  { return []string{"-c", "libopus", "-b", k} }
func mp3(k string) []string   { return []string{"-c", "libmp3lame", "-b", k} }
func codec(c string) []string { return []string{"-c", c} }

func x264(crf string, more ...string) []string {
	return append([]string{"-c:v", "libx264", "-preset", "fast", "-crf", crf, "-pix_fmt", "yuv420p", "-g", "96"}, more...)
}

func x265(crf, params string, tenBit bool) []string {
	pf := "yuv420p"
	if tenBit {
		pf = "yuv420p10le"
	}
	if params != "" {
		params = ":" + params
	}
	return []string{"-c:v", "libx265", "-preset", "fast", "-crf", crf, "-pix_fmt", pf, "-x265-params", "log-level=error:pools=6:keyint=96" + params}
}

const hdr10Params = "hdr10=1:repeat-headers=1:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:range=limited:" +
	"master-display=G(13250,34500)B(7500,3000)R(34000,16000)WP(15635,16450)L(10000000,1):max-cll=4000,203"
const hlgParams = "repeat-headers=1:colorprim=bt2020:transfer=arib-std-b67:colormatrix=bt2020nc:range=limited"

// voice is a track that says its language and codec.
func voice(lang, tag, say, name string, ch int, codec []string) track {
	return track{sound: sound{Channels: ch, Rate: 48000, Lang: lang, Say: say, Key: ch}, Codec: codec, Name: name, Tag: tag}
}

func (c clip) with(tracks ...track) clip {
	for i := range tracks {
		tracks[i].Dur = c.Dur
		tracks[i].Off = i > 0
	}
	c.Tracks = tracks
	return c
}

// firstSet is enough to work with: eight files of different kinds.
func firstSet() []step {
	return []step{
		{"测试/格式/H264 AAC 1080p24.mp4", clip{
			picture: picture{W: 1920, H: 1080, Num: 24000, Den: 1001, Dur: 60, Title: "H.264 1080p", Lines: []string{"H264 AAC 1080p24.mp4", "H.264 8-bit, 23.976 fps, AAC stereo"}, Theme: 0},
			V:       x264("21"), Mux: []string{"-movflags", "+faststart"},
		}.with(voice("zh", "chi", "国语，立体声", "国语", 2, aac("160k"))).encode},
		{"测试/格式/HEVC10 HDR10 EAC3 2160p24.mkv", film(clip{
			picture: picture{W: 3840, H: 2160, Num: 24000, Den: 1001, Dur: 40, Title: "HDR10 2160p", Lines: []string{"HEVC10 HDR10 EAC3 2160p24.mkv", "HEVC 10-bit, PQ, BT.2020, E-AC-3 5.1"}, Theme: 1, Transfer: "pq", Matrix: "2020", Depth: 10},
			V:       x265("20", hdr10Params, true),
		}.with(voice("en", "eng", "English, Dolby Digital Plus, five point one", "Dolby Digital Plus 5.1", 6, eac3("640k"))), mkv{})},
		{"测试/格式/MPEG2 AC3 1080i50.ts", clip{
			picture: picture{W: 1920, H: 1080, Num: 50, Den: 1, Dur: 40, Title: "MPEG-2 1080i50", Lines: []string{"MPEG2 AC3 1080i50.ts", "MPEG-2, 25 frames interlaced, top field first, AC-3 stereo"}, Theme: 2},
			Pre:     []string{"interlace=scan=tff:lowpass=complex"},
			V:       []string{"-c:v", "mpeg2video", "-b:v", "14M", "-maxrate", "18M", "-bufsize", "8M", "-g", "12", "-bf", "2", "-flags", "+ildct+ilme", "-pix_fmt", "yuv420p"},
			Mux:     []string{"-mpegts_service_id", "1", "-metadata", "service_name=MPG 1080i"},
		}.with(voice("zh", "chi", "国语，杜比数字", "国语", 2, ac3("256k"))).encode},
		{"测试/格式/AV1 10bit Opus 1080p60.mkv", film(clip{
			picture: picture{W: 1920, H: 1080, Num: 60, Den: 1, Dur: 40, Title: "AV1 1080p60", Lines: []string{"AV1 10bit Opus 1080p60.mkv", "AV1 10-bit, 60 fps, Opus 5.1"}, Theme: 3, Depth: 10},
			V:       []string{"-c:v", "libsvtav1", "-preset", "9", "-crf", "30", "-pix_fmt", "yuv420p10le", "-g", "240", "-svtav1-params", "lp=6"},
		}.with(voice("en", "eng", "English, Opus, five point one", "Opus 5.1", 6, opus("320k"))), mkv{})},
		{"测试/格式/VP9 Opus 720p30.webm", clip{
			picture: picture{W: 1280, H: 720, Num: 30, Den: 1, Dur: 40, Title: "VP9 720p", Lines: []string{"VP9 Opus 720p30.webm", "VP9 8-bit, 30 fps, Opus stereo"}, Theme: 4},
			V:       []string{"-c:v", "libvpx-vp9", "-b:v", "0", "-crf", "34", "-deadline", "realtime", "-cpu-used", "6", "-row-mt", "1", "-pix_fmt", "yuv420p", "-g", "120"},
		}.with(voice("en", "eng", "English, Opus, stereo", "Opus", 2, opus("128k"))).encode},
		{"测试/格式/MPEG4 MP3 DVD 4x3.avi", clip{
			picture: picture{W: 720, H: 540, Num: 25, Den: 1, Dur: 40, Title: "MPEG-4 4:3", Lines: []string{"MPEG4 MP3 DVD 4x3.avi", "MPEG-4 Part 2, 25 fps, MP3 stereo"}, Theme: 5, Matrix: "601"},
			V:       []string{"-c:v", "mpeg4", "-vtag", "XVID", "-b:v", "1800k", "-bf", "0", "-g", "125", "-pix_fmt", "yuv420p"},
		}.with(voice("zh", "chi", "国语", "国语", 2, mp3("192k"))).encode},
		{"测试/格式/HEVC 8bit PCM 1080p25.mov", clip{
			picture: picture{W: 1920, H: 1080, Num: 25, Den: 1, Dur: 40, Title: "HEVC 8-bit", Lines: []string{"HEVC 8bit PCM 1080p25.mov", "HEVC 8-bit, 25 fps, PCM 24-bit stereo"}, Theme: 6},
			V:       append(x265("22", "", false), "-tag:v", "hvc1"),
		}.with(voice("en", "eng", "English, P C M", "PCM", 2, codec("pcm_s24le"))).encode},
		{"测试/字幕/多音轨多字幕.mkv", func(out string) error {
			c := clip{
				picture: picture{W: 1920, H: 1080, Num: 24000, Den: 1001, Dur: 120, Title: "多音轨多字幕", Lines: []string{"多音轨多字幕.mkv", "H.264, DTS 5.1 日语, AC-3 5.1 国语, AAC 粤语, FLAC English"}, Theme: 0},
				V:       x264("22"),
			}.with(
				voice("ja", "jpn", "日本語、ディーティーエス", "日本語 DTS 5.1", 6, dts("1509k")),
				voice("zh", "chi", "国语，杜比数字", "国语 上译配音", 6, ac3("448k")),
				voice("yue", "chi", "粵語", "粤语", 2, aac("160k")),
				voice("en", "eng", "English, F lack", "English commentary", 2, codec("flac")))
			var subs []sub
			for _, s := range []struct {
				ext, tag, name string
				lines          []string
				forced         bool
			}{{"srt", "chi", "简体中文", linesZh, false}, {"srt", "chi", "繁體中文", linesHant, false}, {"srt", "eng", "English", linesEn, false}, {"srt", "jpn", "日本語", linesJa, false}, {"srt", "eng", "English (forced)", linesEn[:1], true}} {
				p := temp(s.name + "." + s.ext)
				step, on := 4.0, 3.0
				if s.forced {
					step = 20
				}
				write(p, srt(cues(c.Dur, step, on, said(s.lines))))
				subs = append(subs, sub{File: p, Tag: s.tag, Name: s.name, Default: s.name == "简体中文", Forced: s.forced})
			}
			return film(c, mkv{Subs: subs, Title: "多音轨多字幕", Chapters: []chapter{{0, "开场"}, {20, "第一幕"}, {60, "第二幕"}, {100, "片尾字幕"}}})(out)
		}},
	}
}
