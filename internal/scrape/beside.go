package scrape

import (
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/xml"
	"errors"
	"fmt"
	"io/fs"
	"net/http"
	"os"
	"path"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
)

// What was scraped, written next to the films as Kodi, Emby and Jellyfin
// read it (and nfo.go):
//
//	film     <file>.nfo, <file>-poster.jpg, <file>-fanart.jpg, <file>-clearlogo.png
//	disc     movie.nfo, poster.jpg, fanart.jpg, clearlogo.png in the disc's own folder
//	show     tvshow.nfo, poster.jpg, fanart.jpg, clearlogo.png in its folder
//	episode  <file>.nfo, <file>-thumb.jpg
//
// Films always go by their file's name, so a folder may hold any number.
//
// A comment at the top of each NFO marks it as the app's: it holds a
// checksum of the whole file and one of each picture written with it. What
// doesn't match its checksum isn't the app's any more, and neither that nor
// a file without the mark is ever changed or deleted.

// BesideFolder is a Folder that files can be written to.
type BesideFolder interface {
	Folder
	// Put writes a file whole or not at all. Without replace one that is
	// there stays: fs.ErrExist.
	Put(name string, data []byte, replace bool) error
	// Remove deletes a file; one that is gone is no error.
	Remove(name string) error
}

// BesideOp is what WriteBeside does for a file.
type BesideOp int

const (
	// BesideFill writes what isn't there yet.
	BesideFill BesideOp = iota
	// BesideWrite also brings the app's own files up to the match.
	BesideWrite
	// BesideDrop deletes the app's own files of one that has no match any more.
	BesideDrop
)

/* ---------- The mark ---------- */

const (
	handPick = "pick" // the match was chosen by hand
	handOwn  = "own"  // the user's own data
)

// ownMark is what the app notes about a file it wrote.
type ownMark struct {
	source string // the entry: its source and ID, "" and 0 if it has none
	id     int
	ref    string // an OwnSource's own ID for it
	kind   string // "movie" or "tv"
	hand   string
	adult  bool
	art    map[string]ownArt // by kind
	cut    bool              // the file breaks off in the middle
}

type ownArt struct{ ext, sha string }

// The pictures, by the names they have in every player.
const (
	artPoster = "poster"
	artFanart = "fanart"
	artLogo   = "clearlogo"
	artThumb  = "thumb"
)

var artKinds = []string{artPoster, artFanart, artLogo, artThumb}

// artTag is what the cached copy of a local picture is called (copyArt).
var artTag = map[string]string{artPoster: "poster", artFanart: "fanart", artLogo: "logo", artThumb: "thumb"}

// artFile is a picture's file name; base is "" or "<file>-".
func artFile(base, kind, ext string) string { return base + kind + "." + ext }

func shaOf(b []byte) string {
	h := sha1.Sum(b)
	return hex.EncodeToString(h[:])
}

const nfoHead = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>` + "\n"

var reMark = regexp.MustCompile(`^<!-- MyPlayerGO 1 ((?:[a-z]+=[A-Za-z0-9/]+ )*)sum=([0-9a-f]{40}) -->\n`)

// seal puts the mark before an NFO's body.
func (k ownMark) seal(body string) []byte {
	var f strings.Builder
	if k.source != "" && k.id > 0 {
		fmt.Fprintf(&f, "entry=%s/%d ", k.source, k.id)
	}
	if k.hand != "" {
		f.WriteString("hand=" + k.hand + " ")
	}
	if k.adult {
		f.WriteString("adult=1 ")
	}
	for _, kind := range artKinds {
		if a, ok := k.art[kind]; ok {
			f.WriteString(kind + "=" + a.ext + "/" + a.sha + " ")
		}
	}
	return []byte(nfoHead + "<!-- MyPlayerGO 1 " + f.String() + "sum=" + shaOf([]byte(f.String()+body)) + " -->\n" + body)
}

var reClosed = regexp.MustCompile(`</(?:movie|tvshow|episodedetails)>`)

// readMark reads the mark of an NFO; nil when it has none or was changed.
func readMark(b []byte) *ownMark {
	rest, ok := strings.CutPrefix(string(b), nfoHead)
	if !ok {
		return nil
	}
	m := reMark.FindStringSubmatch(rest)
	if m == nil {
		return nil
	}
	body := rest[len(m[0]):]
	k := &ownMark{art: map[string]ownArt{}, kind: "tv"}
	if shaOf([]byte(m[1]+body)) != m[2] {
		if reClosed.MatchString(body) {
			return nil // changed since
		}
		k.cut = true
	}
	if strings.HasPrefix(body, "<movie") {
		k.kind = "movie"
	}
	for _, f := range strings.Fields(m[1]) {
		name, v, _ := strings.Cut(f, "=")
		a, c, _ := strings.Cut(v, "/")
		switch {
		case name == "entry":
			k.source, k.id = a, atoi(c)
		case name == "hand":
			k.hand = v
		case name == "adult":
			k.adult = v == "1"
		case slices.Contains(artKinds, name):
			k.art[name] = ownArt{a, c}
		}
	}
	if ValidOwnID(k.source) {
		// Its text ID stands in the file as other players keep IDs.
		var d nfoDoc
		if xml.Unmarshal([]byte(body), &d) == nil {
			k.ref = d.id(k.source)
		}
		if refID(k.ref) != k.id {
			k.ref = ""
		}
	}
	return k
}

func (k *ownMark) same(o *ownMark) bool { return k.source == o.source && k.id == o.id }

// mark is the one of the file's own NFO, nil if that isn't the app's.
func (li *localInfo) mark() *ownMark {
	switch {
	case li.movie != nil:
		return li.movie.own
	case li.episode != nil:
		return li.episode.own
	}
	return nil
}

// of says whether an episode's mark goes with a show's NFO.
func (k *ownMark) of(show *nfoDoc) bool {
	switch {
	case show == nil:
		return false
	case show.own != nil:
		return k.id == 0 || k.same(show.own)
	}
	id := show.id("tmdb") // someone else's: the show it names, if it can be told
	return id == "" || k.source != "tmdb" || atoi(id) == k.id
}

var errNoEntry = errors.New("no such entry here")

// fetchMarked fetches the entry a mark names; errNoEntry when its source
// can't be asked on this computer.
func (sc *Scraper) fetchMarked(ctx context.Context, k *ownMark, season, episode int) (Meta, error) {
	if k.id <= 0 || ValidOwnID(k.source) && (!sc.HasOwn(k.source) || sc.Remember(k.source, k.id, k.ref) != nil) {
		return Meta{}, errNoEntry
	}
	p, err := sc.provider(sc.config(), k.source)
	if err != nil {
		return Meta{}, errNoEntry
	}
	return sc.fetch(ctx, p, k.kind, k.id, season, episode)
}

// name gives m the entry the mark names.
func (k *ownMark) name(sc *Scraper, m *Meta) {
	switch {
	case k.id <= 0:
		m.Source = "nfo"
	case !ValidOwnID(k.source):
		m.Source, m.ID = k.source, k.id
	case sc.Remember(k.source, k.id, k.ref) == nil && sc.HasOwn(k.source):
		m.Source, m.ID, m.Ref = k.source, k.id, k.ref
	default:
		m.Source, m.ID = "nfo", 0
	}
}

// keepChosen matches a file again whose NFO, written here or on another
// computer, says that the user chose the match: it is refreshed from the same
// entry, and the user's own data stays. ok is false when it can't be.
func (sc *Scraper) keepChosen(ctx context.Context, key string, g Guess, li localInfo, since time.Time) (m Meta, ok bool, err error) {
	full := sc.local(key, g, since, besideUse{})
	if full.mark() == nil {
		return Meta{}, false, nil
	}
	if li.chosen.hand == handOwn {
		if m, ok = sc.fromNFO(ctx, &full, g, true); ok {
			full.applyArt(&m)
		}
		return m, ok, nil
	}
	season, episode := 0, 0
	if e := full.episode; e != nil {
		season, episode = atoi(e.Season), atoi(e.Episode)
	}
	m, err = sc.fetchMarked(ctx, li.chosen, season, episode)
	if errors.Is(err, errNoEntry) || errors.Is(err, errNotFound) {
		return Meta{}, false, nil
	}
	if err != nil {
		return Meta{}, false, err
	}
	li.applyArt(&m)
	m.Own = true
	return m, true, nil
}

// Discard has the app's own files next to key count no more, until they are
// written again: the user took its match away.
func (sc *Scraper) Discard(key string) {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	sc.discarded[key] = true
}

func (sc *Scraper) unwanted(key string) bool {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	return sc.discarded[key]
}

func (sc *Scraper) wanted(key string) {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	delete(sc.discarded, key)
}

/* ---------- The files' contents ---------- */

// nfoXML writes an NFO's tags, each on a line of its own.
type nfoXML struct {
	strings.Builder
	indent string
}

func (b *nfoXML) open(name string) {
	b.WriteString(b.indent + "<" + name + ">\n")
	b.indent += "  "
}

func (b *nfoXML) end(name string) {
	b.indent = b.indent[2:]
	b.WriteString(b.indent + "</" + name + ">\n")
}

// tag writes a value, unless it is empty; name may carry attributes.
func (b *nfoXML) tag(name, v string) {
	v = strings.TrimSpace(strings.Map(func(r rune) rune {
		if r < 0x20 && r != '\n' && r != '\t' || r == 0x7f {
			return -1 // XML can't hold it
		}
		return r
	}, v))
	if v == "" {
		return
	}
	bare, _, _ := strings.Cut(name, " ")
	b.WriteString(b.indent + "<" + name + ">")
	_ = xml.EscapeText(b, []byte(v))
	b.WriteString("</" + bare + ">\n")
}

func (b *nfoXML) num(name string, n int) {
	if n > 0 {
		b.tag(name, strconv.Itoa(n))
	}
}

// ids are the entry's IDs, under the names other players know them by.
func (b *nfoXML) ids(m Meta) {
	if m.ID <= 0 || m.Source == "custom" {
		return
	}
	id := strconv.Itoa(m.ID)
	if ValidOwnID(m.Source) {
		id = m.Ref
	}
	b.tag(`uniqueid type="`+m.Source+`" default="true"`, id)
	if m.Source == "tmdb" {
		b.tag("tmdbid", id)
		if m.Kind == "tv" {
			b.tag("episodeguide", `{"tmdb":"`+id+`"}`) // where Kodi asks for the rest
		}
	}
}

// nfoWork is a film's or show's NFO.
func nfoWork(root string, m Meta) string {
	var b nfoXML
	b.open(root)
	b.tag("title", m.Title)
	b.tag("originaltitle", m.OriginalTitle)
	b.num("year", m.Year)
	b.tag("premiered", m.ReleaseDate)
	if m.Rating > 0 {
		r := strconv.FormatFloat(m.Rating, 'f', -1, 64)
		name := m.Source
		if name == "tmdb" {
			name = "themoviedb" // as Kodi calls it
		}
		b.open("ratings")
		b.open(`rating name="` + name + `" max="10" default="true"`)
		b.tag("value", r)
		b.end("rating")
		b.end("ratings")
		b.tag("rating", r)
	}
	b.tag("plot", m.Overview)
	b.tag("tagline", m.Tagline)
	b.num("runtime", m.RuntimeMin)
	b.tag("mpaa", m.OfficialRating)
	b.ids(m)
	for _, l := range []struct {
		name string
		list []string
	}{{"genre", m.Genres}, {"tag", m.Tags}, {"studio", m.Studios}, {"director", m.Directors}, {"credits", m.Writers}} {
		for _, s := range l.list {
			b.tag(l.name, s)
		}
	}
	for i, p := range m.Cast {
		if strings.TrimSpace(p.Name) == "" {
			continue
		}
		b.open("actor")
		b.tag("name", p.Name)
		b.tag("role", p.Role)
		b.tag("order", strconv.Itoa(i))
		b.end("actor")
	}
	b.end(root)
	return b.String()
}

// nfoEpisode is an episode's NFO. Its entry is the show's, so other players
// aren't given the ID as the episode's: the mark has it.
func nfoEpisode(m Meta) string {
	var b nfoXML
	b.open("episodedetails")
	b.tag("title", m.EpisodeTitle)
	b.tag("showtitle", m.Title)
	b.tag("season", strconv.Itoa(m.Season))
	b.tag("episode", strconv.Itoa(m.Episode))
	plot := m.EpisodeOverview
	if plot == "" && m.Custom {
		plot = m.Overview
	}
	b.tag("plot", plot)
	b.num("runtime", m.RuntimeMin)
	if ValidOwnID(m.Source) {
		b.tag(`uniqueid type="`+m.Source+`"`, m.Ref) // no other player knows this one
	}
	b.end("episodedetails")
	return b.String()
}

func markOf(m Meta) ownMark {
	k := ownMark{source: m.Source, id: m.ID, ref: m.Ref, kind: m.Kind, adult: m.Adult}
	if m.Source == "custom" || m.ID <= 0 {
		k.source, k.id = "", 0
	}
	switch {
	case m.Custom:
		k.hand = handOwn
	case m.Locked:
		k.hand = handPick
	}
	return k
}

type besidePic struct {
	ownArt
	data []byte
}

// picture reads a cached picture to be written. One that came from the
// film's folder is there already.
func (sc *Scraper) picture(name string) (besidePic, bool) {
	if name == "" || strings.Contains(name, "_loc") {
		return besidePic{}, false
	}
	b, err := os.ReadFile(sc.store.ImagePath(name))
	if err != nil || len(b) == 0 || len(b) > maxArtSize {
		return besidePic{}, false
	}
	ext := strings.TrimPrefix(strings.ToLower(path.Ext(name)), ".")
	switch t := http.DetectContentType(b); {
	case t == "image/jpeg":
		ext = "jpg"
	case t == "image/png":
		ext = "png"
	case t == "image/webp":
		ext = "webp"
	case strings.HasPrefix(t, "text/html"), strings.HasPrefix(t, "text/xml"):
		return besidePic{}, false
	}
	if !slices.Contains(imageExts, "."+ext) {
		return besidePic{}, false // an SVG logo
	}
	return besidePic{ownArt{ext, shaOf(b)}, b}, true
}

/* ---------- Which matches ---------- */

// certain says whether a match is sure enough to be written into the user's
// folders: chosen by hand, or the file's name says so by itself. Automatic
// matching also takes a title that is only near, a short one without a year,
// or a show whose source doesn't know the episode; those stay in the app.
func (sc *Scraper) certain(key string, m Meta) bool {
	if m.Locked || m.Custom {
		return true
	}
	name := nameOfKey(key)
	if m.Kind == "tv" && (m.Episode <= 0 || m.EpisodeTitle == "" && m.EpisodeOverview == "" && m.Still == "") {
		return false
	}
	if ValidOwnID(m.Source) {
		if number, sure := fileNumber(key, name); sure {
			return holdsNumber(number, m.Title, m.OriginalTitle)
		}
	}
	g := sc.guessBeside(key, name, time.Time{})
	if g.tmdbID > 0 && m.Source == "tmdb" && g.tmdbID == m.ID && g.Kind == m.Kind && !g.Junk {
		return true
	}
	guesses := []Guess{g}
	if _, p, ok := strings.Cut(key, "|"); ok {
		if up, ok := upperGuess(p, g); ok {
			guesses = append(guesses, up)
		}
	}
	return slices.ContainsFunc(guesses, func(g Guess) bool { return g.names(m) })
}

// sureTitleSim is how near a match's title must be to the file's when
// nothing else speaks for it.
const sureTitleSim = 0.9

func (g Guess) names(m Meta) bool {
	if !g.Matchable() || g.Kind != m.Kind {
		return false
	}
	if m.Kind == "tv" {
		return true // its show was found, and knows this very episode
	}
	if g.Year > 0 && m.Year > 0 {
		return abs(g.Year-m.Year) <= 1
	}
	short := 5
	if hasCJK(g.Title + g.AltTitle) {
		short = 3
	}
	return max(len(normTitle(g.Title)), len(normTitle(g.AltTitle))) >= short &&
		titleSim(g, &cand{Candidate: Candidate{Title: m.Title, OriginalTitle: m.OriginalTitle}}) >= sureTitleSim
}

/* ---------- Writing ---------- */

// besidePlace is where a file's own things go.
type besidePlace struct {
	dir    BesideFolder
	n      names
	file   string // "" for a disc, which is its folder
	base   string // the file's name without its extension
	single bool   // the folder holds only this film
	twin   bool   // another video goes by the same name ("Film.mkv", "Film.mp4")
	guess  Guess
}

var reDiscInside = regexp.MustCompile(`(?i)^(?:bdmv|certificate|aacs|video_ts|audio_ts|hvdvd_ts)$`)

// besideTTL is how old a listing may be: the files of a folder follow each
// other, and Put looks once more before it adds a name.
const besideTTL = time.Minute

// besideFillTTL is how old one may be that doesn't have the film, when many
// follow each other: a folder's films may all have been moved away.
const besideFillTTL = 2 * time.Second

// place finds key's folder; ok is false when nothing is written there: the
// inside of a disc, extras, a film that is gone, a folder that only reads.
func (sc *Scraper) place(key string, op BesideOp) (p besidePlace, ok bool, err error) {
	_, at, _ := strings.Cut(key, "|")
	last, dirs := splitPath(at)
	if sc.Locate == nil || slices.ContainsFunc(append([]string{last}, dirs...), reDiscInside.MatchString) {
		return p, false, nil
	}
	dir, file, found := sc.Locate(key)
	if !found || dir == nil {
		return p, false, nil
	}
	since := sc.now().Add(-besideTTL)
	es, err := sc.list(dir, since)
	if err != nil {
		return p, false, err
	}
	p.n = indexNames(es)
	if _, there := p.n[normName(file)]; file != "" && !there {
		// Listed before the film came (an episode that was just downloaded)?
		since = sc.now()
		if op == BesideFill {
			since = since.Add(-besideFillTTL)
		}
		if es, err = sc.list(dir, since); err != nil {
			return p, false, err
		}
		p.n = indexNames(es)
	}
	if e, there := p.n[normName(file)]; file != "" && !there {
		return p, false, nil
	} else if there && e.Dir {
		sub, n, in := sc.discFolder(dir, file, p.n, since)
		if !in {
			return p, false, nil
		}
		dir, file, p.n = sub, "", n
	}
	p.file = file
	if file == "" {
		if e, disc := p.n["bdmv"]; !disc || !e.Dir {
			return p, false, nil
		}
	} else {
		if !isVideoName(file) || isExtra(file) {
			return p, false, nil
		}
		p.base = file[:strings.LastIndexByte(file, '.')]
		for _, f := range p.n.films() {
			p.twin = p.twin || normName(f) != normName(file) && normName(f[:strings.LastIndexByte(f, '.')]) == normName(p.base)
		}
	}
	p.single = file == "" || p.n.videos() <= 1
	p.guess = sc.guessBeside(key, last, time.Time{})
	p.dir, ok = dir.(BesideFolder)
	return p, ok, nil
}

// besideUnit is one NFO with its pictures.
type besideUnit struct {
	dir   BesideFolder
	n     names
	nfo   string              // its name
	base  string              // before the pictures' names: "" or "<file>-"
	taken map[string][]string // by kind: the names (without extension) a picture of someone else may have
}

func (p besidePlace) own() besideUnit {
	u := besideUnit{dir: p.dir, n: p.n, nfo: "movie.nfo"}
	if p.file != "" {
		u.nfo, u.base = p.base+".nfo", p.base+"-"
	}
	u.taken = map[string][]string{
		artPoster: {u.base + "poster", u.base + "cover"},
		artFanart: {u.base + "fanart", u.base + "backdrop", u.base + "landscape"},
		artLogo:   {u.base + "clearlogo", u.base + "logo"},
		artThumb:  {u.base + "thumb"},
	}
	if p.file != "" {
		u.taken[artPoster] = append(u.taken[artPoster], p.base)
		u.taken[artThumb] = append(u.taken[artThumb], p.base)
	}
	if p.single {
		u.taken[artPoster] = append(u.taken[artPoster], posterNames...)
		u.taken[artFanart] = append(u.taken[artFanart], "fanart", "backdrop", "background", "landscape")
		u.taken[artLogo] = append(u.taken[artLogo], "clearlogo", "logo")
	}
	return u
}

// another says that the film goes by an NFO under another name than the
// app's.
func (p besidePlace) another() bool {
	if p.file == "" {
		return p.n.file(p.dir.Name()+".nfo") != ""
	}
	return p.single && p.n.file("movie.nfo", p.dir.Name()+".nfo") != "" && p.n.file(p.base+".nfo") == ""
}

func showUnit(dir BesideFolder, n names) besideUnit {
	return besideUnit{dir: dir, n: n, nfo: "tvshow.nfo", taken: map[string][]string{
		artPoster: {"poster", "folder", "cover"},
		artFanart: {"fanart", "backdrop", "background", "landscape"},
		artLogo:   {"clearlogo", "logo"},
	}}
}

// read reads the unit's NFO: its mark, nil if there is no file. other is
// true for one that isn't the app's.
func (u besideUnit) read() (raw []byte, k *ownMark, other bool, err error) {
	name := u.n.file(u.nfo)
	if name == "" {
		return nil, nil, false, nil
	}
	raw, err = u.dir.Read(name)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil, false, nil
	}
	if err != nil {
		return nil, nil, false, err
	}
	k = readMark(raw)
	return raw, k, k == nil, nil
}

// ours finds the picture of a kind that a mark lists, "" when it is gone or
// was replaced. cut: only the beginning of want, the picture listed, is there.
func (u besideUnit) ours(k *ownMark, kind string, want besidePic) (name string, cut bool) {
	if k == nil {
		return "", false
	}
	a, listed := k.art[kind]
	if !listed {
		return "", false
	}
	if name = u.n.file(artFile(u.base, kind, a.ext)); name == "" {
		return "", false
	}
	b, err := u.dir.Read(name)
	switch {
	case err != nil:
		return "", false
	case shaOf(b) == a.sha:
		return name, false
	case want.sha == a.sha && bytes.HasPrefix(want.data, b):
		return name, true
	}
	return "", false
}

func (sc *Scraper) putBeside(u besideUnit, name string, data []byte, replace bool) error {
	if err := u.dir.Put(name, data, replace); err != nil {
		return err
	}
	u.n[normName(name)] = DirEntry{Name: name, Size: int64(len(data))}
	sc.relist(u.dir, DirEntry{Name: name, Size: int64(len(data))}, false)
	return nil
}

func (sc *Scraper) removeBeside(u besideUnit, name string) error {
	if err := u.dir.Remove(name); err != nil {
		return err
	}
	delete(u.n, normName(name))
	sc.relist(u.dir, DirEntry{Name: name}, true)
	return nil
}

// relist keeps a folder's cached listing true to what was written there.
func (sc *Scraper) relist(f Folder, e DirEntry, gone bool) {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	c, ok := sc.dirs[f.ID()]
	if !ok || c.err != nil {
		return
	}
	es := make([]DirEntry, 0, len(c.entries)+1)
	for _, x := range c.entries {
		if normName(x.Name) != normName(e.Name) {
			es = append(es, x)
		}
	}
	if !gone {
		es = append(es, e)
	}
	c.entries = es
	sc.dirs[f.ID()] = c
}

// writeUnit writes an NFO and its pictures, over the app's own ones (cur is
// what is there, nil if nothing).
func (sc *Scraper) writeUnit(u besideUnit, k ownMark, body string, pics map[string]besidePic, raw []byte, cur *ownMark) error {
	k.art = map[string]ownArt{}
	same := cur != nil && k.id > 0 && k.same(cur) && k.hand != handOwn
	var gone, add []string
	for _, kind := range artKinds {
		pic, want := pics[kind]
		name, cut := u.ours(cur, kind, pic)
		ours := name != ""
		switch {
		case ours && want && !cut && cur.art[kind] == pic.ownArt:
			k.art[kind] = pic.ownArt
		case ours && want:
			k.art[kind] = pic.ownArt
			gone, add = append(gone, name), append(add, kind)
		case ours && same:
			k.art[kind] = cur.art[kind] // it couldn't be fetched this time
		case ours:
			gone = append(gone, name)
		case want && u.n.image(u.taken[kind]...) == "":
			k.art[kind] = pic.ownArt
			add = append(add, kind)
		}
	}
	data := k.seal(body)
	// The old pictures go while the NFO still lists them, the new ones come
	// when it does: wherever this breaks off, what is there can be told.
	for _, name := range gone {
		if err := sc.removeBeside(u, name); err != nil {
			return err
		}
	}
	if string(data) != string(raw) {
		name := u.nfo
		if cur != nil {
			name = u.n.file(u.nfo)
		}
		if err := sc.putBeside(u, name, data, cur != nil); errors.Is(err, fs.ErrExist) {
			// Somebody was faster: it is theirs, and the listing is old.
			sc.mu.Lock()
			delete(sc.dirs, u.dir.ID())
			sc.mu.Unlock()
			return nil
		} else if err != nil {
			return err
		}
	}
	return sc.addPictures(u, k, pics, add)
}

// addPictures writes the pictures an NFO lists.
func (sc *Scraper) addPictures(u besideUnit, k ownMark, pics map[string]besidePic, kinds []string) error {
	for _, kind := range kinds {
		pic := pics[kind]
		name := artFile(u.base, kind, pic.ext)
		if err := sc.putBeside(u, name, pic.data, false); errors.Is(err, fs.ErrExist) || errors.Is(err, fs.ErrInvalid) {
			continue // (invalid: too long, though the NFO's name just fits)
		} else if err != nil {
			return err
		}
		if c := artName(u.dir, name, artTag[kind]); sc.store.hasImage(c) {
			_ = sc.store.writeImage(c, pic.data)
		}
	}
	return nil
}

// complete writes the pictures an NFO of ours lists that aren't there: the
// last time was cut short.
func (sc *Scraper) complete(u besideUnit, cur *ownMark, pics map[string]besidePic) error {
	var add []string
	for _, kind := range artKinds {
		if pic, ok := pics[kind]; ok && cur.art[kind] == pic.ownArt && u.n.image(u.taken[kind]...) == "" {
			add = append(add, kind)
		}
	}
	return sc.addPictures(u, *cur, pics, add)
}

// dropUnit deletes an NFO of ours with its pictures.
func (sc *Scraper) dropUnit(u besideUnit, cur *ownMark) error {
	for _, kind := range artKinds {
		if name, _ := u.ours(cur, kind, besidePic{}); name != "" {
			if err := sc.removeBeside(u, name); err != nil {
				return err
			}
		}
	}
	return sc.removeBeside(u, u.n.file(u.nfo))
}

// WriteBeside brings the files next to key's film in line with its match.
// An error is the folder's: it can't be read or written.
func (sc *Scraper) WriteBeside(key string, op BesideOp) error {
	m, matched := sc.store.Get(key)
	if matched && op == BesideDrop {
		op = BesideWrite // matched again since
	}
	if !matched && op != BesideDrop {
		return nil // the cache was cleared
	}
	if m.Own || m.Source == "nfo" || m.Source == "local" {
		return nil // it came from there
	}
	if matched && !sc.certain(key, m) {
		if op == BesideFill {
			return nil
		}
		op = BesideDrop // what is there is of the match before
	}
	p, ok, err := sc.place(key, op)
	if err != nil || !ok {
		return err
	}
	u := p.own()
	raw, cur, other, err := u.read()
	if err != nil {
		return err
	}
	if op == BesideDrop {
		if cur != nil && !p.twin {
			if err := sc.dropUnit(u, cur); err != nil {
				return err
			}
			if err := sc.dropShow(key, p, cur); err != nil {
				return err
			}
		}
		sc.wanted(key)
		return nil
	}
	if other || p.another() || m.Kind == "tv" && (p.file == "" || m.Episode <= 0) {
		sc.wanted(key)
		return nil
	}

	k := markOf(m)
	pics := map[string]besidePic{}
	add := func(kind, name string) {
		if pic, ok := sc.picture(name); ok {
			pics[kind] = pic
		}
	}
	body := ""
	if m.Kind == "tv" {
		body = nfoEpisode(m)
		add(artThumb, m.Still)
	} else {
		body = nfoWork("movie", m)
		add(artPoster, m.Poster)
		add(artFanart, m.Backdrop)
		if logo, ok := sc.picture(m.Logo); ok && logo.ext == "png" {
			pics[artLogo] = logo
		}
	}
	switch {
	case cur == nil || cur.cut:
		err = sc.writeUnit(u, k, body, pics, raw, cur)
	case !k.same(cur) && p.twin:
		// The other video's.
	case op == BesideWrite || k.hand != "" && (!k.same(cur) || k.hand != cur.hand):
		err = sc.writeUnit(u, k, body, pics, raw, cur)
	case k.same(cur):
		err = sc.complete(u, cur, pics)
	}
	if err != nil {
		return err
	}
	if m.Kind == "tv" && m.ID > 0 && m.Source != "custom" {
		err = sc.writeShow(key, p, m, op == BesideWrite && cur != nil)
	}
	if err == nil && op == BesideWrite && cur != nil && cur.kind == "tv" && (m.Kind != "tv" || !k.same(cur)) {
		err = sc.dropShow(key, p, cur)
	}
	if err == nil {
		sc.wanted(key)
	}
	return err
}

/* ---------- A show's own files ---------- */

// showOf is the folder of the show an episode belongs to; ok is false when
// it can't be told or holds other things too: then only the episodes get
// files.
func (sc *Scraper) showOf(p besidePlace, m Meta) (besideUnit, bool, error) {
	dir, n := Folder(p.dir), p.n
	if up, in := showFolder(p.dir); in {
		es, err := sc.list(up, sc.now().Add(-besideTTL))
		if err != nil {
			return besideUnit{}, false, err
		}
		dir, n = up, indexNames(es)
	}
	w, ok := dir.(BesideFolder)
	if !ok || genericDir(dir.Name()) {
		return besideUnit{}, false, nil
	}
	// The folder must go by the show's name, as the file has it or its source.
	folder := ParseName(dir.Name())
	show := Guess{Title: m.Title, AltTitle: m.OriginalTitle}
	if max(len(simNorm(folder.Title)), len(simNorm(folder.AltTitle))) < 2 || !related(folder, show) && !related(folder, p.guess) {
		return besideUnit{}, false, nil
	}
	// And so must every video in it.
	folders := map[string]names{dir.Name(): n}
	if dir.ID() != p.dir.ID() {
		folders[dir.Name()+"/"+p.dir.Name()] = p.n
	}
	for at, n := range folders {
		var paths []string
		for _, f := range n.films() {
			paths = append(paths, "/"+at+"/"+f)
		}
		for _, g := range ParseFolder(paths) {
			if g.Matchable() && !related(g, show) && !related(g, p.guess) && !related(g, folder) {
				return besideUnit{}, false, nil
			}
		}
	}
	return showUnit(w, n), true, nil
}

// writeShow writes the show's NFO and pictures. One of ours that is there
// stays, unless refresh is set (the episode was matched again), or it names
// an entry no episode is matched with any more: the show was corrected.
func (sc *Scraper) writeShow(key string, p besidePlace, m Meta, refresh bool) error {
	u, ok, err := sc.showOf(p, m)
	if err != nil || !ok {
		return err
	}
	raw, cur, other, err := u.read()
	if err != nil || other {
		return err
	}
	// The show's own data, the same whichever episode it is written for.
	show, known := sc.Known(m.Source, "tv", m.ID)
	if !known {
		if m.Custom {
			return nil // the user's words are this episode's
		}
		show = m
		show.RuntimeMin = 0
	}
	show.Locked, show.Custom, show.Adult = false, false, m.Adult
	k := markOf(show)
	pics := map[string]besidePic{}
	for kind, name := range map[string]string{artPoster: show.Poster, artFanart: show.Backdrop, artLogo: show.Logo} {
		if pic, ok := sc.picture(name); ok && (kind != artLogo || pic.ext == "png") {
			pics[kind] = pic
		}
	}
	if cur != nil && !cur.cut {
		if k.same(cur) {
			if !refresh {
				return sc.complete(u, cur, pics)
			}
		} else if !refresh && !m.Locked || sc.showHas(key, u, cur) {
			return nil
		}
	}
	return sc.writeUnit(u, k, nfoWork("tvshow", show), pics, raw, cur)
}

// showHas says whether a file in the show's folder other than key is matched
// with the entry a mark names.
func (sc *Scraper) showHas(key string, u besideUnit, k *ownMark) bool {
	server, at, _ := strings.Cut(key, "|")
	_, dirs := splitPath(at)
	depth := slices.IndexFunc(dirs, func(d string) bool { return normName(d) == normName(u.dir.Name()) })
	if depth < 0 {
		return true // can't be told
	}
	parent := func(p string, up int) string {
		for range up {
			i := strings.LastIndexAny(p, `/\`)
			if i < 0 {
				return ""
			}
			p = p[:i]
		}
		return p
	}
	root := parent(at, depth+1)
	keys := sc.store.KeysOf(func(source, kind string, id int) bool { return kind == "tv" && source == k.source && id == k.id })
	return slices.ContainsFunc(keys, func(o string) bool {
		s, p, _ := strings.Cut(o, "|")
		return o != key && s == server && strings.HasPrefix(p, root) && len(p) > len(root) && strings.ContainsRune(`/\`, rune(p[len(root)]))
	})
}

// dropShow deletes the show's files of ours after an episode's went, when
// nothing in its folder belongs to that show any more.
func (sc *Scraper) dropShow(key string, p besidePlace, gone *ownMark) error {
	if gone.kind != "tv" || gone.id <= 0 {
		return nil
	}
	dir, n := Folder(p.dir), p.n
	if up, in := showFolder(p.dir); in {
		es, err := sc.list(up, sc.now().Add(-besideTTL))
		if err != nil {
			return err
		}
		dir, n = up, indexNames(es)
	}
	w, ok := dir.(BesideFolder)
	if !ok {
		return nil
	}
	u := showUnit(w, n)
	_, cur, _, err := u.read()
	if err != nil || cur == nil || !cur.same(gone) || sc.showHas(key, u, cur) {
		return err
	}
	// Another computer may know episodes this one doesn't.
	for _, e := range p.n {
		if name := normName(e.Name); !e.Dir && strings.HasSuffix(name, ".nfo") && name != "tvshow.nfo" {
			if b, err := p.dir.Read(e.Name); err != nil {
				return nil
			} else if o := readMark(b); o == nil || o.same(gone) {
				return nil
			}
		}
	}
	for _, e := range n {
		if _, _, season := SeasonFolder(e.Name); e.Dir && season && normName(e.Name) != normName(p.dir.Name()) {
			return nil
		}
	}
	return sc.dropUnit(u, cur)
}

// BesideKeys lists the files whose match may be written next to them, in
// the order of their paths: a show's first season gives it its files.
func (sc *Scraper) BesideKeys() []string {
	keys := sc.store.matchedKeys()
	slices.Sort(keys)
	return keys
}
