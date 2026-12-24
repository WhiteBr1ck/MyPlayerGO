package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

func series() []step {
	var l []step
	add := func(s ...step) { l = append(l, s...) }

	// 庆余年: Chinese names, season folders, nfo and pictures.
	dir := "剧集/庆余年 (2019)/"
	add(textStep(dir+"tvshow.nfo", "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<tvshow>\n  <title>庆余年</title>\n  <originaltitle>庆余年</originaltitle>\n  <year>2019</year>\n  <plot>年轻人范闲在庆国的成长故事。（测试资料）</plot>\n  <genre>剧情</genre>\n  <genre>古装</genre>\n</tvshow>\n"))
	add(artStep(dir+"poster.jpg", 1000, 1500, 5, "庆余年", "2019"), artStep(dir+"fanart.jpg", 1920, 1080, 5, "", ""))
	for s := 1; s <= 2; s++ {
		add(artStep(fmt.Sprintf("%sseason%02d-poster.jpg", dir, s), 1000, 1500, 4+s, "庆余年", fmt.Sprintf("第 %d 季", s)))
		for e := 1; e <= 3; e++ {
			n := fmt.Sprintf("庆余年.S%02dE%02d.1080p.WEB-DL.H265.AAC.mkv", s, e)
			add(step{fmt.Sprintf("%sSeason %d/%s", dir, s, n), withTexts(clip{picture: pic(150, 4+s+e, fmt.Sprintf("庆余年 第%d季 第%d集", s, e), n), V: hevchw("3M")}.with(voice("zh", "chi", fmt.Sprintf("第%d季，第%d集", s, e), "国语", 2, aac("128k"))),
				mkv{Chapters: []chapter{{0, "前情提要"}, {10, "片头曲"}, {30, "正片"}, {125, "片尾曲"}, {142, "下集预告"}}}, text{ext: "srt", tag: "chi", name: "简体中文", lines: linesZh, def: true})})
		}
	}

	// Breaking Bad: English scene names, a special, no pictures or nfo.
	names := map[int][]string{1: {"Pilot", "Cat's.in.the.Bag", "...And.the.Bag's.in.the.River"}, 2: {"Seven.Thirty-Seven", "Grilled"}}
	for s := 1; s <= 2; s++ {
		for e, title := range names[s] {
			title = strings.TrimLeft(title, ".")
			n := fmt.Sprintf("Breaking.Bad.S%02dE%02d.%s.1080p.BluRay.x264.DD5.1.mkv", s, e+1, title)
			add(step{fmt.Sprintf("剧集/Breaking Bad (2008)/Season %02d/%s", s, n), film(clip{picture: pic(120, e+s, fmt.Sprintf("BREAKING BAD S%02dE%02d", s, e+1), n), V: h264hw("4M")}.with(voice("en", "eng", fmt.Sprintf("Season %d, episode %d", s, e+1), "English", 6, ac3("384k"))),
				mkv{Chapters: []chapter{{0, "Cold Open"}, {20, "Intro"}, {38, "Act One"}, {70, "Act Two"}, {106, "Credits"}}})})
		}
	}
	n := "Breaking.Bad.S00E01.Good.Cop.Bad.Cop.720p.mkv"
	add(step{"剧集/Breaking Bad (2008)/Specials/" + n, film(clip{picture: pic(40, 3, "BREAKING BAD S00E01", n).size(1280, 720), V: h264hw("2M")}.with(voice("en", "eng", "Special one", "English", 2, aac("128k"))), mkv{})})

	// Stranger Things: release folders per season, mp4, subtitles outside.
	for s := 1; s <= 2; s++ {
		for e := 1; e <= 3; e++ {
			n := fmt.Sprintf("Stranger.Things.S%02dE%02d.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC", s, e)
			d := fmt.Sprintf("剧集/Stranger.Things.S%02d.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/", s)
			add(step{d + n + ".mp4", clip{picture: pic(60, 1+e, fmt.Sprintf("STRANGER THINGS S%02dE%02d", s, e), n+".mp4").size(3840, 2160).hdr("pq"),
				V: []string{"-c:v", "hevc_videotoolbox", "-profile:v", "main10", "-b:v", "12M", "-g", "96", "-pix_fmt", "p010le", "-tag:v", "hvc1"}, Mux: []string{"-movflags", "+faststart"}}.with(voice("en", "eng", fmt.Sprintf("Season %d, episode %d", s, e), "English", 6, eac3("384k"))).encode},
				srtStep(d+n+".zh.srt", 60, linesZh, nil), srtStep(d+n+".en.srt", 60, linesEn, nil))
		}
	}

	// Anime: absolute numbers, fansub names, unnamed chapters of OP length.
	for _, e := range []int{986, 987, 1086} {
		n := fmt.Sprintf("[LabSub] One Piece - %d [1080p][HEVC-10bit][AAC].mkv", e)
		add(step{"动漫/海贼王 (1999)/" + n, withTexts(clip{picture: pic(60, e, fmt.Sprintf("ONE PIECE 第%d話", e), n).ten(), V: []string{"-c:v", "hevc_videotoolbox", "-profile:v", "main10", "-b:v", "3M", "-g", "96", "-pix_fmt", "p010le"}}.with(voice("ja", "jpn", fmt.Sprintf("第%d話", e), "日本語", 2, aac("160k"))),
			mkv{Fonts: bothFonts()}, text{ext: "ass", tag: "chi", name: "简体", lines: linesZh, def: true}, text{ext: "ass", tag: "chi", name: "繁體", lines: linesHant})})
	}
	for e := 1; e <= 4; e++ {
		n := fmt.Sprintf("[LabSub] Sousou no Frieren - %02d (1080p AVC Hi10P FLAC).mkv", e)
		add(step{"动漫/葬送的芙莉莲/" + n, withTexts(clip{picture: pic(420, e, fmt.Sprintf("葬送のフリーレン 第%d話", e), n).ten(), V: []string{"-c:v", "libx264", "-preset", "veryfast", "-crf", "24", "-pix_fmt", "yuv420p10le", "-g", "240"}}.with(voice("ja", "jpn", fmt.Sprintf("第%d話", e), "日本語", 2, codec("flac"))),
			mkv{Fonts: bothFonts(), Chapters: []chapter{{0, "Chapter 01"}, {45, "Chapter 02"}, {135, "Chapter 03"}, {240, "Chapter 04"}, {320, "Chapter 05"}, {410, "Chapter 06"}}}, text{ext: "ass", tag: "chi", name: "简体", lines: linesZh, def: true})})
	}

	// Names that are hard to read: Chinese season folders, numbers in
	// Chinese, a bare number, a double episode.
	for _, n := range []string{"漫长的季节 (2023)/第 1 季/漫长的季节 第01集.mkv", "漫长的季节 (2023)/第 1 季/漫长的季节 第02集.mkv", "三国演义 (1994)/第一季/03.mkv", "三国演义 (1994)/第一季/第四集 官渡之战.mkv",
		"Friends (1994)/S01/friends.s01e01-e02.720p.mkv", "Friends (1994)/S01/Friends 1x03.mkv"} {
		title := strings.TrimSuffix(filepath.Base(n), ".mkv")
		add(step{"测试/命名/" + n, film(clip{picture: pic(30, len(l), title, n).size(1280, 720), V: x264("24")}.with(voice("zh", "chi", "命名测试", "国语", 2, aac("96k"))), mkv{})})
	}
	return l
}

func music() []step {
	var l []step
	song := func(p string, dur float64, key int, meta map[string]string, cover string, args ...string) step {
		return step{p, func(out string) error {
			raw := temp("song.f32")
			defer os.Remove(raw)
			f, err := os.Create(raw)
			check(err)
			check(sound{Channels: 2, Rate: 44100, Dur: dur, Key: key, Music: true}.write(f))
			_ = f.Close()
			a := []string{"-f", "f32le", "-ar", "44100", "-ac", "2", "-i", raw}
			if cover != "" {
				a = append(a, "-i", filepath.Join(media, cover), "-map", "0:a", "-map", "1:v", "-c:v", "copy", "-disposition:v:0", "attached_pic")
			}
			for k, v := range meta {
				a = append(a, "-metadata", k+"="+v)
			}
			return ff(append(append(a, args...), out)...)
		}}
	}
	album := func(dir, artist, name, year, genre, ext string, theme int, tracks []string, args ...string) {
		cover := dir + "cover.jpg"
		l = append(l, artStep(cover, 1000, 1000, theme, name, artist))
		for i, t := range tracks {
			p := fmt.Sprintf("%s%02d %s.%s", dir, i+1, t, ext)
			dur := 60 + float64(i*15)
			l = append(l, song(p, dur, i*2+theme, map[string]string{"title": t, "artist": artist, "album_artist": artist, "album": name, "date": year, "genre": genre, "track": fmt.Sprintf("%d/%d", i+1, len(tracks))}, cover, args...))
			if ext == "flac" {
				lrc := fmt.Sprintf("[ti:%s]\n[ar:%s]\n", t, artist)
				for s := 0.0; s < dur; s += 5 {
					lrc += fmt.Sprintf("[%02d:%05.2f]%s，第 %d 秒\n", int(s)/60, s-float64(int(s)/60*60), t, int(s))
				}
				l = append(l, textStep(strings.TrimSuffix(p, ".flac")+".lrc", lrc))
			}
		}
	}
	album("音乐/回环乐队/127.0.0.1 (2024)/", "回环乐队", "127.0.0.1", "2024", "电子", "flac", 3, []string{"本机", "端口之歌", "握手", "慢启动", "再见，连接"}, "-c:a", "flac", "-sample_fmt", "s16")
	album("音乐/Lab Quartet/Loopback Sessions (2022)/", "Lab Quartet", "Loopback Sessions", "2022", "Jazz", "m4a", 5, []string{"First Packet", "Jitter Blues", "Late Arrival", "Time to Live"}, "-c:a", "alac")
	l = append(l, song("音乐/单曲/无名歌手 - 一首 MP3.mp3", 95, 7, map[string]string{"title": "一首 MP3", "artist": "无名歌手", "album": "单曲", "date": "2020"}, "", "-c:a", "libmp3lame", "-b:a", "320k", "-id3v2_version", "3"))
	l = append(l, step{"有声书/时间的读本/时间的读本.m4b", func(out string) error {
		// Two hours: every chapter says its number, and the beep counts seconds.
		raw, meta := temp("book.s16"), temp("book.txt")
		defer os.Remove(raw)
		defer os.Remove(meta)
		m := ";FFMETADATA1\ntitle=时间的读本\nartist=朗读者\nalbum=时间的读本\ngenre=有声书\n"
		for i := range 12 {
			m += fmt.Sprintf("[CHAPTER]\nTIMEBASE=1/1\nSTART=%d\nEND=%d\ntitle=第 %d 章\n", i*600, (i+1)*600, i+1)
		}
		write(meta, m)
		f, err := os.Create(raw)
		check(err)
		for i := range 12 {
			check(sound{Channels: 1, Rate: 24000, Dur: 600, Lang: "zh", Say: fmt.Sprintf("时间的读本，第%d章", i+1), Key: i}.write(f))
		}
		_ = f.Close()
		return ff("-f", "f32le", "-ar", "24000", "-ac", "1", "-i", raw, "-i", meta, "-map", "0:a", "-map_metadata", "1", "-map_chapters", "1", "-c:a", "aac", "-b:a", "48k", "-f", "ipod", out)
	}})
	return l
}

func others() []step {
	var l []step
	for i := 1; i <= 6; i++ {
		l = append(l, artStep(fmt.Sprintf("照片/2024 夏天/IMG_%04d.jpg", 1000+i), 1600, 1200, i, "", ""))
	}
	l = append(l, textStep("照片/2024 夏天/说明.txt", "这里只有照片，播放器应当忽略。\n"))
	l = append(l, step{"千项", func(out string) error {
		check(os.MkdirAll(out, 0o755))
		one := filepath.Join(labDir, "cache/tmp-one.mp4")
		defer os.Remove(one)
		c := clip{picture: picture{W: 320, H: 180, Num: 25, Den: 1, Dur: 3, Title: "千项", Lines: []string{"one of a thousand"}, Theme: 2}, V: x264("30"), Mux: []string{"-movflags", "+faststart"}}.with(voice("zh", "chi", "", "", 1, aac("32k")))
		if err := c.encode(one); err != nil {
			return err
		}
		b, err := os.ReadFile(one)
		check(err)
		for i := 1; i <= 1000; i++ {
			check(os.WriteFile(filepath.Join(out, fmt.Sprintf("第 %d 项.mp4", i)), b, 0o644))
		}
		return nil
	}})
	return l
}

// channels are the loops of the live channels: ten minutes each, whose
// clock is the wall clock's last three digits when the server plays them at
// the right moment. They live outside the media folder.
func channels() []step {
	var l []step
	for i, c := range liveChannels {
		l = append(l, step{fmt.Sprintf("../live/%s.ts", c.id), func(out string) error {
			p := picture{W: 1280, H: 720, Num: 25, Den: 1, Dur: 600, Title: c.name, Lines: []string{"直播  " + c.id}, Theme: i, Clock: true}
			return clip{picture: p, V: []string{"-c:v", "libx264", "-preset", "veryfast", "-b:v", "900k", "-maxrate", "1200k", "-bufsize", "2M", "-pix_fmt", "yuv420p", "-g", "50", "-keyint_min", "50", "-sc_threshold", "0", "-bf", "0"}}.with(voice("zh", "chi", c.say, c.name, 2, aac("96k"))).encode(out)
		}}, artStep(fmt.Sprintf("../live/%s.jpg", c.id), 400, 400, i, c.name, "LIVE"))
	}
	return l
}

var liveChannels = []struct{ id, name, say string }{
	{"lab1", "实验一台", "实验一台"}, {"lab2", "实验二台", "实验二台"}, {"news", "实验新闻", "实验新闻"},
	{"movie", "实验电影", "实验电影"}, {"sports", "Lab Sports", "实验体育"}, {"kids", "Lab Kids", "实验少儿"}, {"ts", "实验 TS 直连", "直连频道"},
}
