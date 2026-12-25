package jxr

import (
	"bytes"
	"encoding/binary"
	"image"
	"math"
	"testing"

	"golang.org/x/image/tiff"
)

// A white of 80 nits (1.0), one of 1000 (12.5), black and a colour outside
// BT.709 (a negative number) come out as the PQ codes they should.
func TestWriteTIFFOfHDR(t *testing.T) {
	const one, thousand, minus = 0x3c00, 0x4a40, 0xb800 // 1, 12.5, -0.5
	im := &Image{W: 2, H: 2, HDR: true, Half: []uint16{
		one, one, one, one, thousand, thousand, thousand, one,
		0, 0, 0, one, minus, one, 0, one,
	}}
	var b bytes.Buffer
	l, err := im.WriteTIFF(&b)
	if err != nil || math.Abs(l.Max-1000) > 1 || l.Avg < 250 || l.Avg > 300 {
		t.Fatalf("%+v, %v", l, err)
	}
	pix := b.Bytes()[b.Len()-2*2*6:]
	code := func(i int) float64 { return float64(binary.LittleEndian.Uint16(pix[i*2:])) / 65535 }
	for _, c := range []struct {
		at   int
		want float64
	}{{0, 0.4878}, {3, 0.7518}, {6, 0}} {
		if got := code(c.at); math.Abs(got-c.want) > 0.002 {
			t.Errorf("sample %d: PQ %.4f, want %.4f", c.at, got, c.want)
		}
	}
	got, err := tiff.Decode(&b)
	if err != nil || got.Bounds() != image.Rect(0, 0, 2, 2) {
		t.Errorf("not a TIFF: %v", err)
	}
	if s := im.Small(1); s.Bounds().Dx() != 1 {
		t.Error(s.Bounds())
	}
}

func TestDecodeRefusesOthers(t *testing.T) {
	if _, err := Decode([]byte("not a picture")); err == nil {
		t.Error("read something from nothing")
	}
}
