// Package jxr reads JPEG XR pictures, the format of Windows' HDR
// screenshots, and writes them as mpv can show them.
package jxr

import (
	"bufio"
	"encoding/binary"
	"image"
	"io"
	"math"
	"runtime"
	"sync"
)

const maxPixels = 200 << 20

// scWhite is what 1.0 stands for in scRGB, in nits.
const scWhite = 80.0

// Image is a decoded picture: HDR ones as linear scRGB (16-bit floats,
// four to a pixel, 1.0 is 80 nits), others as plain RGB.
type Image struct {
	W, H int
	HDR  bool
	Half []uint16
	RGB  []byte
}

// Light is how bright a picture gets, in nits: its brightest spot and its
// average (MaxCLL and MaxFALL of a film of this one frame).
type Light struct{ Max, Avg float64 }

var halves = sync.OnceValue(func() *[1 << 16]float32 {
	t := new([1 << 16]float32)
	for i := range t {
		sign, exp, man := i>>15, i>>10&31, i&1023
		var v float64
		switch exp {
		case 0:
			v = math.Ldexp(float64(man), -24)
		case 31:
			v = 125 // endless or no number: as bright as PQ goes
			if man != 0 {
				v = 0
			}
		default:
			v = math.Ldexp(float64(man|1024), exp-25)
		}
		if sign == 1 {
			v = -v
		}
		t[i] = float32(v)
	}
	return t
})

// pq holds the PQ code of every value from 0 to 1 (10,000 nits), by the
// upper bits of the number.
const pqShift = 12

var pq = sync.OnceValue(func() []uint16 {
	t := make([]uint16, math.Float32bits(1)>>pqShift+1)
	for i := range t {
		y := float64(math.Float32frombits(uint32(i)<<pqShift | 1<<(pqShift-1)))
		p := math.Pow(min(1, y), 2610.0/16384)
		t[i] = uint16(math.Round(65535 * math.Pow((3424.0/4096+2413.0/128*p)/(1+2392.0/128*p), 2523.0/32)))
	}
	return t
})

// rows runs f over the picture's rows on every core.
func rows(h int, f func(part, y0, y1 int)) int {
	n := min(max(1, runtime.GOMAXPROCS(0)), h)
	var wg sync.WaitGroup
	for i := range n {
		wg.Go(func() { f(i, h*i/n, h*(i+1)/n) })
	}
	wg.Wait()
	return n
}

// WriteTIFF writes the picture uncompressed (mpv reads that several times
// as fast as a PNG): plain ones as they are, HDR ones as BT.2020 with PQ.
func (im *Image) WriteTIFF(w io.Writer) (Light, error) {
	b := bufio.NewWriterSize(w, 1<<20)
	if !im.HDR {
		tiffHeader(b, im.W, im.H, 8)
		if _, err := b.Write(im.RGB); err != nil {
			return Light{}, err
		}
		return Light{}, b.Flush()
	}
	half, code := halves(), pq()
	out := make([]byte, im.W*im.H*6)
	peak, sum := make([]float32, im.H), make([]float64, im.H)
	rows(im.H, func(_, y0, y1 int) {
		for y := y0; y < y1; y++ {
			in, to := im.Half[y*im.W*4:][:im.W*4], out[y*im.W*6:][:im.W*6]
			for x := range im.W {
				r, g, bl := half[in[x*4]], half[in[x*4+1]], half[in[x*4+2]]
				const k = scWhite / 10000
				c := [3]float32{
					(0.627404*r + 0.329283*g + 0.043313*bl) * k,
					(0.069097*r + 0.919540*g + 0.011362*bl) * k,
					(0.016391*r + 0.088013*g + 0.895595*bl) * k,
				}
				top := float32(0)
				for i, v := range c {
					v = min(1, max(0, v))
					top = max(top, v)
					binary.LittleEndian.PutUint16(to[x*6+i*2:], code[math.Float32bits(v)>>pqShift])
				}
				peak[y] = max(peak[y], top)
				sum[y] += float64(top)
			}
		}
	})
	var l Light
	for y := range im.H {
		l.Max = max(l.Max, float64(peak[y])*10000)
		l.Avg += sum[y]
	}
	l.Avg *= 10000 / float64(im.W*im.H)
	tiffHeader(b, im.W, im.H, 16)
	if _, err := b.Write(out); err != nil {
		return l, err
	}
	return l, b.Flush()
}

// tiffHeader is a TIFF file up to its pixels: RGB in one strip.
func tiffHeader(w io.Writer, width, height, bits int) {
	le := binary.LittleEndian
	type entry struct{ tag, kind, n, v uint32 }
	const n = 10
	extra := uint32(8 + 2 + n*12 + 4)
	size := uint32(width * height * 3 * bits / 8)
	b := []byte{'I', 'I', 42, 0, 8, 0, 0, 0, n, 0}
	for _, e := range []entry{
		{256, 4, 1, uint32(width)}, {257, 4, 1, uint32(height)}, {258, 3, 3, extra}, {259, 3, 1, 1}, {262, 3, 1, 2},
		{273, 4, 1, extra + 8}, {277, 3, 1, 3}, {278, 4, 1, uint32(height)}, {279, 4, 1, size}, {284, 3, 1, 1},
	} {
		b = le.AppendUint16(b, uint16(e.tag))
		b = le.AppendUint16(b, uint16(e.kind))
		b = le.AppendUint32(b, e.n)
		b = le.AppendUint32(b, e.v)
	}
	b = le.AppendUint32(b, 0)
	for range 3 {
		b = le.AppendUint16(b, uint16(bits))
	}
	b = append(b, 0, 0)
	_, _ = w.Write(b)
}

// Small is a small copy for a plain screen, at most width wide.
func (im *Image) Small(width int) *image.RGBA {
	w := min(width, im.W)
	h := max(1, (im.H*w+im.W/2)/im.W)
	out := image.NewRGBA(image.Rect(0, 0, w, h))
	lin := make([]float32, w*h*3)
	half := halves()
	rows(h, func(_, y0, y1 int) {
		for y := y0; y < y1; y++ {
			sy0, sy1 := y*im.H/h, max(y*im.H/h+1, (y+1)*im.H/h)
			for x := range w {
				sx0, sx1 := x*im.W/w, max(x*im.W/w+1, (x+1)*im.W/w)
				var c [3]float32
				n := float32((sy1 - sy0) * (sx1 - sx0))
				for sy := sy0; sy < sy1; sy++ {
					for sx := sx0; sx < sx1; sx++ {
						if im.HDR {
							p := im.Half[(sy*im.W+sx)*4:]
							for i := range c {
								c[i] += max(0, half[p[i]])
							}
						} else {
							p := im.RGB[(sy*im.W+sx)*3:]
							for i := range c {
								c[i] += float32(p[i])
							}
						}
					}
				}
				for i := range c {
					lin[(y*w+x)*3+i] = c[i] / n
				}
			}
		}
	})
	top := float32(1)
	for _, v := range lin {
		top = max(top, v*scWhite/203)
	}
	for i := range w * h {
		var c [3]byte
		if im.HDR {
			// White paper stays white paper; what is brighter goes softly to the top.
			r, g, b := lin[i*3]*scWhite/203, lin[i*3+1]*scWhite/203, lin[i*3+2]*scWhite/203
			m := max(r, g, b, 1e-6)
			k := m
			if knee := float32(0.7); m > knee && top > 1 {
				t := (m - knee) / (top - knee)
				s := (top - knee) / (1 - knee)
				k = knee + (1-knee)*(s*t)/(1+(s-1)*t)
			}
			for j, v := range [3]float32{r, g, b} {
				c[j] = srgb(v * k / m)
			}
		} else {
			for j := range c {
				c[j] = byte(lin[i*3+j] + 0.5)
			}
		}
		copy(out.Pix[i*4:], []byte{c[0], c[1], c[2], 255})
	}
	return out
}

func srgb(v float32) byte {
	x := float64(min(1, max(0, v)))
	if x <= 0.0031308 {
		x *= 12.92
	} else {
		x = 1.055*math.Pow(x, 1/2.4) - 0.055
	}
	return byte(x*255 + 0.5)
}
