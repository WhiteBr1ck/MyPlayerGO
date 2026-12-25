package vfs

import (
	"regexp"
	"slices"
	"strings"
)

var (
	reStillWord   = regexp.MustCompile(`(?i)(?:^|[-_. ])(?:extra)?(?:fanart|backdrop|background|still|stills|screenshot|snapshot|剧照|截图)[-_. ]?\d{0,3}$`)
	reStillFolder = regexp.MustCompile(`(?i)^(?:extra ?fanart|extra ?backdrops|backdrops|fanart|stills?|screenshots?|剧照|截图|图片)$`)
	reSample      = regexp.MustCompile(`(?i)(?:^|[-_. ])(?:trailer|sample|预告|预告片)\d{0,2}$`)
)

// IsStillFolder: a folder of a film's folder that holds its pictures.
func IsStillFolder(name string) bool { return reStillFolder.MatchString(name) }

// FilmStills picks, of the names in a film's folder, the pictures that show
// something of it: those named so (fanart, backdrop, still, 剧照), and, when
// the film has the folder to itself, any that isn't a poster, a logo or the
// like. Beside other films only those that carry its name.
func FilmStills(names []string, film string) []string {
	own := stem(film)
	films := 0
	var others []string // whose names begin with this one's: "Heat 2" beside "Heat"
	for _, n := range names {
		if s := stem(n); IsMediaFile(n) && !IsAudioFile(n) && !reSample.MatchString(s) {
			films++
			if s != own && strings.HasPrefix(s, own) {
				others = append(others, s)
			}
		}
	}
	var out []string
	for _, n := range names {
		if !IsImageFile(n) || strings.HasPrefix(n, ".") {
			continue
		}
		s := stem(n)
		mine := s != own && strings.HasPrefix(s, own) && !letterOrDigit(s[len(own):]) &&
			!slices.ContainsFunc(others, func(o string) bool { return strings.HasPrefix(s, o) })
		switch named := reStillWord.MatchString(s); {
		case films > 1 && !mine:
		case named, !reArtName.MatchString(s) && !reArtTail.MatchString(s) && s != own:
			out = append(out, n)
		}
	}
	return out
}

func letterOrDigit(s string) bool {
	return s != "" && (s[0] >= '0' && s[0] <= '9' || s[0] >= 'a' && s[0] <= 'z' || s[0] >= 0x80)
}
