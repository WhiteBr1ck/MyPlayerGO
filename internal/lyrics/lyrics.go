// Package lyrics reads a song's words: LRC files, the lyrics in its tags,
// and LRCLIB (lrclib.net), an open collection that needs no key.
package lyrics

import (
	"bytes"
	"encoding/binary"
	"math"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	"golang.org/x/text/encoding/charmap"
	"golang.org/x/text/encoding/simplifiedchinese"
	"golang.org/x/text/encoding/unicode"
)

// Line is one line. Sub is its translation, or its reading, when the file
// gives a second text for the same time. An empty Text is a break.
type Line struct {
	At   float64 `json:"at"`
	Text string  `json:"text"`
	Sub  string  `json:"sub,omitempty"`
}

// Lyrics are a song's words. Without Synced the times say nothing.
type Lyrics struct {
	Synced bool   `json:"synced"`
	Lines  []Line `json:"lines"`
}

// Empty says there is nothing to show.
func (l Lyrics) Empty() bool { return len(l.Lines) == 0 }

var (
	reStamp  = regexp.MustCompile(`^\s*\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]`)
	reWord   = regexp.MustCompile(`<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>`)
	reOffset = regexp.MustCompile(`(?i)^\s*\[offset:\s*([+-]?\d+)\s*\]`)
	reTag    = regexp.MustCompile(`(?i)^\s*\[(?:ti|ar|al|au|by|re|ve|length|offset|tool|la|id|hash|sign|qq|total|language|kana|encoding|lr|#):?[^\]]*\]\s*$`)
)

// breakFrom is how long a break has to be to show as one.
const breakFrom = 5

// Decode reads the bytes of a lyrics file: UTF-8, UTF-16 with a BOM, or
// GB18030, the usual one of Chinese files that aren't UTF-8.
func Decode(b []byte) string {
	switch {
	case bytes.HasPrefix(b, []byte{0xEF, 0xBB, 0xBF}):
		return string(b[3:])
	case bytes.HasPrefix(b, []byte{0xFF, 0xFE}), bytes.HasPrefix(b, []byte{0xFE, 0xFF}):
		if s, err := unicode.UTF16(unicode.LittleEndian, unicode.UseBOM).NewDecoder().Bytes(b); err == nil {
			return string(s)
		}
	case utf8.Valid(b):
		return string(b)
	}
	if s, err := simplifiedchinese.GB18030.NewDecoder().Bytes(b); err == nil {
		return string(s)
	}
	return string(b)
}

// Parse reads LRC, or plain text.
func Parse(text string) Lyrics {
	var timed []Line
	var plain []string
	shift := 0.0
	for _, raw := range strings.Split(strings.ReplaceAll(strings.ReplaceAll(text, "\r\n", "\n"), "\r", "\n"), "\n") {
		if m := reOffset.FindStringSubmatch(raw); m != nil {
			ms, _ := strconv.Atoi(m[1])
			shift = float64(ms) / 1000 // positive: the words come sooner
			continue
		}
		rest := raw
		var at []float64
		for {
			m := reStamp.FindStringSubmatch(rest)
			if m == nil {
				break
			}
			at = append(at, stamp(m[1], m[2], m[3]))
			rest = rest[len(m[0]):]
		}
		if len(at) == 0 {
			if !reTag.MatchString(raw) {
				plain = append(plain, strings.TrimSpace(raw))
			}
			continue
		}
		words := strings.Join(strings.Fields(reWord.ReplaceAllString(rest, "")), " ")
		for _, t := range at {
			timed = append(timed, Line{At: t, Text: words})
		}
	}
	if len(timed) > 0 {
		for i := range timed {
			timed[i].At = max(0, timed[i].At-shift)
		}
		return fromTimed(timed)
	}
	return fromPlain(plain)
}

func stamp(m, s, f string) float64 {
	mi, _ := strconv.Atoi(m)
	se, _ := strconv.Atoi(s)
	t := float64(mi*60 + se)
	if f != "" {
		n, _ := strconv.Atoi(f)
		t += float64(n) / math.Pow10(len(f))
	}
	return t
}

// fromTimed orders the lines, joins those of one time (a translation) and
// keeps only the breaks worth showing.
func fromTimed(in []Line) Lyrics {
	slices.SortStableFunc(in, func(a, b Line) int {
		switch {
		case a.At < b.At:
			return -1
		case a.At > b.At:
			return 1
		}
		return 0
	})
	var out []Line
	for _, l := range in {
		if n := len(out); n > 0 && l.At-out[n-1].At < 0.011 {
			p := &out[n-1]
			switch {
			case l.Text == "" || l.Text == p.Text || l.Text == p.Sub:
			case p.Text == "":
				p.Text = l.Text
			case p.Sub == "":
				p.Sub = l.Text
			default:
				p.Sub += " / " + l.Text
			}
			continue
		}
		out = append(out, l)
	}
	kept := out[:0]
	words := false
	for i, l := range out {
		if l.Text == "" {
			if !words || i+1 >= len(out) || out[i+1].At-l.At < breakFrom || len(kept) > 0 && kept[len(kept)-1].Text == "" {
				continue
			}
		} else {
			words = true
		}
		kept = append(kept, l)
	}
	if !words {
		return Lyrics{}
	}
	return Lyrics{Synced: true, Lines: slices.Clone(kept)}
}

func fromPlain(in []string) Lyrics {
	var out []Line
	for _, s := range in {
		if s == "" && (len(out) == 0 || out[len(out)-1].Text == "") {
			continue
		}
		out = append(out, Line{Text: s})
	}
	for len(out) > 0 && out[len(out)-1].Text == "" {
		out = out[:len(out)-1]
	}
	return Lyrics{Lines: out}
}

// ParseSYLT reads the body of an ID3v2 SYLT frame (synchronised lyrics)
// with times in milliseconds.
func ParseSYLT(b []byte) Lyrics {
	if len(b) < 7 || b[4] != 2 || b[5] > 2 {
		return Lyrics{}
	}
	enc, wide := b[0], b[0] == 1 || b[0] == 2
	next := func(b []byte) (string, []byte, bool) {
		if wide {
			for i := 0; i+1 < len(b); i += 2 {
				if b[i] == 0 && b[i+1] == 0 {
					return id3Text(enc, b[:i]), b[i+2:], true
				}
			}
			return "", nil, false
		}
		i := bytes.IndexByte(b, 0)
		if i < 0 {
			return "", nil, false
		}
		return id3Text(enc, b[:i]), b[i+1:], true
	}
	_, rest, ok := next(b[6:]) // what it is
	var lines []Line
	open := false // the line goes on: the frame may give it word by word
	for ok && len(rest) > 0 {
		var s string
		if s, rest, ok = next(rest); !ok || len(rest) < 4 {
			break
		}
		at := float64(binary.BigEndian.Uint32(rest)) / 1000
		rest = rest[4:]
		starts := strings.HasPrefix(s, "\n") || strings.HasPrefix(s, "\r")
		ends := strings.HasSuffix(s, "\n")
		words := strings.Trim(s, "\r\n")
		if open && !starts {
			lines[len(lines)-1].Text += words
		} else {
			lines = append(lines, Line{At: at, Text: words})
		}
		open = !ends
	}
	// No line breaks anywhere: every piece is a line.
	if len(lines) == 1 && bytes.Count(b, []byte("\n")) == 0 {
		return syltPieces(b, next)
	}
	for i := range lines {
		lines[i].Text = strings.Join(strings.Fields(lines[i].Text), " ")
	}
	return fromTimed(lines)
}

func syltPieces(b []byte, next func([]byte) (string, []byte, bool)) Lyrics {
	var lines []Line
	_, rest, ok := next(b[6:])
	for ok && len(rest) > 0 {
		var s string
		if s, rest, ok = next(rest); !ok || len(rest) < 4 {
			break
		}
		lines = append(lines, Line{At: float64(binary.BigEndian.Uint32(rest)) / 1000, Text: strings.TrimSpace(s)})
		rest = rest[4:]
	}
	return fromTimed(lines)
}

func id3Text(enc byte, b []byte) string {
	switch enc {
	case 1, 2:
		order := unicode.BigEndian
		if enc == 1 && !bytes.HasPrefix(b, []byte{0xFE, 0xFF}) {
			order = unicode.LittleEndian
		}
		s, err := unicode.UTF16(order, unicode.UseBOM).NewDecoder().Bytes(b)
		if err != nil {
			return ""
		}
		return string(s)
	case 3:
		return string(b)
	}
	if utf8.Valid(b) {
		return string(b)
	}
	if s, err := simplifiedchinese.GB18030.NewDecoder().Bytes(b); err == nil {
		return string(s) // Latin-1 by the letter, GBK in most Chinese files
	}
	s, _ := charmap.ISO8859_1.NewDecoder().Bytes(b)
	return string(s)
}
