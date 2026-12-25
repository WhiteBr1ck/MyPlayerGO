package service

import (
	"bytes"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"testing"
)

// exifJPEG is a picture, red on the left and blue on the right, that asks to
// be turned.
func exifJPEG(t *testing.T, w, h, turn int) []byte {
	t.Helper()
	im := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := range h {
		for x := range w {
			c := color.RGBA{220, 0, 0, 255}
			if x >= w/2 {
				c = color.RGBA{0, 0, 220, 255}
			}
			im.Set(x, y, c)
		}
	}
	var b bytes.Buffer
	if err := jpeg.Encode(&b, im, nil); err != nil {
		t.Fatal(err)
	}
	tiff := []byte{'M', 'M', 0, 42, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, byte(turn), 0, 0, 0, 0, 0, 0}
	seg := append([]byte("Exif\x00\x00"), tiff...)
	out := append([]byte{0xff, 0xd8, 0xff, 0xe1}, binary.BigEndian.AppendUint16(nil, uint16(len(seg)+2))...)
	return append(append(out, seg...), b.Bytes()[2:]...)
}

func TestQuickThumb(t *testing.T) {
	dir := t.TempDir()
	src, dst := filepath.Join(dir, "a.jpg"), filepath.Join(dir, "out.jpg")
	read := func() image.Image {
		f, err := os.Open(dst)
		if err != nil {
			t.Fatal(err)
		}
		defer f.Close()
		im, err := jpeg.Decode(f)
		if err != nil {
			t.Fatal(err)
		}
		return im
	}
	red := func(im image.Image, x, y int) bool { r, _, b, _ := im.At(x, y).RGBA(); return r > b }
	for turn, want := range map[int]struct {
		w, h    int
		topLeft bool // red there
		topEnd  bool // red at the top right
	}{1: {480, 320, true, false}, 3: {480, 320, false, true}, 6: {480, 720, true, true}, 8: {480, 720, false, false}} {
		if err := os.WriteFile(src, exifJPEG(t, 3000, 2000, turn), 0o644); err != nil {
			t.Fatal(err)
		}
		if err := quickThumb(t.Context(), src, dst); err != nil {
			t.Fatal(err)
		}
		im := read()
		if b := im.Bounds(); b.Dx() != want.w || b.Dy() != want.h || red(im, 5, 5) != want.topLeft || red(im, b.Dx()-6, 5) != want.topEnd {
			t.Errorf("turn %d: %v, red at the left %v, at the right %v", turn, b, red(im, 5, 5), red(im, b.Dx()-6, 5))
		}
	}
	// A small one keeps its size.
	small := filepath.Join(dir, "s.png")
	f, _ := os.Create(small)
	_ = png.Encode(f, image.NewRGBA(image.Rect(0, 0, 40, 30)))
	f.Close()
	if err := quickThumb(t.Context(), small, dst); err != nil || read().Bounds().Dx() != 40 {
		t.Errorf("small: %v", err)
	}
	if err := quickThumb(t.Context(), filepath.Join(dir, "x.heic"), dst); !errors.Is(err, errNotOurs) {
		t.Error(err)
	}
	if err := os.WriteFile(src, []byte("not a picture"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := quickThumb(t.Context(), src, dst); err == nil {
		t.Error("a broken file")
	}
}

func BenchmarkQuickThumb24MP(b *testing.B) {
	src := os.Getenv("MPG_BIG_JPG")
	if src == "" {
		b.Skip()
	}
	for b.Loop() {
		if err := quickThumb(b.Context(), src, filepath.Join(b.TempDir(), "o.jpg")); err != nil {
			b.Fatal(err)
		}
	}
}
