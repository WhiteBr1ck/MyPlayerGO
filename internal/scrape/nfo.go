package scrape

import (
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/xml"
	"errors"
	"io"
	"net/url"
	"os"
	"path"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// Local metadata: Kodi NFO files and artwork next to a video come first,
// before any online source. They are read through a Folder (local disk,
// SMB, WebDAV), one listing per folder, cached.

// Folder is a directory the scraper may read small sidecar files from.
type Folder interface {
	ID() string     // stable cache id (server and path)
	Name() string   // the folder's own name
	Parent() Folder // nil at the top
	Sub(name string) Folder
	List() ([]DirEntry, error)
	Read(name string) ([]byte, error)
}

// DirEntry is one name in a Folder.
type DirEntry struct {
	Name string
	Dir  bool
	Size int64
}

// Locator finds the folder of a file key and the file's name in it. file
// is "" when the key is itself a folder (a Blu-ray disc). ok is false for
// keys whose folder can't be read.
type Locator func(key string) (dir Folder, file string, ok bool)

const (
	dirTTL     = 10 * time.Minute
	maxNFOSize = 4 << 20
	maxArtSize = 24 << 20
)

type dirCache struct {
	at      time.Time
	entries []DirEntry
	err     error
}

// list returns a folder's entries, cached for dirTTL; a listing older
// than since is read again (re-scraping looks at the disk afresh).
func (sc *Scraper) list(f Folder, since time.Time) ([]DirEntry, error) {
	id := f.ID()
	sc.mu.Lock()
	c, ok := sc.dirs[id]
	sc.mu.Unlock()
	if ok && sc.now().Sub(c.at) < dirTTL && (since.IsZero() || c.at.After(since)) {
		return c.entries, c.err
	}
	entries, err := f.List()
	sc.mu.Lock()
	if len(sc.dirs) > 2000 {
		clear(sc.dirs)
	}
	sc.dirs[id] = dirCache{at: sc.now(), entries: entries, err: err}
	sc.mu.Unlock()
	return entries, err
}

/* ---------- NFO documents ---------- */

type nfoText struct {
	Type    string `xml:"type,attr"`
	Default string `xml:"default,attr"`
	Aspect  string `xml:"aspect,attr"`
	Season  string `xml:"season,attr"`
	Value   string `xml:",chardata"`
}

type nfoDoc struct {
	XMLName       xml.Name
	Title         string    `xml:"title"`
	OriginalTitle string    `xml:"originaltitle"`
	ShowTitle     string    `xml:"showtitle"`
	Year          string    `xml:"year"`
	Premiered     string    `xml:"premiered"`
	Aired         string    `xml:"aired"`
	ReleaseDate   string    `xml:"releasedate"`
	Plot          string    `xml:"plot"`
	Outline       string    `xml:"outline"`
	Tagline       string    `xml:"tagline"`
	Genre         []string  `xml:"genre"`
	Tag           []string  `xml:"tag"`
	Studio        []string  `xml:"studio"`
	Director      []string  `xml:"director"`
	Credits       []string  `xml:"credits"`
	MPAA          string    `xml:"mpaa"`
	Runtime       string    `xml:"runtime"`
	Season        string    `xml:"season"`
	Episode       string    `xml:"episode"`
	Rating        string    `xml:"rating"`
	Ratings       []nfoRate `xml:"ratings>rating"`
	UniqueID      []nfoText `xml:"uniqueid"`
	ID            string    `xml:"id"`
	IMDBID        string    `xml:"imdbid"`
	TMDBID        string    `xml:"tmdbid"`
	TVDBID        string    `xml:"tvdbid"`
	Thumb         []nfoText `xml:"thumb"`
	Fanart        []nfoText `xml:"fanart>thumb"`
	Actor         []struct {
		Name  string `xml:"name"`
		Role  string `xml:"role"`
		Thumb string `xml:"thumb"`
		Order string `xml:"order"`
	} `xml:"actor"`

	// From a URL-only NFO (or links after the XML).
	linkIMDB, linkTMDB, linkKind string

	// own is set when the app wrote the file and nobody changed it since.
	own *ownMark
}

type nfoRate struct {
	Name    string `xml:"name,attr"`
	Max     string `xml:"max,attr"`
	Default string `xml:"default,attr"`
	Value   string `xml:"value"`
}

var (
	reIMDB     = regexp.MustCompile(`\btt\d{6,9}\b`)
	reTMDBLink = regexp.MustCompile(`themoviedb\.org/(movie|tv)/(\d+)`)
)

// parseNFO reads a Kodi NFO: XML (movie, tvshow, episodedetails), possibly
// followed by a link, or only a link to IMDb or TMDB. nil if it says nothing.
func parseNFO(b []byte) *nfoDoc {
	b = bytes.TrimPrefix(b, []byte("\xef\xbb\xbf"))
	d := &nfoDoc{}
	if i := bytes.IndexByte(b, '<'); i >= 0 {
		dec := xml.NewDecoder(bytes.NewReader(b[i:]))
		dec.Strict = false
		dec.CharsetReader = func(_ string, r io.Reader) (io.Reader, error) { return r, nil }
		for {
			tok, err := dec.Token()
			if err != nil {
				break
			}
			if se, ok := tok.(xml.StartElement); ok {
				switch strings.ToLower(se.Name.Local) {
				case "movie", "tvshow", "episodedetails", "musicvideo":
					_ = dec.DecodeElement(d, &se)
				}
				break
			}
		}
	}
	if m := reTMDBLink.FindSubmatch(b); m != nil {
		d.linkKind, d.linkTMDB = string(m[1]), string(m[2])
	}
	if m := reIMDB.Find(b); m != nil {
		d.linkIMDB = string(m)
	}
	d.own = readMark(b)
	if d.XMLName.Local == "" && d.linkIMDB == "" && d.linkTMDB == "" && d.own == nil {
		return nil
	}
	return d
}

func (d *nfoDoc) root() string { return strings.ToLower(d.XMLName.Local) }

func (d *nfoDoc) title() string { return strings.TrimSpace(d.Title) }

func (d *nfoDoc) year() int {
	if y := atoi(strings.TrimSpace(d.Year)); y >= 1900 && y < 2200 {
		return y
	}
	for _, s := range []string{d.Premiered, d.Aired, d.ReleaseDate} {
		if y := yearOf(strings.TrimSpace(s)); y >= 1900 {
			return y
		}
	}
	return 0
}

var reISODate = regexp.MustCompile(`((?:19|20)\d{2})[-/.](\d{1,2})[-/.](\d{1,2})`)

func normalizeDate(s string) string {
	s = strings.TrimSpace(s)
	if m := reISODate.FindStringSubmatch(s); m != nil {
		mo, dy := atoi(m[2]), atoi(m[3])
		if mo >= 1 && mo <= 12 && dy >= 1 && dy <= 31 {
			return m[1] + "-" + pad2(mo) + "-" + pad2(dy)
		}
	}
	return ""
}

func pad2(n int) string {
	if n < 10 {
		return "0" + strconv.Itoa(n)
	}
	return strconv.Itoa(n)
}

func (d *nfoDoc) releaseDate() string {
	for _, s := range []string{d.Premiered, d.ReleaseDate, d.Aired} {
		if norm := normalizeDate(s); norm != "" {
			return norm
		}
	}
	return ""
}

// id returns the NFO's id of a kind ("tmdb", "imdb", "tvdb"), "" if none.
func (d *nfoDoc) id(kind string) string {
	for _, u := range d.UniqueID {
		if strings.EqualFold(strings.TrimSpace(u.Type), kind) {
			if v := strings.TrimSpace(u.Value); v != "" {
				return v
			}
		}
	}
	switch kind {
	case "tmdb":
		return firstNonEmpty(strings.TrimSpace(d.TMDBID), d.linkTMDB)
	case "imdb":
		id := firstNonEmpty(strings.TrimSpace(d.IMDBID), d.linkIMDB)
		if id == "" && reIMDB.MatchString(strings.TrimSpace(d.ID)) {
			id = strings.TrimSpace(d.ID)
		}
		return id
	case "tvdb":
		id := strings.TrimSpace(d.TVDBID)
		if id == "" && d.root() == "tvshow" && atoi(strings.TrimSpace(d.ID)) > 0 {
			id = strings.TrimSpace(d.ID) // old tvshow.nfo files: <id> is TheTVDB's
		}
		return id
	}
	return ""
}

func (d *nfoDoc) rating() float64 {
	parse := func(v, max string) float64 {
		f, err := strconv.ParseFloat(strings.TrimSpace(v), 64)
		if err != nil || f <= 0 {
			return 0
		}
		if m, err := strconv.ParseFloat(strings.TrimSpace(max), 64); err == nil && m > 0 && m != 10 {
			f = f * 10 / m
		}
		return min(f, 10)
	}
	for _, r := range d.Ratings {
		if r.Default == "true" {
			if f := parse(r.Value, r.Max); f > 0 {
				return f
			}
		}
	}
	for _, r := range d.Ratings {
		if f := parse(r.Value, r.Max); f > 0 {
			return f
		}
	}
	return parse(d.Rating, "")
}

func (d *nfoDoc) runtime() int {
	s := strings.TrimSpace(d.Runtime)
	s = strings.TrimSuffix(strings.TrimSuffix(s, "min"), "分钟")
	return atoi(strings.TrimSpace(s))
}

func cleanList(in []string) []string {
	var out []string
	for _, s := range in {
		for _, p := range strings.Split(s, " / ") {
			if p = strings.TrimSpace(p); p != "" && !containsFold(out, p) {
				out = append(out, p)
			}
		}
	}
	return out
}

func containsFold(list []string, s string) bool {
	for _, x := range list {
		if strings.EqualFold(x, s) {
			return true
		}
	}
	return false
}

// overlay copies what the NFO says onto m (an NFO wins over online
// sources). photo finds an actor's picture next to the film; the ones the
// NFO links to are downloaded only when online.
func (d *nfoDoc) overlay(sc *Scraper, ctx context.Context, m *Meta, photo func(name string) string, online bool) {
	if t := d.title(); t != "" {
		m.Title = t
	}
	if t := strings.TrimSpace(d.OriginalTitle); t != "" {
		m.OriginalTitle = t
	}
	if y := d.year(); y > 0 {
		m.Year = y
	}
	if rd := d.releaseDate(); rd != "" {
		m.ReleaseDate = rd
	}
	if p := firstNonEmpty(strings.TrimSpace(d.Plot), strings.TrimSpace(d.Outline)); p != "" {
		m.Overview = p
	}
	if t := strings.TrimSpace(d.Tagline); t != "" {
		m.Tagline = t
	}
	if g := cleanList(d.Genre); len(g) > 0 {
		m.Genres = g
	}
	if tg := cleanList(d.Tag); len(tg) > 0 {
		m.Tags = tg
	}
	if s := cleanList(d.Studio); len(s) > 0 {
		m.Studios = s
	}
	if s := cleanList(d.Director); len(s) > 0 {
		m.Directors = s
	}
	if s := cleanList(d.Credits); len(s) > 0 {
		m.Writers = s
	}
	if s := strings.TrimSpace(d.MPAA); s != "" {
		m.OfficialRating = s
	}
	if r := d.rating(); r > 0 {
		m.Rating = r
	}
	if r := d.runtime(); r > 0 {
		m.RuntimeMin = r
	}
	if len(d.Actor) > 0 {
		known := map[string]string{} // the online source's pictures
		for _, p := range m.Cast {
			known[p.Name] = p.Profile
		}
		var cast []Person
		var tasks []imgTask
		for i, a := range d.Actor {
			if i >= maxCast {
				break
			}
			name := strings.TrimSpace(a.Name)
			if name == "" {
				continue
			}
			cast = append(cast, Person{Name: name, Role: strings.TrimSpace(a.Role), Profile: known[name]})
			if len(cast) > castPhotos {
				continue
			}
			j := len(cast) - 1
			if p := photo(name); p != "" {
				cast[j].Profile = p
			} else if th := strings.TrimSpace(a.Thumb); online && cast[j].Profile == "" && isHTTP(th) {
				tasks = append(tasks, urlTask(th, "nfop", func(n string) { cast[j].Profile = n }))
			}
		}
		if len(tasks) > 0 {
			fetchImages(ctx, sc.hc, sc.store, tasks)
		}
		if len(cast) > 0 {
			m.Cast = cast
		}
	}
}

// remoteArt is the artwork an NFO links to (used when nothing local exists).
func (d *nfoDoc) remoteArt() (poster, backdrop, logo string) {
	for _, t := range d.Thumb {
		v := strings.TrimSpace(t.Value)
		if !isHTTP(v) || t.Season != "" {
			continue
		}
		switch strings.ToLower(t.Aspect) {
		case "poster", "":
			if poster == "" {
				poster = v
			}
		case "clearlogo", "logo":
			if logo == "" {
				logo = v
			}
		case "landscape", "fanart":
			if backdrop == "" {
				backdrop = v
			}
		}
	}
	for _, t := range d.Fanart {
		if v := strings.TrimSpace(t.Value); isHTTP(v) && backdrop == "" {
			backdrop = v
		}
	}
	return
}

func isHTTP(s string) bool {
	return strings.HasPrefix(s, "http://") || strings.HasPrefix(s, "https://")
}

/* ---------- What lies next to a file ---------- */

// localInfo is what a file's folders hold: NFOs and artwork (cached image names).
type localInfo struct {
	movie, episode, show          *nfoDoc
	poster, backdrop, logo, still string
	// photo finds an actor's picture in the .actors folder of the film or
	// the show (tinyMediaManager, Kodi); "" if there is none.
	photo func(name string) string
	// chosen is what the file's own NFO of ours, left out by besideUse.rematch,
	// says the user chose (its hand is set), nil if nothing.
	chosen *ownMark
}

// besideUse says what of the app's own files next to a film counts.
type besideUse struct {
	// rematch: none of it, the file is matched anew.
	rematch bool
	// offline: the show's NFO of ours will do for an episode without one.
	// Otherwise such an episode is matched as if there were none, which gets
	// it its title and picture.
	offline bool
}

func (li *localInfo) hasArt() bool {
	return li.poster != "" || li.backdrop != "" || li.logo != "" || li.still != ""
}

func (li *localInfo) empty() bool {
	return li.movie == nil && li.episode == nil && li.show == nil && !li.hasArt()
}

var imageExts = []string{".jpg", ".jpeg", ".png", ".webp"}

// posterNames are the names of a film folder's own poster.
var posterNames = []string{"poster", "folder", "cover", "movie"}

type names map[string]DirEntry // normalized lower-case name -> entry

// normName folds case and composes Unicode (macOS stores decomposed NFD
// file names while NFOs and other platforms use NFC).
func normName(s string) string { return strings.ToLower(norm.NFC.String(s)) }

func indexNames(es []DirEntry) names {
	n := names{}
	for _, e := range es {
		n[normName(e.Name)] = e
	}
	return n
}

// file returns the real name of the first file among cands, "" if none.
func (n names) file(cands ...string) string {
	for _, c := range cands {
		if e, ok := n[normName(c)]; ok && !e.Dir {
			return e.Name
		}
	}
	return ""
}

// image returns the first stem with an image extension.
func (n names) image(stems ...string) string {
	for _, s := range stems {
		for _, ext := range imageExts {
			if f := n.file(s + ext); f != "" {
				return f
			}
		}
	}
	return ""
}

// videos counts the films and episodes: trailers and other extras kept
// next to a film ("<name>-trailer.mp4") don't make it a folder of many.
func (n names) videos() int { return len(n.films()) }

func (n names) films() []string {
	var out []string
	for _, e := range n {
		if !e.Dir && isVideoName(e.Name) && !isExtra(e.Name) {
			out = append(out, e.Name)
		}
	}
	return out
}

var reExtra = regexp.MustCompile(`(?i)(?:^|[-._ ])(?:trailer|sample|teaser)\d?$|-(?:behindthescenes|deleted|deletedscene|featurette|interview|scene|short|clip|extra|other)\d?$|(?:^|[-._ (\[【（])(?:先导|正式|终极|定档)?预告片?\d{0,2}[)\]】）]?$|预告片\d{0,2}$`)

var (
	rePartSuffix    = regexp.MustCompile(`(?i)[-._ ]+((?:cd|disc|disk|dvd|part|pt)\s*(?:([0-9]{1,2})|([a-d])))$`)
	reVersionSuffix = regexp.MustCompile(`(?i)\s+-\s+(original(?:[-._ ]?\d+)?|4k|2160p|1080p|720p|uhd|remux|uncensored|leaked|uc|chs|cht|sub|cut\d*)$`)
	reDashPart      = regexp.MustCompile(`(?i)^(.+?)[-_]([1-9]|[a-d])$`)
)

// ParseDiscPart strictly parses explicit multi-disc/part movie suffixes
// (e.g. "SAMPLEFILM-900-CD1" -> "SAMPLEFILM-900", "CD1", 1, true; "Film-CD10" -> "Film", "CD10", 10, true).
// Multi-resolution/version labels ("- 4K", "- 1080p", "- Original-2") and ordinary
// numbered titles ("Dune 2", "Kill Bill 1") return ok=false so they are never
// erroneously merged into a sequential disc stack.
func ParseDiscPart(base string) (stem, label string, order int, ok bool) {
	m := rePartSuffix.FindStringSubmatchIndex(base)
	if m == nil || m[0] <= 0 {
		return base, "", 0, false
	}
	stem = strings.TrimSpace(base[:m[0]])
	if stem == "" {
		return base, "", 0, false
	}
	rawTag := strings.ToUpper(strings.ReplaceAll(base[m[2]:m[3]], " ", ""))
	if m[4] >= 0 {
		n, err := strconv.Atoi(base[m[4]:m[5]])
		if err != nil || n <= 0 {
			return base, "", 0, false
		}
		prefix := rawTag[:len(rawTag)-(m[5]-m[4])]
		return stem, prefix + strconv.Itoa(n), n, true
	}
	if m[6] >= 0 {
		ch := strings.ToUpper(base[m[6]:m[7]])
		if len(ch) == 1 && ch[0] >= 'A' && ch[0] <= 'D' {
			return stem, rawTag, int(ch[0]-'A') + 1, true
		}
	}
	return base, "", 0, false
}

// StripPartSuffix splits a multi-part or multi-version movie base name into its
// shared film stem and part/version label (e.g. "SAMPLEFILM-900-CD2" -> "SAMPLEFILM-900", "CD2";
// "DEMO-401 - Original-2" -> "DEMO-401", "Original-2").
func StripPartSuffix(base string) (stem, part string) {
	if s, lbl, _, ok := ParseDiscPart(base); ok {
		return s, lbl
	}
	if m := reVersionSuffix.FindStringSubmatchIndex(base); m != nil && m[0] > 0 {
		return strings.TrimSpace(base[:m[0]]), strings.TrimSpace(base[m[2]:m[3]])
	}
	return base, ""
}

// loosePartStem also strips trailing -1/-2/-A/-B when checking multi-part movie siblings.
func loosePartStem(base string) (stem, part string) {
	if s, p := StripPartSuffix(base); p != "" {
		return s, p
	}
	if m := reDashPart.FindStringSubmatch(base); m != nil && len(strings.TrimSpace(m[1])) >= 3 {
		return strings.TrimSpace(m[1]), strings.ToUpper(m[2])
	}
	return base, ""
}

// sameFilmDir reports whether all non-extra videos in n belong to one movie
// (a single file, multi-part CD1/CD2/Part1 files, or multi-version files of
// the same film in its own folder).
func sameFilmDir(n names, dirName string) bool {
	films := n.films()
	if len(films) <= 1 {
		return true
	}
	firstStem := ""
	allSame := true
	for _, f := range films {
		b := f
		if isVideoName(b) {
			b = b[:strings.LastIndexByte(b, '.')]
		}
		stem, _ := loosePartStem(b)
		key := strings.ToLower(stem)
		if firstStem == "" {
			firstStem = key
		} else if key != firstStem {
			allSame = false
			break
		}
	}
	if allSame && firstStem != "" {
		return true
	}
	if dirName != "" {
		dl := strings.ToLower(strings.TrimSpace(dirName))
		if n.file("movie.nfo", dirName+".nfo", dirName+"-cd1.nfo", dirName+"-part1.nfo") != "" {
			matched := 0
			for _, f := range films {
				if strings.HasPrefix(strings.ToLower(f), dl) {
					matched++
				}
			}
			if matched == len(films) {
				return true
			}
		}
	}
	return false
}

// isExtra reports whether a video is named as a film's trailer, sample or
// other extra, the way Kodi and tinyMediaManager do.
func isExtra(name string) bool {
	if i := strings.LastIndexByte(name, '.'); i > 0 {
		name = name[:i]
	}
	return reExtra.MatchString(name)
}

// actorPhotos looks actors up in the .actors folders of dirs. Their files
// are named after the actor with blanks as underscores ("Tom_Hanks.jpg").
func (sc *Scraper) actorPhotos(dirs []Folder, listings []names, since time.Time) func(string) string {
	type at struct {
		dir  Folder
		file string
	}
	var idx map[string]at // read when the first actor is asked for
	return func(name string) string {
		if idx == nil {
			idx = map[string]at{}
			for i, d := range dirs {
				e, ok := listings[i][".actors"]
				if !ok || !e.Dir {
					continue
				}
				sub := d.Sub(e.Name)
				es, err := sc.list(sub, since)
				if err != nil {
					continue
				}
				for _, e := range es {
					ext := strings.ToLower(path.Ext(e.Name))
					if e.Dir || !slices.Contains(imageExts, ext) {
						continue
					}
					k := actorKey(e.Name[:len(e.Name)-len(ext)])
					if _, dup := idx[k]; !dup && k != "" {
						idx[k] = at{sub, e.Name}
					}
				}
			}
		}
		if a, ok := idx[actorKey(name)]; ok {
			return sc.copyArt(a.dir, a.file, "actor", since)
		}
		return ""
	}
}

// actorKey is a name's letters and digits, for comparing with file names
// (which can't hold every character of a name). Composing first keeps NFD
// file names on macOS matching NFC names in NFOs.
func actorKey(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsLetter(r) || unicode.IsDigit(r) || unicode.Is(unicode.Mn, r) {
			return unicode.ToLower(r)
		}
		return -1
	}, norm.NFC.String(s))
}

// discFolder: a Blu-ray disc on a share is named like a file. It is the
// folder itself, as on this PC, unless what belongs to it lies beside it.
func (sc *Scraper) discFolder(dir Folder, file string, n names, since time.Time) (Folder, names, bool) {
	e, ok := n[normName(file)]
	if file == "" || !ok || !e.Dir || n.file(file+".nfo") != "" || n.image(file+"-poster", file+"-cover") != "" {
		return nil, nil, false
	}
	sub := dir.Sub(e.Name)
	es, err := sc.list(sub, since)
	if err != nil {
		return nil, nil, false
	}
	return sub, indexNames(es), true
}

// showFolder is where the tvshow.nfo of a season folder's show lies.
func showFolder(dir Folder) (Folder, bool) {
	if _, in := seasonDir(dir.Name()); !in {
		if n, title, ok := SeasonFolder(dir.Name()); !ok || n != 0 || title != "" {
			return nil, false
		}
	}
	p := dir.Parent()
	return p, p != nil
}

// local reads the NFOs and artwork around key's file. since: listings
// older than this are read again.
func (sc *Scraper) local(key string, g Guess, since time.Time, use besideUse) localInfo {
	li := localInfo{photo: func(string) string { return "" }}
	if sc.Locate == nil {
		return li
	}
	dir, file, ok := sc.Locate(key)
	if !ok || dir == nil {
		return li
	}
	es, err := sc.list(dir, since)
	if err != nil {
		return li
	}
	n := indexNames(es)
	if d, dn, ok := sc.discFolder(dir, file, n, since); ok {
		dir, n, file = d, dn, ""
	}
	use.rematch = use.rematch || sc.unwanted(key)
	// leaveOut takes an NFO of ours and the pictures it lists out of the
	// folder's names.
	leaveOut := func(f Folder, n names, d *nfoDoc, base string) {
		for kind, a := range d.own.art {
			name := n.file(artFile(base, kind, a.ext))
			if name == "" {
				continue
			}
			if b, err := f.Read(name); err == nil && shaOf(b) == a.sha {
				delete(n, normName(name))
			}
		}
	}
	readNFO := func(f Folder, name string) *nfoDoc {
		if name == "" {
			return nil
		}
		b, err := f.Read(name)
		if err != nil || len(b) > maxNFOSize {
			return nil
		}
		return parseNFO(b)
	}
	// readOwn is readNFO for the file's own.
	readOwn := func(name, base string) *nfoDoc {
		d := readNFO(dir, name)
		if d == nil || d.own == nil || !use.rematch && !d.own.cut {
			return d
		}
		leaveOut(dir, n, d, base)
		if d.own.hand != "" && !d.own.cut {
			li.chosen = d.own
		}
		return nil
	}

	base := ""
	if file != "" {
		base = file
		if isVideoName(file) {
			base = file[:strings.LastIndexByte(file, '.')]
		}
	}
	single := file == "" || (!isExtra(file) && sameFilmDir(n, dir.Name()))
	var own *nfoDoc
	if base != "" {
		own = readOwn(n.file(base+".nfo"), base+"-")
		if own == nil {
			if stem, part := loosePartStem(base); part != "" {
				own = readOwn(n.file(
					stem+".nfo",
					stem+"-cd1.nfo", stem+".cd1.nfo", stem+"_cd1.nfo", stem+" cd1.nfo",
					stem+"-part1.nfo", stem+"-pt1.nfo", stem+"-disc1.nfo", stem+"-disk1.nfo",
					stem+"-1.nfo", stem+"_1.nfo", stem+"-a.nfo", stem+"_a.nfo",
				), stem+"-")
			}
		}
	}
	if own == nil && single {
		dn := dir.Name()
		own = readOwn(n.file("movie.nfo", dn+".nfo", dn+"-cd1.nfo", dn+"-part1.nfo"), "")
	}
	if own != nil {
		switch own.root() {
		case "episodedetails":
			li.episode = own
		case "tvshow":
			li.show = own
		default:
			li.movie = own
		}
	}

	// The show folder: this one (tvshow.nfo), or the parent of a season folder.
	var showDir Folder
	var showNames names
	// readShow is readNFO for the show's.
	readShow := func(f Folder, n names, name string) *nfoDoc {
		d := readNFO(f, name)
		if d == nil || d.own == nil {
			return d
		}
		if !use.rematch && !d.own.cut && (li.episode != nil || use.offline && g.Episode > 0) {
			return d
		}
		leaveOut(f, n, d, "")
		return nil
	}
	up, inSeason := showFolder(dir)
	if f := n.file("tvshow.nfo"); f != "" {
		showDir, showNames = dir, n
		if li.show == nil {
			li.show = readShow(dir, n, f)
		}
	} else if inSeason {
		p := up
		if pes, err := sc.list(p, since); err == nil {
			pn := indexNames(pes)
			showDir, showNames = p, pn
			if li.show == nil {
				li.show = readShow(p, pn, pn.file("tvshow.nfo"))
			}
		}
	}

	if showDir != nil && showDir.ID() != dir.ID() {
		li.photo = sc.actorPhotos([]Folder{dir, showDir}, []names{n, showNames}, since)
	} else {
		li.photo = sc.actorPhotos([]Folder{dir}, []names{n}, since)
	}

	// Artwork.
	var poster, backdrop, logo, still string
	var posterAt, backdropAt, logoAt, stillAt Folder
	pick := func(at Folder, name string, slot *string, slotAt *Folder) {
		if *slot == "" && name != "" {
			*slot, *slotAt = name, at
		}
	}
	if base != "" {
		pick(dir, n.image(base+"-poster", base+"-cover"), &poster, &posterAt)
		pick(dir, n.image(base+"-fanart", base+"-backdrop", base+"-landscape"), &backdrop, &backdropAt)
		pick(dir, n.file(base+"-clearlogo.png", base+"-logo.png"), &logo, &logoAt)
		pick(dir, n.image(base+"-thumb", base), &still, &stillAt)
	}
	season := g.Season
	if li.episode != nil {
		if s := strings.TrimSpace(li.episode.Season); s == "0" || atoi(s) > 0 {
			season = atoi(s)
		}
	}
	if showDir != nil {
		if season > 0 {
			sn := strconv.Itoa(season)
			if season < 10 {
				sn = "0" + sn
			}
			pick(showDir, showNames.image("season"+sn+"-poster"), &poster, &posterAt)
		}
		if inSeason && showDir.ID() != dir.ID() {
			pick(dir, n.image("poster", "folder", "cover"), &poster, &posterAt) // the season's own
		}
		pick(showDir, showNames.image("poster", "folder", "cover"), &poster, &posterAt)
		pick(showDir, showNames.image("fanart", "backdrop", "background", "landscape"), &backdrop, &backdropAt)
		pick(showDir, showNames.file("clearlogo.png", "logo.png"), &logo, &logoAt)
	} else if single {
		pick(dir, n.image(posterNames...), &poster, &posterAt)
		pick(dir, n.image("fanart", "backdrop", "background", "landscape"), &backdrop, &backdropAt)
		pick(dir, n.file("clearlogo.png", "logo.png"), &logo, &logoAt)
	}
	if still != "" && li.episode == nil && g.Episode == 0 {
		// "<name>.jpg" next to a film is its poster, not an episode still.
		pick(stillAt, still, &poster, &posterAt)
		still = ""
	}
	li.poster = sc.copyArt(posterAt, poster, "poster", since)
	li.backdrop = sc.copyArt(backdropAt, backdrop, "fanart", since)
	li.logo = sc.copyArt(logoAt, logo, "logo", since)
	li.still = sc.copyArt(stillAt, still, "thumb", since)
	return li
}

// copyArt copies a local picture into the image cache and returns its
// cache name ("" on failure). A cached copy is reused unless since is set
// (re-scraping), when it is read again.
func (sc *Scraper) copyArt(f Folder, name, tag string, since time.Time) string {
	if f == nil || name == "" {
		return ""
	}
	cache := artName(f, name, tag)
	if fi, err := os.Stat(sc.store.ImagePath(cache)); err == nil && fi.Size() > 0 && (since.IsZero() || fi.ModTime().After(since)) {
		return cache // cached, or copied already during this re-scrape (a show's poster for each episode)
	}
	b, err := f.Read(name)
	if err != nil || len(b) == 0 || len(b) > maxArtSize || sc.store.writeImage(cache, b) != nil {
		return ""
	}
	return cache
}

// artName is the cache name of a local picture.
func artName(f Folder, name, tag string) string {
	h := sha1.Sum([]byte(f.ID() + "/" + name))
	ext := strings.ToLower(path.Ext(name))
	if ext == ".jpeg" {
		ext = ".jpg"
	}
	return hex.EncodeToString(h[:10]) + "_loc" + tag + ext
}

// applyArt lays local artwork over m.
func (li *localInfo) applyArt(m *Meta) {
	if li.poster != "" {
		m.Poster = li.poster
	}
	if li.backdrop != "" {
		m.Backdrop = li.backdrop
	}
	if li.logo != "" {
		m.Logo = li.logo
	}
	if li.still != "" && m.Kind == "tv" && m.Episode > 0 {
		m.Still = li.still
	}
	if li.hasArt() {
		m.Local = true
	}
}

// fromNFO builds a file's metadata from its NFOs. An NFO that names the
// film or show is enough by itself: nothing is asked online unless
// Config.NFOOnline wants the gaps filled (from TMDB by the NFO's id, and
// the pictures it links to). One with only an id is looked up by it.
// localOnly keeps off the network in any case. ok is false when the NFOs
// don't name the film or show.
func (sc *Scraper) fromNFO(ctx context.Context, li *localInfo, g Guess, localOnly bool) (Meta, bool) {
	return sc.fromNFOWith(ctx, sc.config(), li, g, localOnly)
}

func (sc *Scraper) fromNFOWith(ctx context.Context, c Config, li *localInfo, g Guess, localOnly bool) (Meta, bool) {
	main, kind := li.movie, "movie"
	if main == nil {
		main, kind = li.show, "tv"
	}
	if main == nil && li.episode == nil {
		return Meta{}, false
	}
	season, episode := g.Season, g.Episode
	seasonSet := g.SeasonSet
	if li.episode != nil {
		if s := atoi(strings.TrimSpace(li.episode.Season)); s > 0 || strings.TrimSpace(li.episode.Season) == "0" {
			season = s
			seasonSet = true
		}
		if e := atoi(strings.TrimSpace(li.episode.Episode)); e > 0 {
			episode = e
		}
		kind = "tv"
	}

	showTitle := ""
	if main != nil {
		showTitle = main.title()
	}
	if showTitle == "" && li.episode != nil {
		showTitle = strings.TrimSpace(li.episode.ShowTitle)
	}
	mark := li.mark()
	if mark != nil && li.episode != nil && !mark.of(li.show) {
		// An episode of ours without its show's NFO, or beside that of another
		// entry (Bangumi has one for each season): it names its own.
		if !localOnly && mark.id > 0 {
			m, err := sc.fetchMarked(ctx, mark, season, episode)
			switch {
			case err == nil:
				li.overlayEpisode(&m)
				if t := strings.TrimSpace(li.episode.ShowTitle); t != "" && mark.hand == handOwn {
					m.Title = t
				}
				m.Own, m.Adult = true, m.Adult || mark.adult
				return m, true
			case !errors.Is(err, errNotFound) && !errors.Is(err, errNoEntry):
				return Meta{}, false // matched by name, or again later
			}
		}
		main, showTitle = nil, strings.TrimSpace(li.episode.ShowTitle)
	}
	online := !localOnly && (showTitle == "" || c.NFOOnline)
	var m Meta
	fetched := false
	if main != nil && online {
		if main.own != nil && main.own.id > 0 {
			var err error
			m, err = sc.fetchMarked(ctx, main.own, season, episode)
			fetched = err == nil
		} else {
			m, fetched = sc.byNFOIDsWith(ctx, c, main, kind, season, episode)
		}
	}
	if !fetched && showTitle == "" {
		return Meta{}, false // only ids we can't use: match by name instead
	}
	if main != nil {
		main.overlay(sc, ctx, &m, li.photo, online)
	} else {
		m.Title = showTitle
	}
	if !fetched {
		// The NFO's TMDB id says which film or show it is (0 if it has none).
		m.Source, m.ID = "nfo", 0
		if main != nil {
			m.ID = atoi(main.id("tmdb"))
		}
		if main != nil && online {
			p, b, l := main.remoteArt()
			fetchImages(ctx, sc.hc, sc.store, []imgTask{
				urlTask(p, "nfo", func(n string) { m.Poster = n }),
				urlTask(b, "nfof", func(n string) { m.Backdrop = n }),
				urlTask(l, "nfol", func(n string) { m.Logo = n }),
			})
		}
	}
	m.Kind = kind
	if kind == "tv" {
		m.Season, m.Episode = season, episode
		m.SeasonZero = season == 0 && seasonSet
		li.overlayEpisode(&m)
	}
	if mark == nil && li.movie == nil && li.show != nil {
		mark = li.show.own // the show's alone (besideUse.offline)
	}
	if mark != nil {
		m.Own, m.Adult = true, m.Adult || mark.adult
		if !fetched {
			mark.name(sc, &m)
		}
		if mark.hand == handOwn && li.movie == nil && li.episode != nil {
			m.Title = firstNonEmpty(strings.TrimSpace(li.episode.ShowTitle), m.Title)
		}
	}
	m.Local = true
	m.FetchedAt = sc.nowMs()
	return m, true
}

// overlayEpisode copies an episode NFO's title and plot onto m.
func (li *localInfo) overlayEpisode(m *Meta) {
	e := li.episode
	if e == nil {
		return
	}
	if t := e.title(); t != "" {
		m.EpisodeTitle = t
	}
	if p := firstNonEmpty(strings.TrimSpace(e.Plot), strings.TrimSpace(e.Outline)); p != "" {
		m.EpisodeOverview = p
	}
	if r := e.runtime(); r > 0 {
		m.RuntimeMin = r
	}
	m.Local = true
}

// byNFOIDs fetches a film or show by the NFO's TMDB id, or its IMDb or
// TheTVDB id looked up on TMDB. Needs a TMDB key.
func (sc *Scraper) byNFOIDs(ctx context.Context, d *nfoDoc, kind string, season, episode int) (Meta, bool) {
	return sc.byNFOIDsWith(ctx, sc.config(), d, kind, season, episode)
}

func (sc *Scraper) byNFOIDsWith(ctx context.Context, c Config, d *nfoDoc, kind string, season, episode int) (Meta, bool) {
	p, err := sc.provider(c, "tmdb")
	if err != nil {
		return Meta{}, false
	}
	t := p.(*tmdb)
	id := atoi(d.id("tmdb"))
	if d.linkKind != "" && d.id("tmdb") == d.linkTMDB {
		kind = d.linkKind
	}
	if id <= 0 {
		for _, src := range []string{"imdb", "tvdb"} {
			if x := d.id(src); x != "" {
				if k, n := t.find(ctx, x, src+"_id"); n > 0 {
					kind, id = k, n
					break
				}
			}
		}
	}
	if id <= 0 {
		return Meta{}, false
	}
	m, err := sc.fetch(ctx, p, kind, id, season, episode)
	if err != nil {
		return Meta{}, false
	}
	return m, true
}

// find looks an outside id (IMDb, TheTVDB) up on TMDB.
func (c *tmdb) find(ctx context.Context, id, source string) (kind string, tmdbID int) {
	q := url.Values{}
	q.Set("external_source", source)
	var body struct {
		Movie []struct {
			ID int `json:"id"`
		} `json:"movie_results"`
		TV []struct {
			ID int `json:"id"`
		} `json:"tv_results"`
	}
	if c.get(ctx, "/find/"+url.PathEscape(id), q, &body) != nil {
		return "", 0
	}
	switch {
	case len(body.Movie) > 0:
		return "movie", body.Movie[0].ID
	case len(body.TV) > 0:
		return "tv", body.TV[0].ID
	}
	return "", 0
}
