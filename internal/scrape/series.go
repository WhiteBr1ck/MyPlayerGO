package scrape

import (
	"path"
	"regexp"
	"strings"
)

// What names say about a show's folders, for the browser's poster wall.

// SeasonFolder reads a folder's name as one season of a show: "Season 1",
// "第二季", "Specials" (season 0), or a release of one ("Show.S02.1080p…",
// whose title is returned to tell shows apart).
func SeasonFolder(name string) (season int, title string, ok bool) {
	if n, ok := seasonDir(name); ok {
		return n, "", true
	}
	switch strings.ToLower(strings.TrimSpace(name)) {
	case "specials", "special", "sp", "sps", "ova", "ovas", "特别篇", "番外", "番外篇":
		return 0, "", true
	}
	if g := ParseName(name); g.Season > 0 && g.Episode == 0 && reSeasonMark.MatchString(name) {
		return g.Season, TitleKey(g.Title), true
	}
	return 0, "", false
}

// TitleKey is a title for comparing: letters and digits only, one case.
func TitleKey(s string) string { return string(normTitle(s)) }

// IsExtra reports whether a video is named as a trailer, sample or extra.
func IsExtra(name string) bool { return isExtra(name) }

// SidelineFolder reports whether a folder is named as something kept beside
// the episodes (extras, subtitles, scans), not a part of the show.
func SidelineFolder(name string) bool {
	switch strings.ToLower(strings.TrimSpace(name)) {
	case "extras", "extra", "bonus", "bonuses", "bonus features", "bonus disc", "bonus discs", "bonus cd", "bonus cds", "bonus videos", "bd scans", "featurettes", "trailers", "trailer", "behind the scenes", "deleted scenes", "interviews", "scenes", "shorts", "sample", "samples", "theme-music", "backdrops", "subs", "sub", "subtitles", "字幕", "fonts", "字体", "scans", "cds", "cd", "menu", "menus", "nc", "ncop", "nced", "pv", "cm", "cms", "花絮", "特典", "特典映像", "映像特典", "预告", "预告片", "特辑":
		return true
	}
	return strings.HasPrefix(name, ".")
}

var (
	// Bracketed bonus tags commonly used in BD/anime releases (e.g. VCB-Studio SPs):
	// [NCOP], [NCED_EP01], [Menu01], [Menu07(OVA)], [PV01(OVA)], [CM01],
	// [Blu-ray & DVD Selling CM], [Christmas Live CM], [Binaural Commentary EP01],
	// [Binaural Sound EP02], [Cover Song Collection], [IV], etc.
	reBonusBracket = regexp.MustCompile(`(?i)^(?:ncop\s*\d*|nced\s*\d*|creditless|textless|clean[\s._-]*(?:op|ed)\s*\d*|menu\s*\d*|bd[\s._-]*menu|dvd[\s._-]*menu|pv\s*\d*|cm\s*\d*|iv\s*\d*|spot\s*\d*|promo\s*\d*|preview\s*\d*|teaser\s*\d*|trailer\s*\d*|binaural[\s._-]+(?:commentary|sound)|audio[\s._-]+commentary|commentary|cover[\s._-]+song|music[\s._-]+video|character[\s._-]+song|interview|cast[\s._-]+talk|talk[\s._-]+show|making(?:[\s._-]+of)?|behind[\s._-]+the[\s._-]+scenes|deleted[\s._-]+scenes?|featurette|digest|web[\s._-]+preview|next[\s._-]+episode[\s._-]+preview|picture[\s._-]+drama|audio[\s._-]+drama|scan|scans)(?:$|[\s._(-])|(?i)\b(?:selling|live|tv|blu-?ray|dvd)[\s._-]+cm\b|(?i)\bcommentary\b`)

	// Unambiguous bonus tokens even outside brackets.
	reBonusLoose = regexp.MustCompile(`(?i)(?:^|[\s._\[【(（-])(?:ncop\d*|nced\d*|creditless|textless|clean[\s._-]*(?:op|ed)\d*|menu\d+|pv\d+|cm\d+|binaural[\s._-]+(?:commentary|sound)|audio[\s._-]+commentary|cover[\s._-]+song|selling[\s._-]+cm|live[\s._-]+cm|making[\s._-]+of|behind[\s._-]+the[\s._-]+scenes|deleted[\s._-]+scenes?|featurette|web[\s._-]+preview|next[\s._-]+episode[\s._-]+preview|picture[\s._-]+drama|audio[\s._-]+drama|cast[\s._-]+talk)(?:$|[\s._\]】)）-]|(?:\([^)]*\)))`)

	// Additional bonus tokens when the file already lives inside an SPs/Specials folder.
	reBonusInSpecialDir = regexp.MustCompile(`(?i)(?:^|[\s._\[【(（-])(?:menu\d*|pv\d*|cm\d*|iv\d*|spot\d*|promo\d*|preview\d*|commentary|interview|making|digest|talk[\s._-]*show|music[\s._-]*video|event)(?:$|[\s._\]】)）-]|(?:\([^)]*\)))`)

	// Explicit Season 0 or Special / OVA / OAD markers.
	reExplicitSeason0 = regexp.MustCompile(`(?i)(?:^|[\s._\[【(（-])(?:s00e\d+|season[\s._-]*0(?:\b|$)|0x\d{2,3})(?:$|[\s._\]】)）-]|e\d+)`)
	reSpecialTag      = regexp.MustCompile(`(?i)(?:^|[\s._\[【(（-])(?:ova\s*\d*|oad\s*\d*|sp\s*\d*|special\s*\d*|特别篇|番外篇?)(?:$|[\s._\]】)）-]|(?:\([^)]*\)))`)
)

// IsShowBonus reports whether a video inside a TV/anime show is a bonus/extra
// asset (NCOP, NCED, BD Menu, PV, CM, Commentary, IV, etc.) rather than a main
// episode or real OVA/Special.
func IsShowBonus(name, relDir string) bool {
	if isExtra(name) {
		return true
	}
	inSpecialDir := false
	for _, seg := range strings.Split(strings.ReplaceAll(relDir, `\`, "/"), "/") {
		seg = strings.TrimSpace(seg)
		if seg == "" {
			continue
		}
		if SidelineFolder(seg) {
			return true
		}
		if sn, title, ok := SeasonFolder(seg); ok && sn == 0 && title == "" {
			inSpecialDir = true
		}
	}
	base := name
	if isVideoName(base) {
		base = base[:strings.LastIndexByte(base, '.')]
	}
	// Check every [...] or 【...】 block first so [Menu07(OVA)] / [PV01(OVA)] / [IV] match reliably.
	for _, m := range reSquare.FindAllStringSubmatch(base, -1) {
		if reBonusBracket.MatchString(strings.TrimSpace(m[1])) {
			return true
		}
	}
	for _, m := range reCNBracket.FindAllStringSubmatch(base, -1) {
		if reBonusBracket.MatchString(strings.TrimSpace(m[1])) {
			return true
		}
	}
	if reBonusLoose.MatchString(base) {
		return true
	}
	if inSpecialDir && reBonusInSpecialDir.MatchString(base) {
		return true
	}
	return false
}

// IsSpecialItem reports whether a non-bonus video is a Season 0 Special (S00E##,
// inside Specials/OVA/SPs folder, or tagged OVA/OAD/SP/Special).
func IsSpecialItem(name, relDir string) bool {
	if IsShowBonus(name, relDir) {
		return false
	}
	base := name
	if isVideoName(base) {
		base = base[:strings.LastIndexByte(base, '.')]
	}
	if reExplicitSeason0.MatchString(base) {
		return true
	}
	dirBase := path.Base(strings.ReplaceAll(relDir, `\`, "/"))
	if sn, title, ok := SeasonFolder(dirBase); ok && sn == 0 && title == "" {
		return true
	}
	if reSpecialTag.MatchString(base) {
		return true
	}
	return false
}
