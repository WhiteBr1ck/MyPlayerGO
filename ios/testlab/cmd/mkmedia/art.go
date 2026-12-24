package main

import (
	"fmt"
	"image"
	"image/color"
	"image/jpeg"
	"math"
	"os"
	"strings"
)

func jpegTo(p string, img image.Image) error {
	f, err := os.Create(p)
	if err != nil {
		return err
	}
	defer f.Close()
	return jpeg.Encode(f, img, &jpeg.Options{Quality: 88})
}

// art draws a poster, a fanart or a cover: rings and a horizon in the
// theme's colours, the title on posters and covers.
func art(w, h, theme int, title, small string) image.Image {
	th := themes[theme%len(themes)]
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	cx, cy, r := float64(w)*0.62, float64(h)*0.36, math.Min(float64(w), float64(h))*0.27
	seed := float64(hash(title)%1000) / 1000 * math.Pi
	for y := range h {
		for x := range w {
			fx, fy := float64(x), float64(y)
			k := fy / float64(h)
			c := lerp(th[1], th[0], k)
			d := math.Hypot(fx-cx, fy-cy) / r
			if d < 1 {
				c = lerp(th[2], th[1], d*0.7)
			} else if ring := math.Abs(math.Mod(d*3+seed, 1) - 0.5); d < 2.4 && ring < 0.06 {
				c = lerp(c, th[2], 0.35*(2.4-d))
			}
			hill := float64(h)*0.68 + math.Sin(fx/float64(w)*7+seed)*float64(h)*0.03 + math.Sin(fx/float64(w)*17+seed*3)*float64(h)*0.012
			if fy > hill {
				c = lerp(th[0], color.RGBA{0, 0, 0, 255}, math.Min(1, 0.35+(fy-hill)/float64(h)*1.5))
			}
			img.SetRGBA(x, y, c)
		}
	}
	if title != "" {
		y := h * 76 / 100
		y += drawText(img, title, false, float64(w)*0.13, w/2, y, w*88/100, color.RGBA{255, 255, 255, 255})
		drawText(img, small, false, float64(w)*0.05, w/2, y+h/100, w*88/100, th[2])
	}
	return img
}

func artStep(p string, w, h, theme int, title, small string) step {
	return step{p, func(out string) error { return jpegTo(out, art(w, h, theme, title, small)) }}
}

func esc(s string) string {
	return strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;").Replace(s)
}

type info struct {
	Title, Original, Plot string
	Year                  int
	TMDB                  int
	Genres                []string
	Director              string
	Rating                float64
}

func movieNFO(i info) string {
	var b strings.Builder
	fmt.Fprintf(&b, "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<movie>\n  <title>%s</title>\n  <originaltitle>%s</originaltitle>\n  <year>%d</year>\n  <plot>%s</plot>\n", esc(i.Title), esc(i.Original), i.Year, esc(i.Plot))
	if i.Rating > 0 {
		fmt.Fprintf(&b, "  <ratings><rating name=\"themoviedb\" max=\"10\" default=\"true\"><value>%.1f</value></rating></ratings>\n", i.Rating)
	}
	for _, g := range i.Genres {
		fmt.Fprintf(&b, "  <genre>%s</genre>\n", esc(g))
	}
	if i.Director != "" {
		fmt.Fprintf(&b, "  <director>%s</director>\n", esc(i.Director))
	}
	if i.TMDB > 0 {
		fmt.Fprintf(&b, "  <uniqueid type=\"tmdb\" default=\"true\">%d</uniqueid>\n", i.TMDB)
	}
	b.WriteString("</movie>\n")
	return b.String()
}

func textStep(p, text string) step {
	return step{p, func(out string) error { return os.WriteFile(out, []byte(text), 0o644) }}
}
