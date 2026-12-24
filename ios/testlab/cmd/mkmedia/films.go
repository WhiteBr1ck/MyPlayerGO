package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// bookends are chapters with a named opening and named credits.
func bookends(dur float64, zh bool) []chapter {
	if zh {
		return []chapter{{0, "片头"}, {dur * 0.12, "第一章"}, {dur * 0.4, "第二章"}, {dur * 0.65, "第三章"}, {dur * 0.9, "片尾字幕"}}
	}
	return []chapter{{0, "Opening"}, {dur * 0.12, "Arrival"}, {dur * 0.4, "The Middle"}, {dur * 0.65, "The Turn"}, {dur * 0.9, "End Credits"}}
}

func films() []step {
	var l []step
	d := func(n string) string { return "电影/" + n + "/" }
	add := func(s ...step) { l = append(l, s...) }
	art := func(dir string, theme int, title, small string, fan bool) {
		add(artStep(dir+"poster.jpg", 1000, 1500, theme, title, small))
		if fan {
			add(artStep(dir+"fanart.jpg", 1920, 1080, theme, "", ""))
		}
	}
	zh2 := func(k []string) track { return voice("zh", "chi", "国语", "国语", 2, k) }

	dir := d("流浪地球 (2019)")
	n := "流浪地球.The.Wandering.Earth.2019.2160p.UHD.BluRay.HDR10.HEVC.TrueHD.5.1.mkv"
	add(step{dir + n, withTexts(clip{picture: pic(90, 0, "流浪地球", n).size(3840, 2160).hdr("pq"),
		V: []string{"-c:v", "libx265", "-preset", "superfast", "-crf", "19", "-pix_fmt", "yuv420p10le", "-x265-params", "log-level=error:keyint=48:" + hdr10Params}}.with(
		voice("zh", "chi", "国语，杜比真高清", "国语 TrueHD 5.1", 6, []string{"-c", "truehd", "-sample_fmt", "s32p"}),
		voice("zh", "chi", "国语，杜比数字", "国语 AC-3 5.1", 6, ac3("640k")),
		voice("en", "eng", "English dub", "English AC-3 2.0", 2, ac3("192k"))),
		mkv{Title: "流浪地球", Chapters: bookends(90, true)},
		text{ext: "sup", tag: "chi", name: "简体中文 PGS", lines: linesZh, def: true}, text{ext: "sup", tag: "eng", name: "English PGS", lines: linesEn}, text{ext: "srt", tag: "chi", name: "简体中文", lines: linesZh}, text{ext: "srt", tag: "chi", name: "繁體中文", lines: linesHant})})
	add(textStep(dir+strings.TrimSuffix(n, ".mkv")+".nfo", movieNFO(info{Title: "流浪地球", Original: "流浪地球", Year: 2019, TMDB: 535167, Genres: []string{"科幻", "动作", "冒险"}, Director: "郭帆", Rating: 6.6, Plot: "太阳即将毁灭，人类在地球表面建造出巨大的推进器，寻找新的家园。（测试资料）"})))
	art(dir, 0, "流浪地球", "2019", true)

	dir = d("霸王别姬 (1993)")
	n = "霸王别姬.Farewell.My.Concubine.1993.DVDRip.XviD.MP3"
	add(step{dir + n + ".avi", clip{picture: picture{W: 640, H: 480, Num: 25, Den: 1, Dur: 90, Title: "霸王别姬", Lines: []string{n + ".avi"}, Theme: 1, Matrix: "601"},
		V: []string{"-c:v", "mpeg4", "-vtag", "XVID", "-b:v", "1500k", "-g", "125", "-pix_fmt", "yuv420p"}}.with(zh2(mp3("160k"))).encode},
		srtStep(dir+n+".chs.srt", 90, linesZh, gbk), srtStep(dir+n+".cht.srt", 90, linesHant, big5))

	dir = d("千与千寻 (2001)")
	n = "Spirited.Away.2001.1080p.BluRay.x264.DTS.mkv"
	add(step{dir + n, withTexts(clip{picture: pic(120, 2, "千と千尋の神隠し", n, "千与千寻"), V: x264("21")}.with(
		voice("ja", "jpn", "日本語、ディーティーエス", "日本語 DTS 5.1", 6, dts("1509k")),
		voice("zh", "chi", "国语", "国语 AAC", 2, aac("192k")),
		voice("en", "eng", "English", "English AC-3 5.1", 6, ac3("448k"))),
		mkv{Fonts: bothFonts(), Chapters: []chapter{{0, "オープニング"}, {15, "第1章"}, {50, "第2章"}, {105, "エンディング"}}},
		text{ext: "ass", tag: "chi", name: "简体特效", lines: linesZh, def: true}, text{ext: "srt", tag: "jpn", name: "日本語", lines: linesJa}, text{ext: "srt", tag: "eng", name: "English", lines: linesEn})})
	art(dir, 2, "千与千寻", "千と千尋の神隠し", true)

	dir = d("Inception (2010)")
	n = "Inception.2010.2160p.WEB-DL.HDR10Plus.HEVC.DDP5.1.mkv"
	c := clip{picture: pic(60, 3, "Inception", n).size(3840, 2160).hdr("pq"),
		V: []string{"-c:v", "libx265", "-preset", "superfast", "-crf", "20", "-pix_fmt", "yuv420p10le", "-x265-params", "log-level=error:keyint=48:aud=1:" + hdr10Params}}.with(
		voice("en", "eng", "English, Dolby Digital Plus", "Dolby Digital Plus 5.1", 6, eac3("768k")))
	add(step{dir + n, reworked(c, mkv{Title: "Inception", Chapters: bookends(60, false)}, hdr10plus(c.frames()))})

	dir = d("Arrival (2016)")
	n = "Arrival.2016.1080p.WEB-DL.H264.DDP5.1"
	add(step{dir + n + ".mp4", func(out string) error {
		mid, a, b := temp("arr.mp4"), temp("arr-zh.srt"), temp("arr-en.srt")
		defer os.Remove(mid)
		defer os.Remove(a)
		defer os.Remove(b)
		if err := (clip{picture: pic(90, 4, "Arrival", n+".mp4"), V: x264("21")}).with(
			voice("en", "eng", "English, Dolby Digital Plus", "English DD+ 5.1", 6, eac3("640k")), voice("en", "eng", "English, stereo", "English AAC", 2, aac("160k"))).encode(mid); err != nil {
			return err
		}
		write(a, srt(cues(90, 4, 3, said(linesZh))))
		write(b, srt(cues(90, 4, 3, said(linesEn))))
		return ff("-i", mid, "-i", a, "-i", b, "-map", "0", "-map", "1", "-map", "2", "-c", "copy", "-c:s", "mov_text", "-metadata:s:s:0", "language=chi", "-metadata:s:s:1", "language=eng", "-movflags", "+faststart", out)
	}}, srtStep(dir+n+".zh-CN.srt", 90, linesZh, nil), srtStep(dir+n+".en.forced.srt", 90, linesEn[:1], nil))
	add(textStep(dir+"movie.nfo", movieNFO(info{Title: "降临", Original: "Arrival", Year: 2016, TMDB: 329865, Genres: []string{"科幻", "剧情"}, Director: "Denis Villeneuve", Rating: 7.6, Plot: "十二艘外星飞船降临地球，语言学家露易丝受命与它们沟通。（测试资料）"})))
	art(dir, 4, "降临", "ARRIVAL", true)

	dir = d("让子弹飞 (2010)")
	n = "让子弹飞.Let.the.Bullets.Fly.2010.HDTV.1080i.H264.AC3.ts"
	add(step{dir + n, clip{picture: pic(90, 5, "让子弹飞", n).rate(50, 1), Pre: []string{"interlace=scan=tff:lowpass=complex"}, V: x264("21", "-flags", "+ildct+ilme", "-x264opts", "tff=1")}.with(
		zh2(ac3("384k")), voice("yue", "chi", "粵語", "粤语", 2, ac3("192k"))).encode})

	dir = d("布达佩斯大饭店 (2014)")
	n = "The.Grand.Budapest.Hotel.2014.1080p.WEBRip.VP9.Opus"
	add(step{dir + n + ".webm", clip{picture: pic(90, 1, "The Grand Budapest Hotel", n+".webm", "布达佩斯大饭店").size(1480, 1080),
		V: []string{"-c:v", "libvpx-vp9", "-b:v", "0", "-crf", "33", "-deadline", "realtime", "-cpu-used", "6", "-row-mt", "1", "-pix_fmt", "yuv420p", "-g", "120"}}.with(voice("en", "eng", "English", "English", 2, opus("160k"))).encode},
		textStep(dir+n+".zh.vtt", vtt(cues(90, 4, 3, said(linesZh)))))

	dir = d("沙丘 (2021)")
	n = "Dune.Part.One.2021.1080p.BluRay.AV1.10bit.Opus.7.1.mkv"
	add(step{dir + n, withTexts(clip{picture: pic(90, 5, "DUNE", n, "沙丘").size(2560, 1072).ten(),
		V: []string{"-c:v", "libsvtav1", "-preset", "9", "-crf", "28", "-pix_fmt", "yuv420p10le", "-g", "240", "-svtav1-params", "lp=6"}}.with(
		voice("en", "eng", "English, Opus, seven point one", "English Opus 7.1", 8, opus("512k")), voice("en", "eng", "English, Flack", "English FLAC 5.1", 6, codec("flac"))),
		mkv{Chapters: []chapter{{0, "Chapter 01"}, {20, "Chapter 02"}, {40, "Chapter 03"}, {60, "Chapter 04"}, {80, "Chapter 05"}}},
		text{ext: "srt", tag: "eng", name: "English SDH", lines: linesEn}, text{ext: "srt", tag: "chi", name: "中英双语", lines: linesZh, def: true})})
	art(dir, 5, "沙丘", "DUNE", false)

	dir = d("卧虎藏龙 (2000)")
	n = "卧虎藏龙.Crouching.Tiger.Hidden.Dragon.2000.1080p.BluRay.AVC.LPCM"
	add(step{dir + n + ".m2ts", clip{picture: pic(90, 2, "卧虎藏龙", n+".m2ts"), V: x264("20"), Mux: []string{"-f", "mpegts", "-mpegts_m2ts_mode", "1"}}.with(
		voice("zh", "chi", "国语", "", 6, codec("pcm_bluray")), voice("en", "eng", "English dub", "", 6, ac3("640k"))).encode},
		supStep(dir+n+".zh.sup", 90, linesZh), supStep(dir+n+".en.sup", 90, linesEn), assStep(dir+n+".zh-CN.ass", 90, 1920, 1080, "PingFang SC"))

	dir = d("花样年华 (2000)")
	n = "花样年华.In.the.Mood.for.Love.2000.1080p.HEVC.ALAC.mov"
	add(step{dir + n, clip{picture: pic(90, 1, "花樣年華", n).size(1800, 1080), V: append(x265("22", "", false), "-tag:v", "hvc1"), Mux: []string{"-movflags", "+faststart"}}.with(
		voice("yue", "chi", "粵語", "粤语 ALAC", 2, codec("alac")), zh2(aac("192k"))).encode})
	art(dir, 1, "花样年华", "In the Mood for Love", false)

	dir = d("大闹天宫 (1961)")
	n = "大闹天宫.1961.720p.WMV.wmv"
	add(step{dir + n, clip{picture: pic(60, 2, "大闹天宫", n).size(960, 720).rate(25, 1), V: []string{"-c:v", "wmv2", "-b:v", "4M", "-g", "100", "-pix_fmt", "yuv420p"}}.with(zh2([]string{"-c", "wmav2", "-b", "192k"})).encode})
	dir = d("城南旧事 (1983)")
	n = "城南旧事.1983.480p.flv"
	add(step{dir + n, clip{picture: pic(60, 5, "城南旧事", n).size(640, 480).rate(25, 1), V: x264("23")}.with(zh2(aac("128k"))).encode})

	// The two long ones, for seeking: a key frame every four seconds.
	const long = 45 * 60
	dir = d("教父 (1972)")
	n = "The.Godfather.1972.720p.BluRay.x264.AAC.mkv"
	var chs []chapter
	for i := range 9 {
		chs = append(chs, chapter{float64(i) * 300, fmt.Sprintf("第 %d 章", i+1)})
	}
	chs[8] = chapter{2520, "片尾字幕"}
	add(step{dir + n, withTexts(clip{picture: pic(long, 4, "THE GODFATHER", n, "教父  45 min").size(1280, 720), V: []string{"-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-pix_fmt", "yuv420p", "-g", "96"}}.with(
		voice("en", "eng", "English", "English", 2, aac("96k")), voice("zh", "chi", "国语", "国语", 2, aac("96k"))),
		mkv{Title: "The Godfather", Chapters: chs}, text{ext: "srt", tag: "chi", name: "简体中文", lines: linesZh, def: true}, text{ext: "srt", tag: "eng", name: "English", lines: linesEn})})
	add(textStep(dir+"movie.nfo", movieNFO(info{Title: "教父", Original: "The Godfather", Year: 1972, TMDB: 238, Genres: []string{"剧情", "犯罪"}, Director: "Francis Ford Coppola", Rating: 8.7, Plot: "柯里昂家族的兴衰。（测试资料）"})))
	art(dir, 4, "教父", "THE GODFATHER", true)
	dir = d("教父2 (1974)")
	n = "The.Godfather.Part.II.1974.720p.mp4"
	add(step{dir + n, clip{picture: pic(45, 4, "THE GODFATHER PART II", n, "教父2").size(1280, 720), V: x264("23"), Mux: []string{"-movflags", "+faststart"}}.with(voice("en", "eng", "English", "English", 2, aac("128k"))).encode})
	dir = d("指环王1：护戒使者 (2001)")
	n = "The.Lord.of.the.Rings.The.Fellowship.of.the.Ring.2001.1080p.HEVC.AAC.mp4"
	add(step{dir + n, clip{picture: pic(long, 2, "THE FELLOWSHIP OF THE RING", n, "指环王：护戒使者  45 min"), V: hevchw("1500k"), Mux: []string{"-movflags", "+faststart"}}.with(
		voice("en", "eng", "English", "English", 2, aac("96k"))).encode})

	// Discs.
	add(step{"电影/2001太空漫游 (1968)/BDMV", bdmv(disc{title: "2001太空漫游", theme: 0})})
	add(step{"电影/银翼杀手2049 (2017)/BDMV", bdmv(disc{title: "Blade Runner 2049", uhd: true, dovi: "fel", theme: 5})})
	add(step{"电影/疯狂的麦克斯：狂暴之路 (2015)/Mad.Max.Fury.Road.2015.2160p.UHD.BluRay.DV.HEVC.iso", disc{title: "Mad Max: Fury Road", uhd: true, dovi: "mel", theme: 1}.iso})
	add(step{"电影/2001太空漫游 (1968) ISO/2001.A.Space.Odyssey.1968.1080p.BluRay.AVC.iso", func(out string) error {
		src := filepath.Join(media, "电影/2001太空漫游 (1968)")
		if _, err := os.Stat(filepath.Join(src, "BDMV/index.bdmv")); err != nil {
			return err
		}
		return tool("hdiutil", "makehybrid", "-quiet", "-udf", "-udf-volume-name", "BDROM", "-o", out, src)
	}})
	return l
}

// bdmv is a disc folder's BDMV; its CERTIFICATE is left out.
func bdmv(d disc) func(string) error {
	return func(out string) error {
		dir := out + ".disc"
		defer os.RemoveAll(dir)
		if err := d.folder(dir); err != nil {
			return err
		}
		return os.Rename(filepath.Join(dir, "BDMV"), out)
	}
}

func big() []step {
	n := "Interstellar.2014.2160p.UHD.BluRay.REMUX.HDR.HEVC.80Mbps.mkv"
	return []step{
		{"电影/星际穿越 (2014)/" + n, withTexts(clip{picture: func() picture {
			p := pic(400, 0, "INTERSTELLAR", n, "星际穿越  4 GB").size(3840, 2160).hdr("pq")
			p.Grain = 14
			return p
		}(), V: []string{"-c:v", "hevc_videotoolbox", "-profile:v", "main10", "-b:v", "82M", "-g", "48", "-pix_fmt", "p010le"}}.with(
			voice("en", "eng", "English, Dolby True H D", "English TrueHD 5.1", 6, []string{"-c", "truehd", "-sample_fmt", "s32p"}), voice("en", "eng", "English, Dolby Digital", "English AC-3 5.1", 6, ac3("640k"))),
			mkv{Title: "Interstellar", Chapters: bookends(400, false)}, text{ext: "sup", tag: "chi", name: "简体中文 PGS", lines: linesZh, def: true}, text{ext: "srt", tag: "eng", name: "English", lines: linesEn})},
	}
}

func clone(src, dst string) error {
	if b, err := exec.Command("cp", "-c", src, dst).CombinedOutput(); err != nil {
		return fmt.Errorf("cp: %w %s", err, b)
	}
	return nil
}
