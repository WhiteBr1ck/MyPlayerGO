package main

import (
	"fmt"
	"strings"
)

// Subtitles that say when they should be on screen, so that their timing
// can be checked against the burnt-in timecode.

type cue struct {
	From, To float64
	Text     string
}

// cues has a line every step seconds, on for on seconds.
func cues(dur, step, on float64, text func(i int, at float64) string) []cue {
	var out []cue
	for i, t := 0, 1.0; t+on < dur; i, t = i+1, t+step {
		out = append(out, cue{t, t + on, text(i, t)})
	}
	return out
}

func mmss(t float64) string { return fmt.Sprintf("%02d:%02d", int(t)/60, int(t)%60) }

var linesZh = []string{"这一行应在 %s 出现", "时间 %s，中文字幕", "现在是 %s\n第二行也要看得见", "字幕与时间码一致：%s"}
var linesHant = []string{"這一行應在 %s 出現", "時間 %s，繁體字幕", "現在是 %s\n第二行也要看得見", "字幕與時間碼一致：%s"}
var linesEn = []string{"This line comes at %s", "It is %s, English subtitles", "The time is %s\nand this is the second line", "Subtitle and timecode agree: %s"}
var linesJa = []string{"この字幕は %s に出ます", "いまは %s です", "時刻 %s\n二行目もあります", "字幕とタイムコード %s"}

func said(lines []string) func(int, float64) string {
	return func(i int, at float64) string { return fmt.Sprintf(lines[i%len(lines)], mmss(at)) }
}

func srt(l []cue) string {
	var b strings.Builder
	st := func(t float64) string { return strings.Replace(stampOf(t), ".", ",", 1) }
	for i, c := range l {
		fmt.Fprintf(&b, "%d\n%s --> %s\n%s\n\n", i+1, st(c.From), st(c.To), c.Text)
	}
	return b.String()
}

func vtt(l []cue) string {
	b := "WEBVTT\n\n"
	for _, c := range l {
		b += fmt.Sprintf("%s --> %s\n%s\n\n", stampOf(c.From), stampOf(c.To), c.Text)
	}
	return b
}

// ass has the effects players get wrong: karaoke, moves, fades, colours,
// rotation, drawings, positions, vertical text, and named fonts.
func ass(dur float64, w, h int, mainFont, fancyFont string, l []cue) string {
	var b strings.Builder
	fmt.Fprintf(&b, `[Script Info]
Title: MyPlayerGO test
ScriptType: v4.00+
PlayResX: %d
PlayResY: %d
WrapStyle: 0
ScaledBorderAndShadow: yes
YCbCr Matrix: TV.709

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Main,%s,%d,&H00FFFFFF,&H000000FF,&H00303030,&H80000000,0,0,0,0,100,100,0,0,1,3,1,2,60,60,50,1
Style: Fancy,%s,%d,&H0040C0FF,&H00FFFFFF,&H00402000,&H80000000,0,0,0,0,100,100,2,0,1,4,2,8,60,60,40,1
Style: Sign,%s,%d,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,1,0,0,0,100,100,0,0,1,2,0,7,0,0,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
`, w, h, mainFont, h/18, fancyFont, h/14, mainFont, h/24)
	st := func(t float64) string {
		return fmt.Sprintf("%d:%02d:%05.2f", int(t)/3600, int(t)/60%60, t-float64(int(t)/60*60))
	}
	ev := func(layer int, from, to float64, style, text string) {
		if to < dur {
			fmt.Fprintf(&b, "Dialogue: %d,%s,%s,%s,,0,0,0,,%s\n", layer, st(from), st(to), style, strings.ReplaceAll(text, "\n", `\N`))
		}
	}
	for _, c := range l {
		ev(0, c.From, c.To, "Main", c.Text)
	}
	for t := 2.0; t < dur; t += 30 {
		ev(1, t, t+6, "Fancy", `{\fad(400,400)\k50}卡{\k50}拉{\k50}OK {\k100}karaoke {\k100}线条`)
		ev(1, t+7, t+12, "Sign", fmt.Sprintf(`{\move(%d,%d,%d,%d)}移动的牌子 moving sign`, w/10, h/4, w*6/10, h/4))
		ev(1, t+7, t+12, "Sign", fmt.Sprintf(`{\pos(%d,%d)\frz20\c&H00FFFF&}旋转 20°`, w*7/10, h/2))
		ev(2, t+13, t+18, "Sign", fmt.Sprintf(`{\pos(%d,%d)\p1\c&H4040FF&\t(0,4000,\frz360)}m 0 0 l 120 0 120 120 0 120{\p0}`, w/2, h/2))
		ev(1, t+13, t+18, "Sign", fmt.Sprintf(`{\pos(%d,%d)\blur6\bord8\3c&HFF8000&\t(0,3000,\fscx180\fscy180)}放大 grow`, w/8, h/3))
		ev(1, t+19, t+24, "Sign", fmt.Sprintf(`{\an9\pos(%d,%d)\fn@%s\frz-90}竖排文字测试`, w*95/100, h/10, mainFont))
		ev(1, t+19, t+24, "Sign", fmt.Sprintf(`{\pos(%d,%d)\clip(%d,%d,%d,%d)}只看见一半的文字`, w/10, h*3/5, w/10, h/2, w/4, h))
	}
	return b.String()
}
