package main

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/draw"
	"os"
	"strings"
)

// pgs writes cues as a Blu-ray picture subtitle stream (.sup): white text
// with a black edge, on a canvas of w × h.
func pgs(p string, l []cue, w, h int) error {
	var out bytes.Buffer
	segment := func(at float64, kind byte, body []byte) {
		t := uint32(at * 90000)
		out.WriteString("PG")
		_ = binary.Write(&out, binary.BigEndian, t)
		_ = binary.Write(&out, binary.BigEndian, uint32(0))
		out.WriteByte(kind)
		_ = binary.Write(&out, binary.BigEndian, uint16(len(body)))
		out.Write(body)
	}
	u16 := func(v int) []byte { return []byte{byte(v >> 8), byte(v)} }
	u24 := func(v int) []byte { return []byte{byte(v >> 16), byte(v >> 8), byte(v)} }
	// Palette: 1–15 white over black by coverage, 16–30 the edge fading out.
	var pal []byte
	pal = append(pal, 0, 0)
	for i := 1; i <= 15; i++ {
		pal = append(pal, byte(i), byte(16+219*i/15), 128, 128, 255)
	}
	for i := 1; i <= 15; i++ {
		pal = append(pal, byte(15+i), 16, 128, 128, byte(255*i/15))
	}
	n := 0
	for _, c := range l {
		img := subPicture(c.Text, w, h)
		iw, ih := img.Rect.Dx(), img.Rect.Dy()
		x, y := (w-iw)/2, h-ih-h/20
		comp := func(state byte, objects int) []byte {
			b := append(u16(w), u16(h)...)
			b = append(b, 0x10)
			b = append(b, u16(n)...)
			b = append(b, state, 0, 0, byte(objects))
			if objects > 0 {
				b = append(b, 0, 0, 0, 0)
				b = append(b, u16(x)...)
				b = append(b, u16(y)...)
			}
			n++
			return b
		}
		win := append([]byte{1, 0}, u16(x)...)
		win = append(win, u16(y)...)
		win = append(win, u16(iw)...)
		win = append(win, u16(ih)...)
		segment(c.From, 0x16, comp(0x80, 1))
		segment(c.From, 0x17, win)
		segment(c.From, 0x14, pal)
		data := rle(img)
		first := true
		total := len(data) + 4
		for first || len(data) > 0 {
			room := 65000
			body := []byte{0, 0, 0, 0} // object, version, flags
			if first {
				body[3] |= 0x80
				body = append(body, u24(total)...)
				body = append(body, u16(iw)...)
				body = append(body, u16(ih)...)
			}
			k := min(room, len(data))
			body = append(body, data[:k]...)
			data = data[k:]
			if len(data) == 0 {
				body[3] |= 0x40
			}
			segment(c.From, 0x15, body)
			first = false
		}
		segment(c.From, 0x80, nil)
		segment(c.To, 0x16, comp(0, 0))
		segment(c.To, 0x17, win)
		segment(c.To, 0x80, nil)
	}
	return os.WriteFile(p, out.Bytes(), 0o644)
}

// subPicture draws the lines of a subtitle as palette numbers.
func subPicture(text string, w, h int) *image.Paletted {
	size := float64(h) / 20
	lines := strings.Split(text, "\n")
	var ms []*image.Alpha
	mw, mh := 0, 0
	for _, s := range lines {
		m := mask(s, false, size)
		ms = append(ms, m)
		mw = max(mw, m.Rect.Dx())
		mh += m.Rect.Dy()
	}
	edge := max(2, h/360)
	cov := image.NewAlpha(image.Rect(0, 0, mw+2*edge+2, mh+2*edge+2))
	y := edge
	for _, m := range ms {
		draw.Draw(cov, m.Rect.Add(image.Pt((cov.Rect.Dx()-m.Rect.Dx())/2, y)), m, image.Point{}, draw.Over)
		y += m.Rect.Dy()
	}
	out := image.NewPaletted(cov.Rect, nil)
	W, H := cov.Rect.Dx(), cov.Rect.Dy()
	for y := range H {
		for x := range W {
			a := int(cov.Pix[y*cov.Stride+x])
			if a >= 136 {
				out.Pix[y*out.Stride+x] = byte(max(1, a*15/255))
				continue
			}
			best := a
			for dy := -edge; dy <= edge; dy++ {
				for dx := -edge; dx <= edge; dx++ {
					if xx, yy := x+dx, y+dy; xx >= 0 && yy >= 0 && xx < W && yy < H && dx*dx+dy*dy <= edge*edge {
						best = max(best, int(cov.Pix[yy*cov.Stride+xx]))
					}
				}
			}
			if v := best * 15 / 255; v > 0 {
				out.Pix[y*out.Stride+x] = byte(15 + v)
			}
		}
	}
	return out
}

func rle(img *image.Paletted) []byte {
	var out []byte
	w, h := img.Rect.Dx(), img.Rect.Dy()
	for y := range h {
		row := img.Pix[y*img.Stride : y*img.Stride+w]
		for i := 0; i < w; {
			c := row[i]
			n := 1
			for i+n < w && row[i+n] == c && n < 16383 {
				n++
			}
			i += n
			switch {
			case c != 0 && n < 3:
				for range n {
					out = append(out, c)
				}
			case c == 0 && n < 64:
				out = append(out, 0, byte(n))
			case c == 0:
				out = append(out, 0, 0x40|byte(n>>8), byte(n))
			case n < 64:
				out = append(out, 0, 0x80|byte(n), c)
			default:
				out = append(out, 0, 0xC0|byte(n>>8), byte(n), c)
			}
		}
		out = append(out, 0, 0)
	}
	return out
}
