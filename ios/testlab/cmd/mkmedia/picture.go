package main

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"io"
	"math"
	"math/rand/v2"
	"os"
	"strings"
	"sync"
	"unsafe"

	"golang.org/x/image/font"
	"golang.org/x/image/font/opentype"
	"golang.org/x/image/math/fixed"
)

// A picture is what a clip shows: its title and its own name, a timecode, a
// frame number, a bouncing ball and a scrolling strip (judder shows), and a
// white square that flashes with the beep at the start of every second.
type picture struct {
	W, H     int
	Num, Den int // frames per second
	Dur      float64
	Title    string
	Lines    []string // smaller, below the title
	Theme    int
	Transfer string // sdr, pq, hlg, dv5 (Dolby Vision profile 5)
	Matrix   string // 601, 709, 2020
	Depth    int    // 8, 10
	Grain    int    // amplitude in 8-bit steps, 0 none
	Clock    bool   // minute and second within ten minutes, not a timecode (live channels)
}

func (p picture) fps() float64 { return float64(p.Num) / float64(p.Den) }
func (p picture) frames() int  { return int(math.Round(p.Dur * p.fps())) }

/* ---------- Text ---------- */

var fonts = struct {
	sync.Mutex
	cjk, latin *opentype.Font
	faces      map[string]font.Face
}{faces: map[string]font.Face{}}

func loadFont(p string, index int) *opentype.Font {
	b, err := os.ReadFile(p)
	check(err)
	if strings.HasSuffix(p, ".ttc") {
		c, err := opentype.ParseCollection(b)
		check(err)
		f, err := c.Font(index)
		check(err)
		return f
	}
	f, err := opentype.Parse(b)
	check(err)
	return f
}

func face(latin bool, size float64) font.Face {
	if fonts.cjk == nil {
		fonts.cjk = loadFont("/System/Library/Fonts/Hiragino Sans GB.ttc", 2)
		fonts.latin = loadFont("/System/Library/Fonts/Supplemental/Arial Bold.ttf", 0)
	}
	k := fmt.Sprint(latin, size)
	if f := fonts.faces[k]; f != nil {
		return f
	}
	src := fonts.cjk
	if latin {
		src = fonts.latin
	}
	f, err := opentype.NewFace(src, &opentype.FaceOptions{Size: size, DPI: 72, Hinting: font.HintingNone})
	check(err)
	fonts.faces[k] = f
	return f
}

// mask is text as coverage.
func mask(s string, latin bool, size float64) *image.Alpha {
	fonts.Lock()
	defer fonts.Unlock()
	f := face(latin, size)
	w := font.MeasureString(f, s).Ceil() + 4
	m := f.Metrics()
	img := image.NewAlpha(image.Rect(0, 0, w, m.Ascent.Ceil()+m.Descent.Ceil()+2))
	d := font.Drawer{Dst: img, Src: image.Opaque, Face: f, Dot: fixed.P(2, m.Ascent.Ceil())}
	d.DrawString(s)
	return img
}

// drawText puts s into img, its middle at cx, its top at y; the size
// shrinks until it fits into maxW. It returns the height used.
func drawText(img draw.Image, s string, latin bool, size float64, cx, y, maxW int, c color.Color) int {
	m := mask(s, latin, size)
	for m.Rect.Dx() > maxW && size > 8 {
		size *= math.Max(0.5, float64(maxW)/float64(m.Rect.Dx())*0.98)
		m = mask(s, latin, size)
	}
	r := m.Rect.Add(image.Pt(cx-m.Rect.Dx()/2, y))
	draw.DrawMask(img, r, image.NewUniform(c), image.Point{}, m, image.Point{}, draw.Over)
	return m.Rect.Dy()
}

/* ---------- Colour ---------- */

func srgbToLinear(v float64) float64 {
	if v <= 0.04045 {
		return v / 12.92
	}
	return math.Pow((v+0.055)/1.055, 2.4)
}

func pqEncode(nits float64) float64 {
	const m1, m2, c1, c2, c3 = 2610.0 / 16384, 2523.0 / 4096 * 128, 3424.0 / 4096, 2413.0 / 4096 * 32, 2392.0 / 4096 * 32
	y := math.Pow(math.Max(nits, 0)/10000, m1)
	return math.Pow((c1+c2*y)/(1+c3*y), m2)
}

// hlgEncode: nits on a 1000 nit display, the system gamma undone roughly.
func hlgEncode(nits float64) float64 {
	e := math.Pow(math.Max(nits, 0)/1000, 1/1.2)
	if e <= 1.0/12 {
		return math.Sqrt(3 * e)
	}
	const a, b, c = 0.17883277, 0.28466892, 0.55991073
	return math.Min(1, a*math.Log(12*e-b)+c)
}

// code turns light into Y, Cb, Cr code values of the clip. For HDR, r g b
// are nits in BT.2020; for SDR they are the usual 0…1 values.
func (p picture) code(r, g, b float64) [3]uint16 {
	switch p.Transfer {
	case "dv5":
		return dv5(r, g, b)
	case "pq":
		r, g, b = pqEncode(r), pqEncode(g), pqEncode(b)
	case "hlg":
		r, g, b = hlgEncode(r), hlgEncode(g), hlgEncode(b)
	}
	kr, kb := 0.2126, 0.0722
	switch p.Matrix {
	case "601":
		kr, kb = 0.299, 0.114
	case "2020":
		kr, kb = 0.2627, 0.0593
	}
	y := kr*r + (1-kr-kb)*g + kb*b
	cb, cr := (b-y)/(2*(1-kb)), (r-y)/(2*(1-kr))
	s := float64(int(1) << (p.Depth - 8))
	q := func(v float64) uint16 { return uint16(math.Round(math.Max(0, math.Min(255, v)) * s)) }
	return [3]uint16{q(16 + 219*y), q(128 + 224*cb), q(128 + 224*cr)}
}

// of is a screen colour in the clip's code values: white is 203 nits in
// HDR, BT.709 colours keep their look.
func (p picture) of(c color.RGBA) [3]uint16 {
	r, g, b := float64(c.R)/255, float64(c.G)/255, float64(c.B)/255
	if p.Transfer == "sdr" {
		return p.code(r, g, b)
	}
	r, g, b = srgbToLinear(r)*203, srgbToLinear(g)*203, srgbToLinear(b)*203
	return p.code(0.6274*r+0.3293*g+0.0433*b, 0.0691*r+0.9195*g+0.0114*b, 0.0164*r+0.0880*g+0.8956*b)
}

/* ---------- Frames ---------- */

type planes struct {
	w, h    int
	y, u, v []uint16
}

func newPlanes(w, h int) *planes {
	return &planes{w: w, h: h, y: make([]uint16, w*h), u: make([]uint16, w*h/4), v: make([]uint16, w*h/4)}
}

func (f *planes) set(x, y int, c [3]uint16) {
	if x < 0 || y < 0 || x >= f.w || y >= f.h {
		return
	}
	f.y[y*f.w+x] = c[0]
	i := (y/2)*(f.w/2) + x/2
	f.u[i], f.v[i] = c[1], c[2]
}

func (f *planes) rect(x0, y0, x1, y1 int, c [3]uint16) {
	x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, f.w), min(y1, f.h)
	for y := y0; y < y1; y++ {
		row := f.y[y*f.w : (y+1)*f.w]
		for x := x0; x < x1; x++ {
			row[x] = c[0]
		}
		if y%2 == 0 {
			i := (y / 2) * (f.w / 2)
			for x := x0 / 2; x < x1/2; x++ {
				f.u[i+x], f.v[i+x] = c[1], c[2]
			}
		}
	}
}

func (f *planes) disc(cx, cy, r int, c [3]uint16) {
	for y := -r; y <= r; y++ {
		half := int(math.Sqrt(float64(r*r - y*y)))
		f.rect(cx-half, cy+y, cx+half, cy+y+1, c)
	}
}

// ink blends a text mask in.
func (f *planes) ink(m *image.Alpha, x0, y0 int, c [3]uint16) {
	mw, mh := m.Rect.Dx(), m.Rect.Dy()
	mix := func(a uint16, b uint16, k int) uint16 { return uint16((int(a)*(255-k) + int(b)*k) / 255) }
	for y := 0; y < mh; y++ {
		if y0+y < 0 || y0+y >= f.h {
			continue
		}
		for x := 0; x < mw; x++ {
			a := int(m.Pix[y*m.Stride+x])
			if a == 0 || x0+x < 0 || x0+x >= f.w {
				continue
			}
			i := (y0+y)*f.w + x0 + x
			f.y[i] = mix(f.y[i], c[0], a)
			if (y0+y)%2 == 0 && (x0+x)%2 == 0 {
				j := ((y0+y)/2)*(f.w/2) + (x0+x)/2
				f.u[j], f.v[j] = mix(f.u[j], c[1], a), mix(f.v[j], c[2], a)
			}
		}
	}
}

var themes = [][3]color.RGBA{ // dark, light, accent
	{{18, 32, 58, 255}, {52, 104, 150, 255}, {255, 176, 58, 255}},
	{{60, 18, 24, 255}, {170, 62, 48, 255}, {255, 226, 150, 255}},
	{{14, 48, 40, 255}, {48, 140, 104, 255}, {250, 240, 120, 255}},
	{{42, 22, 66, 255}, {128, 74, 168, 255}, {120, 230, 230, 255}},
	{{34, 34, 38, 255}, {112, 112, 122, 255}, {255, 96, 80, 255}},
	{{70, 44, 12, 255}, {204, 138, 52, 255}, {70, 200, 255, 255}},
	{{8, 44, 66, 255}, {30, 150, 170, 255}, {255, 120, 160, 255}},
}

func lerp(a, b color.RGBA, k float64) color.RGBA {
	m := func(x, y uint8) uint8 { return uint8(float64(x) + (float64(y)-float64(x))*k) }
	return color.RGBA{m(a.R, b.R), m(a.G, b.G), m(a.B, b.B), 255}
}

// painter draws the frames of one picture.
type painter struct {
	picture
	u          float64 // one unit: the layout is 1600 × 900 units, centred
	ox, oy     int
	base       *planes
	glyphs     map[rune]*image.Alpha
	small      map[rune]*image.Alpha
	white, acc [3]uint16
	dark, mid  [3]uint16
	noise      []int16
	nw         int
}

func newPainter(p picture) *painter {
	if p.Transfer == "" {
		p.Transfer = "sdr"
	}
	if p.Matrix == "" {
		p.Matrix = "709"
	}
	if p.Depth == 0 {
		p.Depth = 8
	}
	a := &painter{picture: p, glyphs: map[rune]*image.Alpha{}, small: map[rune]*image.Alpha{}}
	a.u = math.Min(float64(p.W)/1600, float64(p.H)/900)
	a.ox, a.oy = (p.W-int(1600*a.u))/2, (p.H-int(900*a.u))/2
	th := themes[p.Theme%len(themes)]
	img := image.NewRGBA(image.Rect(0, 0, p.W, p.H))
	for y := range p.H {
		for x := range p.W {
			k := 0.6*float64(y)/float64(p.H) + 0.4*float64(x)/float64(p.W)
			img.SetRGBA(x, y, lerp(th[1], th[0], k))
		}
	}
	white := color.RGBA{255, 255, 255, 255}
	soft := color.RGBA{225, 225, 225, 255}
	cx := p.W / 2
	y := a.Y(70)
	y += drawText(img, p.Title, false, 96*a.u, cx, y, int(1360*a.u), white) + a.n(8)
	for _, l := range p.Lines {
		y += drawText(img, l, false, 34*a.u, cx, y, int(1480*a.u), soft) + a.n(4)
	}
	f := newPlanes(p.W, p.H)
	// Colours repeat a lot in a gradient: remember them.
	memo := map[color.RGBA][3]uint16{}
	for y := range p.H {
		for x := range p.W {
			c := img.RGBAAt(x, y)
			v, ok := memo[c]
			if !ok {
				v = p.of(c)
				memo[c] = v
			}
			f.y[y*p.W+x] = v[0]
			if y%2 == 0 && x%2 == 0 {
				i := (y/2)*(p.W/2) + x/2
				f.u[i], f.v[i] = v[1], v[2]
			}
		}
	}
	a.base = f
	a.white, a.acc, a.dark, a.mid = p.of(white), p.of(th[2]), p.of(color.RGBA{0, 0, 0, 255}), p.of(lerp(th[0], th[1], 0.25))
	if p.Transfer != "sdr" {
		// Patches of known brightness, to judge tone mapping by eye.
		for i, n := range []float64{50, 100, 203, 400, 600, 1000, 2000, 4000} {
			x0 := a.X(200 + float64(i)*150)
			f.rect(x0, a.Y(700), x0+a.n(140), a.Y(760), p.code(n, n, n))
			m := mask(fmt.Sprintf("%.0f", n), true, 26*a.u)
			f.ink(m, x0+a.n(70)-m.Rect.Dx()/2, a.Y(766), a.white)
		}
	}
	for _, r := range "0123456789:?" {
		a.glyphs[r] = mask(string(r), true, 170*a.u)
	}
	for _, r := range "0123456789" {
		a.small[r] = mask(string(r), true, 40*a.u)
	}
	if p.Grain > 0 {
		rng := rand.New(rand.NewPCG(1, 2))
		a.nw = p.W + 512
		a.noise = make([]int16, a.nw*(p.H+512))
		s := float64(p.Grain * (int(1) << (p.Depth - 8)))
		for i := range a.noise {
			a.noise[i] = int16(rng.NormFloat64() * s / 2)
		}
	}
	return a
}

func (a *painter) n(v float64) int { return int(math.Round(v * a.u)) }
func (a *painter) X(v float64) int { return a.ox + a.n(v) }
func (a *painter) Y(v float64) int { return a.oy + a.n(v) }

func (a *painter) digits(f *planes, g map[rune]*image.Alpha, s string, cx, y int, c [3]uint16) {
	dw := g['0'].Rect.Dx() - 4
	w := 0
	for _, r := range s {
		if r == ':' {
			w += dw * 6 / 10
		} else {
			w += dw
		}
	}
	x := cx - w/2
	for _, r := range s {
		m, cell := g[r], dw
		if r == ':' {
			cell = dw * 6 / 10
		}
		f.ink(m, x+(cell-m.Rect.Dx())/2, y, c)
		x += cell
	}
}

func (a *painter) frame(n int, f *planes) {
	copy(f.y, a.base.y)
	copy(f.u, a.base.u)
	copy(f.v, a.base.v)
	fps := a.fps()
	t := float64(n) / fps
	// The strip scrolls a twelfth of the width per second.
	stripe := a.n(80)
	if stripe < 4 {
		stripe = 4
	}
	off := int(t * float64(a.W) / 12)
	y0, y1 := a.Y(850), a.Y(885)
	for x := -((off) % (2 * stripe)); x < a.W; x += 2 * stripe {
		f.rect(x, y0, x+stripe, y1, a.mid)
	}
	// The ball crosses once in four seconds and bounces once a second:
	// it touches the ground at the beep.
	ph := math.Mod(t, 8) / 4
	if ph > 1 {
		ph = 2 - ph
	}
	s := math.Mod(t, 1)
	bx := a.X(100 + 1400*ph)
	by := a.Y(660 - 230*4*s*(1-s))
	f.disc(bx, by, a.n(36), a.acc)
	// The flash: the first 80 ms of every second.
	if s < 0.08 {
		f.rect(a.X(1490), a.Y(20), a.X(1580), a.Y(110), a.white)
	} else {
		f.rect(a.X(1490), a.Y(20), a.X(1580), a.Y(110), a.dark)
	}
	sec := int(t + 1e-6)
	if a.Clock {
		a.digits(f, a.glyphs, fmt.Sprintf("?%d:%02d", sec/60%10, sec%60), a.W/2, a.Y(400), a.white)
	} else {
		ff := n - int(math.Ceil(float64(sec)*fps-1e-6))
		a.digits(f, a.glyphs, fmt.Sprintf("%02d:%02d:%02d:%02d", sec/3600, sec/60%60, sec%60, ff), a.W/2, a.Y(400), a.white)
	}
	a.digits(f, a.small, fmt.Sprintf("%06d", n), a.W/2, a.Y(600), a.acc)
	// How far the clip is.
	f.rect(a.X(100), a.Y(820), a.X(1500), a.Y(830), a.dark)
	f.rect(a.X(100), a.Y(820), a.X(100+1400*float64(n)/float64(max(1, a.frames()-1))), a.Y(830), a.acc)
	if a.noise != nil {
		rng := rand.New(rand.NewPCG(uint64(n), 7))
		dx, dy := rng.IntN(500), rng.IntN(500)
		lo, hi := int32(16<<(a.Depth-8)), int32(235<<(a.Depth-8))
		for y := range a.H {
			row := f.y[y*a.W : (y+1)*a.W]
			ns := a.noise[(y+dy)*a.nw+dx:][:a.W]
			for x := range row {
				v := int32(row[x]) + int32(ns[x])
				row[x] = uint16(min(max(v, lo), hi))
			}
		}
	}
}

func (f *planes) bytes(depth int, out []byte) []byte {
	out = out[:0]
	for _, p := range [][]uint16{f.y, f.u, f.v} {
		if depth > 8 {
			out = append(out, unsafe.Slice((*byte)(unsafe.Pointer(&p[0])), len(p)*2)...)
			continue
		}
		for _, v := range p {
			out = append(out, byte(v))
		}
	}
	return out
}

const workers = 4 // the encoder needs cores too

// write sends every frame, in order, as yuv420p or yuv420p10le.
func (a *painter) write(w io.Writer) error {
	total := a.frames()
	type job struct {
		n    int
		done chan []byte
	}
	jobs := make(chan job)
	order := make(chan chan []byte, workers*2)
	free := make(chan []byte, workers*3+2)
	stop := make(chan struct{})
	defer close(stop)
	for range workers {
		go func() {
			f := newPlanes(a.W, a.H)
			for j := range jobs {
				a.frame(j.n, f)
				var buf []byte
				select {
				case buf = <-free:
				default:
				}
				j.done <- f.bytes(a.Depth, buf)
			}
		}()
	}
	go func() {
		defer close(jobs)
		defer close(order)
		for n := range total {
			j := job{n, make(chan []byte, 1)}
			select {
			case order <- j.done:
			case <-stop:
				return
			}
			jobs <- j
		}
	}()
	for done := range order {
		b := <-done
		if _, err := w.Write(b); err != nil {
			return err
		}
		select {
		case free <- b:
		default:
		}
	}
	return nil
}
