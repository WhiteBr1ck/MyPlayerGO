package lyrics

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
)

// Song is what a song is looked up by.
type Song struct {
	Title, Artist, Album string
	Duration             float64 // seconds
}

// ErrNone: LRCLIB doesn't have the song.
var ErrNone = errors.New("no lyrics found")

// Base is LRCLIB's address (tests change it).
var Base = "https://lrclib.net"

type entry struct {
	TrackName    string  `json:"trackName"`
	ArtistName   string  `json:"artistName"`
	Duration     float64 `json:"duration"`
	Instrumental bool    `json:"instrumental"`
	Plain        string  `json:"plainLyrics"`
	Synced       string  `json:"syncedLyrics"`
}

// sameLength: two recordings of a song that differ by more are different
// ones, and the times of one don't fit the other.
const sameLength = 3.0

// Find looks a song up at LRCLIB.
func Find(ctx context.Context, hc *http.Client, s Song) (Lyrics, error) {
	if s.Title == "" || s.Artist == "" {
		return Lyrics{}, ErrNone
	}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	var found []entry
	err := get(ctx, hc, "/api/search", url.Values{"track_name": {s.Title}, "artist_name": {firstArtist(s.Artist)}}, &found)
	if err != nil {
		return Lyrics{}, err
	}
	best, score := -1, math.Inf(-1)
	for i, e := range found {
		if e.Instrumental || e.Synced == "" && e.Plain == "" {
			continue
		}
		v := 0.0
		d := math.Abs(e.Duration - s.Duration)
		switch {
		case s.Duration <= 0:
		case d <= sameLength:
			v += 4 - d
		case e.Synced != "" && e.Plain == "":
			continue
		default:
			v -= 4 // its words may do, its times won't
		}
		if e.Synced != "" {
			v += 2
		}
		if key(e.TrackName) == key(s.Title) {
			v += 2
		}
		if v > score {
			best, score = i, v
		}
	}
	if best < 0 {
		return Lyrics{}, ErrNone
	}
	e := found[best]
	if e.Synced != "" && (s.Duration <= 0 || math.Abs(e.Duration-s.Duration) <= sameLength) {
		if l := Parse(e.Synced); !l.Empty() {
			return l, nil
		}
	}
	l := Parse(e.Plain)
	if l.Empty() {
		return Lyrics{}, ErrNone
	}
	return l, nil
}

func get(ctx context.Context, hc *http.Client, path string, q url.Values, out any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, Base+path+"?"+q.Encode(), nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "MyPlayerGO/"+buildinfo.Version)
	resp, err := hc.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	switch {
	case resp.StatusCode == http.StatusNotFound:
		return ErrNone
	case resp.StatusCode != http.StatusOK:
		return fmt.Errorf("LRCLIB: HTTP %s", strconv.Itoa(resp.StatusCode))
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 8<<20)).Decode(out)
}

// firstArtist is the first of several ("A / B", "A; B", "A feat. B").
func firstArtist(s string) string {
	low := strings.ToLower(s)
	cut := len(s)
	for _, sep := range []string{" / ", "/", ";", "、", " feat", " ft.", ",", "，"} {
		if i := strings.Index(low, sep); i > 0 && i < cut && len(low) == len(s) {
			cut = i
		}
	}
	return strings.TrimSpace(s[:cut])
}

// key is a title without what is around its letters: case, spaces, marks.
func key(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsLetter(r) || unicode.IsDigit(r) {
			return unicode.ToLower(r)
		}
		return -1
	}, s)
}
