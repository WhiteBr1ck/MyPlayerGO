package speech

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// Line is a line of subtitles.
type Line struct {
	Start float64 `json:"s"`
	End   float64 `json:"e"`
	Text  string  `json:"t"`
	// Lang is what is spoken, as the model names it: zh, yue, en, ja, ko.
	Lang string `json:"l,omitempty"`
}

const (
	wideFull   = 24 // characters of Chinese, Japanese and the like in a line
	narrowFull = 74 // letters of other scripts (two rows)
	longest    = 7.0
	shortest   = 1.0
)

// Lines cuts what was said into subtitles: at the ends of sentences, at
// commas once a line is long, and else where the speaker pauses longest.
func Lines(w Words) []Line {
	type tok struct {
		text  string
		at    float64
		width int
	}
	var toks []tok
	for i, t := range w.Tokens {
		if strings.HasPrefix(t, "<|") {
			continue
		}
		t = strings.ReplaceAll(t, "▁", " ")
		at := w.Start
		if i < len(w.At) {
			at += w.At[i]
		}
		n := 0
		for _, r := range t {
			n += runeWidth(r)
		}
		toks = append(toks, tok{t, at, n})
	}
	// Over music the model often hears one small word.
	if len(toks) <= 2 && len(toks) > 0 && strings.EqualFold(strings.Trim(toks[0].text, " ."), "the") {
		return nil
	}
	letters := 0
	for _, t := range toks {
		for _, r := range t.text {
			if wide(r) && unicode.IsLetter(r) {
				letters += 2
			} else if unicode.IsLetter(r) {
				letters++
			}
		}
	}
	if w.End-w.Start > 3 && letters <= 6 {
		return nil
	}
	var out []Line
	emit := func(a, b int) {
		var s strings.Builder
		for _, t := range toks[a:b] {
			s.WriteString(t.text)
		}
		text := tidyLine(s.String())
		if !strings.ContainsFunc(text, func(r rune) bool { return unicode.IsLetter(r) || unicode.IsDigit(r) }) {
			return
		}
		end := w.End
		if b < len(toks) {
			end = toks[b].at - 0.08 // where the next begins
		}
		// Not over a pause: a word takes no longer than this.
		end = min(end, toks[b-1].at+1.2)
		out = append(out, Line{Start: max(w.Start, toks[a].at-0.08), End: end, Text: text, Lang: w.Lang})
	}
	a := 0
	for a < len(toks) {
		width, comma := 0, -1
		b := a
		for b < len(toks) {
			width += toks[b].width
			last, _ := utf8.DecodeLastRuneInString(strings.TrimSpace(toks[b].text))
			b++
			if strings.ContainsRune("。！？!?…", last) || last == '.' && !abbreviation(toks[b-1].text, b, len(toks), func(i int) string { return toks[i].text }) {
				comma = b
				break
			}
			if strings.ContainsRune("，、；：,;:", last) && width >= lineFull/3 {
				comma = b
			}
			if width >= lineFull || toks[b-1].at-toks[a].at > longest {
				break
			}
		}
		switch {
		case b >= len(toks) && width < lineFull && toks[len(toks)-1].at-toks[a].at <= longest:
			b = len(toks)
		case comma > a:
			b = comma
		case b < len(toks):
			// Between words, at the longest pause of the latter half.
			best, gap := b, -1.0
			for i := a + (b-a)/2; i <= b; i++ {
				if i > a && i < len(toks) && wordBegins(toks[i].text) {
					g := toks[i].at - toks[i-1].at
					if phraseBegins(toks[i-1].text, toks[i].text) {
						g += 0.6
					}
					if g >= gap {
						best, gap = i, g
					}
				}
			}
			b = best
		}
		emit(a, b)
		a = b
	}
	// A short one stays long enough to be read, where there is room.
	for i := range out {
		if out[i].End-out[i].Start < shortest {
			limit := out[i].Start + shortest
			if i+1 < len(out) {
				limit = min(limit, out[i+1].Start)
			}
			out[i].End = max(out[i].End, limit)
		}
	}
	return out
}

// lineFull: a character's width is counted so that a line of either kind of
// script is as long.
const lineFull = wideFull * narrowFull

func runeWidth(r rune) int {
	if wide(r) {
		return narrowFull
	}
	return wideFull
}

func wide(r rune) bool {
	return unicode.In(r, unicode.Han, unicode.Hiragana, unicode.Katakana, unicode.Hangul) || r >= 0x3000 && r <= 0x303f || r >= 0xff00 && r <= 0xffef
}

func wordBegins(t string) bool {
	r, _ := utf8.DecodeRuneInString(t)
	return unicode.IsSpace(r) || wide(r) && !unicode.IsPunct(r)
}

// phraseBegins: Japanese has no spaces, but where kana end and a kanji or
// katakana follows, there is mostly a new phrase (not in お前, ご飯).
func phraseBegins(before, t string) bool {
	a, _ := utf8.DecodeLastRuneInString(before)
	b, _ := utf8.DecodeRuneInString(t)
	return a != 'お' && a != 'ご' && unicode.Is(unicode.Hiragana, a) && unicode.In(b, unicode.Han, unicode.Katakana)
}

// abbreviation: the dot of "Mr." or "3.5" ends no sentence.
func abbreviation(t string, next, n int, at func(int) string) bool {
	switch strings.ToLower(strings.TrimSpace(t)) {
	case "mr.", "mrs.", "ms.", "dr.", "st.", "vs.":
		return true
	}
	return next < n && at(next) != "" && unicode.IsDigit(rune(at(next)[0]))
}

func tidyLine(s string) string {
	s = strings.Join(strings.Fields(s), " ")
	var b strings.Builder
	rs := []rune(s)
	for i, r := range rs {
		// No space between Chinese characters.
		if r == ' ' && i > 0 && i+1 < len(rs) && wide(rs[i-1]) && wide(rs[i+1]) {
			continue
		}
		b.WriteRune(r)
	}
	s = strings.TrimLeft(strings.TrimSpace(b.String()), "，。、,.;:；： ")
	return strings.TrimRight(s, "，。、, ")
}
