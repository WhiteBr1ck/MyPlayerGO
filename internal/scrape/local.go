package scrape

import (
	"context"
	"os"
	"slices"
	"strings"
	"time"
)

// What lies next to a file or in a folder, read without the network: NFOs
// and artwork when 自动刮削 is off, a file's own poster when nothing
// matched it, and the covers of folders in the browser.

// localReaders bounds the folders read at once.
const localReaders = 4

// Partial is what is known of an unmatched file that has artwork next to
// it: its pictures and what its name says. It is kept in memory only, so
// the file still counts as unmatched.
func (sc *Scraper) Partial(key string) (Meta, bool) {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	m, ok := sc.partial[key]
	return m, ok
}

// PartialRevision returns a monotonic counter bumped whenever in-memory
// partial artwork metadata changes or is cleared.
func (sc *Scraper) PartialRevision() uint64 { return sc.partialRev.Load() }

func (sc *Scraper) setPartial(key string, li *localInfo, g Guess) {
	m := Meta{Source: "local", Kind: g.Kind, Title: g.Title, Year: g.Year}
	if m.Kind == "" {
		m.Kind = "movie"
	}
	if m.Kind == "tv" {
		m.Season, m.Episode = g.Season, g.Episode
	}
	li.applyArt(&m)
	sc.mu.Lock()
	defer sc.mu.Unlock()
	if li.poster == "" && li.backdrop == "" {
		if _, had := sc.partial[key]; had {
			delete(sc.partial, key)
			sc.partialRev.Add(1)
		}
		return
	}
	sc.partial[key] = m
	sc.partialRev.Add(1)
}

// ClearPartial forgets them (the picture cache was cleared).
func (sc *Scraper) ClearPartial() {
	sc.mu.Lock()
	defer sc.mu.Unlock()
	if len(sc.partial) > 0 {
		clear(sc.partial)
		sc.partialRev.Add(1)
	}
}

// ReadLocal reads the NFOs and artwork next to a file in the background,
// never the network; OnUpdate tells when there was something.
func (sc *Scraper) ReadLocal(key, fileName string) {
	sc.mu.Lock()
	if sc.locals[key] {
		sc.mu.Unlock()
		return
	}
	sc.locals[key] = true
	sc.mu.Unlock()
	go func() {
		sc.localSem <- struct{}{}
		m, ok := sc.readLocal(key, fileName)
		<-sc.localSem
		sc.mu.Lock()
		delete(sc.locals, key)
		sc.mu.Unlock()
		if ok && sc.OnUpdate != nil {
			sc.OnUpdate(key, m)
		}
	}()
}

// ReadLocalSync synchronously reads NFOs and artwork beside key's file
// without hitting the network. Used by local_only / fast-ingest library scans.
func (sc *Scraper) ReadLocalSync(ctx context.Context, key, fileName string, force bool) (Meta, bool) {
	m, ok := sc.readLocalWith(ctx, key, fileName, force, true)
	if ok && sc.OnUpdate != nil {
		sc.OnUpdate(key, m)
	}
	return m, ok
}

// ReadLocalBulk reads local NFOs/artwork without immediately flushing index.json
// or firing per-file OnUpdate events (caller flushes store.FlushIndex and emits
// a coarse library update).
func (sc *Scraper) ReadLocalBulk(ctx context.Context, key, fileName string, force bool) (Meta, bool) {
	return sc.readLocalWith(ctx, key, fileName, force, false)
}

func (sc *Scraper) readLocal(key, fileName string) (Meta, bool) {
	return sc.readLocalWith(context.Background(), key, fileName, false, true)
}

func (sc *Scraper) readLocalWith(ctx context.Context, key, fileName string, force, saveIndex bool) (Meta, bool) {
	pol := sc.policyFor(key)
	if pol.Mode == "off" && !force {
		return Meta{}, false
	}
	if old, ok := sc.store.Get(key); ok && (old.Custom || old.Locked || !force) {
		return old, true
	}
	var since time.Time
	if force {
		since = sc.now()
	}
	g := sc.guessBeside(key, fileName, since)
	applyPolicyGuess(&g, pol)
	li := sc.local(key, g, since, besideUse{rematch: false, offline: true})
	c := sc.configFor(pol)
	if m, ok := sc.fromNFOWith(ctx, c, &li, g, true); ok {
		li.applyArt(&m)
		var putErr error
		if saveIndex {
			putErr = sc.store.Put(key, m)
		} else {
			putErr = sc.store.PutDeferred(key, m)
		}
		if putErr == nil {
			sc.mu.Lock()
			delete(sc.partial, key)
			sc.mu.Unlock()
		}
		return m, true
	}
	sc.setPartial(key, &li, g)
	return sc.Partial(key)
}

// Cover is what a folder in the browser shows for itself.
type Cover struct {
	Poster string // cached image name of the folder's own poster, "" if none
	Film   string // the file name of the one film in it, "" if there are more, or none
	Series bool   // a show's folder
}

// FolderCover looks into a folder: its own poster (poster.jpg, folder.jpg,
// or the poster named after the film), and whether it holds just one film.
// A folder with music keeps its cover to itself (it is an album's). fresh
// reads the folder again rather than its cached listing.
func (sc *Scraper) FolderCover(dir Folder, isAudio func(name string) bool, fresh bool) (Cover, error) {
	var since time.Time
	if fresh {
		since = sc.now()
	}
	sc.localSem <- struct{}{}
	defer func() { <-sc.localSem }()
	es, err := sc.list(dir, since)
	if err != nil {
		return Cover{}, err
	}
	n := indexNames(es)
	films := n.films()
	if len(films) == 0 && slices.ContainsFunc(es, func(e DirEntry) bool { return !e.Dir && isAudio(e.Name) }) {
		return Cover{}, nil
	}
	_, inSeason := seasonDir(dir.Name())
	c := Cover{Series: n.file("tvshow.nfo") != ""}
	if len(films) == 1 && !c.Series && !inSeason {
		if g := ParsePath(dir.Name() + "/" + films[0]); g.Episode == 0 {
			c.Film = films[0]
		}
	}
	art := n.image(posterNames[:3]...)
	if art == "" && len(films) == 1 {
		base := films[0][:strings.LastIndexByte(films[0], '.')]
		art = n.image(base+"-poster", base+"-cover", "movie", base)
	}
	if art != "" {
		// A poster replaced since it was copied has another size.
		if fi, err := os.Stat(sc.store.ImagePath(artName(dir, art, "poster"))); err == nil && fi.Size() != n[normName(art)].Size {
			since = sc.now()
		}
		c.Poster = sc.copyArt(dir, art, "poster", since)
	}
	return c, nil
}
