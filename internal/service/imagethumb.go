package service

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	_ "image/gif"
	"image/jpeg"
	_ "image/png"
	"io"
	"os"
	"path/filepath"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/jxr"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"

	"golang.org/x/image/bmp"
	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"
)

// Small copies of pictures. The common formats are read here, which takes a
// tenth of starting mpv for each; everything else is mpv's (framethumbs.go).

const (
	thumbWidth  = 480
	thumbSource = 96 << 20  // bytes read at most
	thumbPixels = 120 << 20 // decoded at most
)

var errNotOurs = errors.New("a format mpv reads")

// quickThumb writes src's small copy to dst, or says it can't.
func quickThumb(ctx context.Context, src, dst string) error {
	if vfs.IsJXR(src) {
		raw, err := readPicture(ctx, src)
		if err != nil {
			return err
		}
		im, err := jxr.Decode(raw)
		if err != nil {
			return err
		}
		return writeThumb(dst, im.Small(thumbWidth))
	}
	switch strings.ToLower(filepath.Ext(fileOf(src))) {
	case ".jpg", ".jpeg", ".jfif", ".png", ".webp", ".gif", ".bmp":
	default:
		return errNotOurs
	}
	raw, err := readSource(ctx, src)
	if err != nil {
		return err
	}
	cfg, kind, err := image.DecodeConfig(bytes.NewReader(raw))
	if err != nil || cfg.Width <= 0 || cfg.Height <= 0 || int64(cfg.Width)*int64(cfg.Height) > thumbPixels {
		return errNotOurs
	}
	im, _, err := image.Decode(bytes.NewReader(raw))
	if err != nil {
		return errNotOurs
	}
	turn := 1
	if kind == "jpeg" {
		turn = exifOrientation(raw)
	}
	b := im.Bounds()
	w := b.Dx()
	if turn >= 5 { // lies on its side
		w = b.Dy()
	}
	k := min(1, float64(thumbWidth)/float64(w))
	small := image.NewRGBA(image.Rect(0, 0, max(1, int(float64(b.Dx())*k+0.5)), max(1, int(float64(b.Dy())*k+0.5))))
	draw.Draw(small, small.Bounds(), image.NewUniform(color.RGBA{0x80, 0x80, 0x80, 0xff}), image.Point{}, draw.Src)
	from := im
	// A photo of many megapixels goes down in two steps: the first is quick.
	if mid := small.Bounds().Dx() * 3; mid < b.Dx() {
		m := image.NewRGBA(image.Rect(0, 0, mid, small.Bounds().Dy()*3))
		draw.ApproxBiLinear.Scale(m, m.Bounds(), im, b, draw.Src, nil)
		from = m
	}
	draw.CatmullRom.Scale(small, small.Bounds(), from, from.Bounds(), draw.Over, nil)
	return writeThumb(dst, upright(small, turn))
}

func writeThumb(dst string, im image.Image) error {
	var out bytes.Buffer
	if err := jpeg.Encode(&out, im, &jpeg.Options{Quality: 82}); err != nil {
		return err
	}
	return os.WriteFile(dst, out.Bytes(), 0o644)
}

func init() { image.RegisterFormat("bmp", "BM", bmp.Decode, bmp.DecodeConfig) }

func readSource(ctx context.Context, src string) ([]byte, error) {
	rs, done, err := openMusicSource(ctx, src)
	if err != nil {
		return nil, err
	}
	if f, ok := rs.(*os.File); ok {
		defer done()
		return io.ReadAll(io.LimitReader(f, thumbSource))
	}
	done()
	return readURL(ctx, src)
}

// exifOrientation is how a JPEG asks to be turned (1 to 8, 1: not at all).
func exifOrientation(b []byte) int {
	for i := 2; i+4 <= len(b) && b[i] == 0xff; {
		n := int(binary.BigEndian.Uint16(b[i+2:]))
		if b[i+1] == 0xda || n < 2 || i+2+n > len(b) {
			break
		}
		if seg := b[i+4 : i+2+n]; b[i+1] == 0xe1 && bytes.HasPrefix(seg, []byte("Exif\x00\x00")) {
			return tiffOrientation(seg[6:])
		}
		i += 2 + n
	}
	return 1
}

func tiffOrientation(t []byte) int {
	if len(t) < 8 {
		return 1
	}
	var o binary.ByteOrder = binary.LittleEndian
	if t[0] == 'M' {
		o = binary.BigEndian
	}
	at := int64(o.Uint32(t[4:]))
	if at+2 > int64(len(t)) {
		return 1
	}
	n := int64(o.Uint16(t[at:]))
	for k := range n {
		e := at + 2 + k*12
		if e+12 > int64(len(t)) {
			break
		}
		if o.Uint16(t[e:]) == 0x0112 {
			if v := int(o.Uint16(t[e+8:])); v >= 1 && v <= 8 {
				return v
			}
			break
		}
	}
	return 1
}

// upright turns and mirrors im as orientation o says.
func upright(im *image.RGBA, o int) *image.RGBA {
	if o <= 1 || o > 8 {
		return im
	}
	w, h := im.Bounds().Dx(), im.Bounds().Dy()
	ow, oh := w, h
	if o >= 5 {
		ow, oh = h, w
	}
	out := image.NewRGBA(image.Rect(0, 0, ow, oh))
	for y := range oh {
		for x := range ow {
			var sx, sy int
			switch o {
			case 2:
				sx, sy = w-1-x, y
			case 3:
				sx, sy = w-1-x, h-1-y
			case 4:
				sx, sy = x, h-1-y
			case 5:
				sx, sy = y, x
			case 6:
				sx, sy = y, h-1-x
			case 7:
				sx, sy = w-1-y, h-1-x
			case 8:
				sx, sy = w-1-y, x
			}
			copy(out.Pix[out.PixOffset(x, y):][:4], im.Pix[im.PixOffset(sx, sy):][:4])
		}
	}
	return out
}
