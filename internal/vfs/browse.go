package vfs

import (
	"path"
	"sort"
	"strings"
	"time"
	"unicode"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// Entry is one row of a folder: a sub-folder, a share, a library, or a
// playable item (Media set).
type Entry struct {
	Name       string     `json:"name"`
	Path       string     `json:"path"`
	Kind       string     `json:"kind"` // folder share library series season video audio disc image
	Size       int64      `json:"size"`
	ModTime    int64      `json:"modTime"`
	PosterURL  string     `json:"posterUrl,omitempty"`
	Year       int        `json:"year,omitempty"`
	ChildCount int        `json:"childCount,omitempty"`
	Media      *MediaItem `json:"media,omitempty"`
}

type Crumb struct {
	Name string `json:"name"`
	Path string `json:"path"`
}

// Listing is a folder of a server as the browser shows it.
type Listing struct {
	ServerID string  `json:"serverId"`
	Path     string  `json:"path"`
	Title    string  `json:"title"`
	Crumbs   []Crumb `json:"crumbs"`
	Entries  []Entry `json:"entries"`
	// Images are the pictures in the folder that aren't some film's artwork.
	Images []Entry `json:"images,omitempty"`
}

func joinPath(dir, name string) string {
	return "/" + strings.Trim(strings.TrimRight(dir, "/")+"/"+name, "/")
}

func kindForExt(ext string) string {
	if ext == ".iso" {
		return "disc"
	}
	if audioExts[ext] {
		return "audio"
	}
	if imageExt(ext) {
		return "image"
	}
	return "video"
}

// pathCrumbs builds the trail for slash paths; the root is the server.
func pathCrumbs(rootName, p string) []Crumb {
	out := []Crumb{{Name: rootName, Path: "/"}}
	p = strings.Trim(p, "/")
	if p == "" {
		return out
	}
	acc := ""
	for _, part := range strings.Split(p, "/") {
		acc += "/" + part
		out = append(out, Crumb{Name: part, Path: acc})
	}
	return out
}

// ListDir lists one folder of a server.
func ListDir(srv store.MountServer, gatewayBase, p string) (Listing, error) {
	if p == "" {
		p = "/"
	}
	var entries []Entry
	var err error
	var crumbs []Crumb
	switch srv.Protocol {
	case "SMB":
		entries, err = listSMB(srv, gatewayBase, p)
	case "WebDAV":
		entries, err = listWebDAV(srv, gatewayBase, p)
	case "Jellyfin", "Emby":
		entries, crumbs, err = listMediaServer(srv, gatewayBase, p)
	case "Plex":
		entries, crumbs, err = listPlex(srv, gatewayBase, p)
	case "NFS", "SFTP", "FTP":
		entries, err = listRFS(srv, gatewayBase, p)
	case "本地":
		entries, err = listLocalLike(srv, p)
	default:
		err = &UserError{Message: i18n.T("vfs.err.unsupportedProtoX", srv.Protocol)}
	}
	if err != nil {
		return Listing{}, err
	}
	if crumbs == nil {
		crumbs = pathCrumbs(srv.Name, p)
	}
	if !IsMediaServer(srv.Protocol) {
		sortEntries(entries)
	}
	entries, images := splitImages(entries)
	if entries == nil {
		entries = []Entry{}
	}
	title := crumbs[len(crumbs)-1].Name
	return Listing{ServerID: srv.ID, Path: p, Title: title, Crumbs: crumbs, Entries: entries, Images: images}, nil
}

// LibraryRoots are the folders of a server the user added to the home page.
// Nothing is added on their behalf: a server with none contributes nothing
// to the home (it can still be browsed).
func LibraryRoots(srv store.MountServer) []string {
	return srv.LibraryPaths
}

// Scan walks the server's home-page folders breadth-first, up to limit
// items in all and a few levels deep, tagging each item with its library.
func Scan(srv store.MountServer, gatewayBase string, limit int) ([]MediaItem, error) {
	items, _, err := ScanGaps(srv, gatewayBase, limit)
	return items, err
}

// ScanGap is a part of the library a scan could not read: a folder and all
// under it, or with no Dir the whole library Root. One that is gone from the
// server is no gap: it holds nothing any more.
type ScanGap struct{ Root, Dir string }

// Covers reports whether an item of an earlier scan lies in the gap.
func (g ScanGap) Covers(m MediaItem) bool {
	return m.LibraryPath == g.Root && (g.Dir == "" || m.Dir == g.Dir || strings.HasPrefix(m.Dir, strings.TrimRight(g.Dir, "/")+"/"))
}

// ScanGaps is Scan that also says what it could not read.
func ScanGaps(srv store.MountServer, gatewayBase string, limit int) ([]MediaItem, []ScanGap, error) {
	roots := LibraryRoots(srv)
	if len(roots) == 0 {
		return []MediaItem{}, nil, nil
	}
	if srv.Protocol == "Plex" {
		return scanPlex(srv, gatewayBase, roots)
	}
	if srv.Protocol == "Jellyfin" || srv.Protocol == "Emby" {
		items, err := scanMediaServer(srv, gatewayBase, roots)
		if err == nil {
			return items, nil, nil
		}
		// The first failure ends it.
		gaps := make([]ScanGap, len(roots))
		for i, root := range roots {
			gaps[i].Root = root
		}
		return nil, gaps, err
	}
	per := limit / len(roots)
	if per < 60 {
		per = 60
	}
	var out []MediaItem
	var gaps []ScanGap
	var firstErr error
	for _, root := range roots {
		items, missed, err := scanRoot(srv, gatewayBase, root, per)
		gaps = append(gaps, missed...)
		if err != nil && firstErr == nil {
			firstErr = err
		}
		name := path.Base(strings.TrimRight(root, "/"))
		if name == "" || name == "/" || name == "." {
			name = srv.Name
		}
		for i := range items {
			items[i].Library = name
			items[i].LibraryPath = root
		}
		out = append(out, items...)
	}
	if out == nil && firstErr != nil {
		return nil, gaps, firstErr
	}
	if out == nil {
		out = []MediaItem{}
	}
	return out, gaps, nil
}

func scanRoot(srv store.MountServer, gatewayBase, root string, limit int) ([]MediaItem, []ScanGap, error) {
	type node struct {
		path  string
		depth int
	}
	queue := []node{{root, 0}}
	var out []MediaItem
	var gaps []ScanGap
	var firstErr error
	visited, refusedNow := 0, 0
	for len(queue) > 0 && len(out) < limit && visited < 400 {
		n := queue[0]
		queue = queue[1:]
		visited++
		entries := []Entry(nil)
		var err error
		switch srv.Protocol {
		case "SMB":
			entries, err = listSMB(srv, gatewayBase, n.path)
		case "WebDAV":
			entries, err = listWebDAV(srv, gatewayBase, n.path)
			if refused(srv, err) {
				time.Sleep(davPause)
				entries, err = listWebDAV(srv, gatewayBase, n.path)
			}
			if refusedNow++; !refused(srv, err) {
				refusedNow = 0
			}
		case "NFS", "SFTP", "FTP":
			entries, err = listRFS(srv, gatewayBase, n.path)
		default:
			entries, err = listLocalLike(srv, n.path)
		}
		if err != nil {
			gap := ScanGap{Root: root, Dir: n.path}
			if n.depth == 0 {
				firstErr = err
				gap.Dir = ""
			}
			if !IsNotFound(err) {
				gaps = append(gaps, gap)
			}
			if refusedNow >= refusals {
				// It wants to be left alone: the rest stays as it was.
				for _, q := range queue {
					gaps = append(gaps, ScanGap{Root: root, Dir: q.path})
				}
				break
			}
			continue
		}
		for _, e := range withoutImages(entries) {
			if e.Media != nil {
				m := *e.Media
				if m.ModTime == 0 {
					m.ModTime = e.ModTime
				}
				m.Dir = n.path
				out = append(out, m)
				if len(out) >= limit {
					break
				}
			} else if n.depth < 4 && (e.Kind == "folder" || e.Kind == "share") {
				queue = append(queue, node{e.Path, n.depth + 1})
			}
		}
	}
	if out == nil && firstErr != nil {
		return nil, gaps, firstErr
	}
	return out, gaps, nil
}

func sortEntries(es []Entry) {
	rank := func(k string) int {
		switch k {
		case "share", "library", "folder", "series", "season":
			return 0
		default:
			return 1
		}
	}
	sort.SliceStable(es, func(i, j int) bool {
		ri, rj := rank(es[i].Kind), rank(es[j].Kind)
		if ri != rj {
			return ri < rj
		}
		return naturalLess(es[i].Name, es[j].Name)
	})
}

func naturalSortStrings(s []string) {
	sort.SliceStable(s, func(i, j int) bool { return naturalLess(s[i], s[j]) })
}

// naturalLess orders "E2" before "E10" and ignores case.
func naturalLess(a, b string) bool {
	ra, rb := []rune(strings.ToLower(a)), []rune(strings.ToLower(b))
	i, j := 0, 0
	for i < len(ra) && j < len(rb) {
		if unicode.IsDigit(ra[i]) && unicode.IsDigit(rb[j]) {
			si := i
			for i < len(ra) && unicode.IsDigit(ra[i]) {
				i++
			}
			sj := j
			for j < len(rb) && unicode.IsDigit(rb[j]) {
				j++
			}
			na := strings.TrimLeft(string(ra[si:i]), "0")
			nb := strings.TrimLeft(string(rb[sj:j]), "0")
			if len(na) != len(nb) {
				return len(na) < len(nb)
			}
			if na != nb {
				return na < nb
			}
			continue
		}
		if ra[i] != rb[j] {
			return ra[i] < rb[j]
		}
		i++
		j++
	}
	return len(ra)-i < len(rb)-j
}

func cleanSlash(p string) string {
	p = path.Clean("/" + strings.ReplaceAll(p, "\\", "/"))
	return p
}
