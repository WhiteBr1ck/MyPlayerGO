package danmaku

import (
	"bytes"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"
)

// 弹幕 saved as ASS (BBDown, danmaku2ass, the media servers' plugins): every
// line is placed by hand, a flying one with \move. What counts here is when
// a line comes, its colour and where it stands; how it looks is the player's.

var (
	assMove  = regexp.MustCompile(`\\move\(\s*(-?[\d.]+)\s*,\s*-?[\d.]+\s*,\s*(-?[\d.]+)`)
	assPos   = regexp.MustCompile(`\\pos\(\s*-?[\d.]+\s*,\s*(-?[\d.]+)`)
	assAlign = regexp.MustCompile(`\\an(\d)`)
	assColor = regexp.MustCompile(`\\1?c&H([0-9A-Fa-f]{1,8})&?`)
	assTags  = regexp.MustCompile(`\{[^}]*\}`)
)

// Parse reads a comment file: Bilibili's XML, or ASS.
func Parse(b []byte) ([]Comment, error) {
	if l := ParseASS(b); len(l) > 0 {
		return l, nil
	}
	return ParseXML(b)
}

// ParseASS reads the comments of an ASS file, nil when it isn't one of
// 弹幕: a subtitle file has next to no lines that fly across.
func ParseASS(b []byte) []Comment {
	b = bytes.TrimPrefix(b, []byte("\xef\xbb\xbf"))
	if !utf8.Valid(b) || !bytes.Contains(b, []byte("Dialogue:")) {
		return nil
	}
	height, styleColor, styleAlign := 1080.0, map[string]int{}, map[string]int{}
	var format, styleFormat []string
	var out []Comment
	lines, flying := 0, 0
	fields := func(s string) []string {
		f := strings.Split(s, ",")
		for i := range f {
			f[i] = strings.ToLower(strings.TrimSpace(f[i]))
		}
		return f
	}
	events := false
	for _, line := range strings.Split(string(b), "\n") {
		line = strings.TrimRight(line, "\r")
		key, rest, ok := strings.Cut(line, ":")
		if strings.HasPrefix(line, "[") {
			events = strings.EqualFold(strings.TrimSpace(line), "[events]")
			continue
		}
		if !ok {
			continue
		}
		switch strings.ToLower(strings.TrimSpace(key)) {
		case "playresy":
			if v, err := strconv.ParseFloat(strings.TrimSpace(rest), 64); err == nil && v > 0 {
				height = v
			}
		case "format":
			if events {
				format = fields(rest)
			} else {
				styleFormat = fields(rest)
			}
		case "style":
			v := map[string]string{}
			for i, x := range strings.Split(rest, ",") {
				if i < len(styleFormat) {
					v[styleFormat[i]] = strings.TrimSpace(x)
				}
			}
			if c, ok := assBGR(strings.Trim(v["primarycolour"], "&Hh")); ok {
				styleColor[v["name"]] = c
			}
			styleAlign[v["name"]], _ = strconv.Atoi(v["alignment"])
		case "dialogue":
			if len(format) == 0 {
				format = fields("Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text")
			}
			f := strings.SplitN(rest, ",", len(format))
			if len(f) < len(format) {
				continue
			}
			v := map[string]string{}
			for i, k := range format {
				v[k] = f[i]
			}
			t, ok := assTime(v["start"])
			text := v["text"]
			said := strings.TrimSpace(strings.NewReplacer(`\N`, " ", `\n`, " ", `\h`, " ").Replace(assTags.ReplaceAllString(text, "")))
			if !ok || said == "" {
				continue
			}
			lines++
			style := strings.TrimSpace(v["style"])
			c := Comment{T: t, S: said, C: 0xFFFFFF, M: 4}
			if sc, ok := styleColor[style]; ok {
				c.C = sc
			}
			if m := assColor.FindStringSubmatch(text); m != nil {
				if tc, ok := assBGR(m[1]); ok {
					c.C = tc
				}
			}
			align := styleAlign[style]
			if m := assAlign.FindStringSubmatch(text); m != nil {
				align, _ = strconv.Atoi(m[1])
			}
			if m := assMove.FindStringSubmatch(text); m != nil && m[1] != m[2] {
				c.M = 1
				flying++
			} else if m := assPos.FindStringSubmatch(text); m != nil {
				if y, _ := strconv.ParseFloat(m[1], 64); y < height/2 {
					c.M = 5
				}
			} else if align >= 7 {
				c.M = 5
			}
			out = append(out, c)
		}
	}
	if flying < 3 || flying*3 < lines {
		return nil
	}
	return tidy(out)
}

// assBGR reads a colour's hex digits, [AA]BBGGRR.
func assBGR(s string) (int, bool) {
	v, err := strconv.ParseUint(s, 16, 32)
	if s == "" || err != nil {
		return 0, false
	}
	return int(v&0xFF)<<16 | int(v&0xFF00) | int(v>>16&0xFF), true
}

func assTime(s string) (float64, bool) {
	p := strings.Split(strings.TrimSpace(s), ":")
	if len(p) != 3 {
		return 0, false
	}
	h, e1 := strconv.Atoi(p[0])
	m, e2 := strconv.Atoi(p[1])
	sec, e3 := strconv.ParseFloat(p[2], 64)
	return float64(h*3600+m*60) + sec, e1 == nil && e2 == nil && e3 == nil
}
