package service

import (
	"context"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 剧照 on the detail pages: the pictures in the film's own folder, then the
// media server's, then TMDB's. The player opens them as it opens pictures.

// Still is one of them: Path is what the player opens, ServerID where a
// file of a share lies.
type Still struct {
	Title    string `json:"title"`
	ThumbURL string `json:"thumbUrl"`
	Path     string `json:"path"`
	ServerID string `json:"serverId"`
}

// StillsReq says whose: a file (with Key, its match), or a media server's
// item (Backdrops, and its TMDB id).
type StillsReq struct {
	ServerID  string   `json:"serverId"`
	Path      string   `json:"path"`
	Key       string   `json:"key"`
	Show      bool     `json:"show"` // the whole show, not this episode
	Backdrops []string `json:"backdrops"`
	Kind      string   `json:"kind"`
	TmdbID    int      `json:"tmdbId"`
	Season    int      `json:"season"`
	Episode   int      `json:"episode"`
}

const (
	stillsMax    = 30
	stillsEnough = 6 // so many of the film's own, and TMDB isn't asked
)

func (a *AppAPI) Stills(q StillsReq) []Still {
	out := []Still{}
	name := func() string { return i18n.T("stills.name", len(out)+1) }
	if q.Path != "" {
		for _, f := range a.stillFiles(q) {
			if len(out) < stillsMax {
				out = append(out, Still{Title: f.name, Path: f.addr, ServerID: f.server, ThumbURL: a.imageThumbURL(f.server, f.addr)})
			}
		}
	}
	// One backdrop is the page's own background.
	if len(q.Backdrops) > 1 {
		for _, u := range q.Backdrops {
			if strings.HasPrefix(u, a.gateway.BaseURL+"/proxy/image/") && len(out) < stillsMax {
				out = append(out, Still{Title: name(), Path: u + "&w=3840&path=still.jpg", ServerID: "local", ThumbURL: u + "&w=480"})
			}
		}
	}
	if len(out) >= stillsEnough {
		return out
	}
	sc := a.meta().sc
	var names []string
	switch {
	case q.TmdbID > 0:
		names = sc.Stills(context.Background(), q.Kind, q.TmdbID, q.Season, q.Episode)
	case q.Key != "" && q.Show:
		if m, ok := a.meta().store.Get(q.Key); ok && m.Source == "tmdb" {
			names = sc.Stills(context.Background(), m.Kind, m.ID, 0, 0)
		}
	case q.Key != "":
		names = sc.StillsOf(context.Background(), q.Key)
	}
	for _, n := range names {
		if len(out) >= stillsMax {
			break
		}
		base := a.gateway.BaseURL + "/meta/still/"
		out = append(out, Still{Title: name(), Path: base + "original/" + url.PathEscape(n), ServerID: "local", ThumbURL: base + "w300/" + url.PathEscape(n)})
	}
	return out
}

func (a *AppAPI) handleStill(w http.ResponseWriter, r *http.Request) {
	size, name, _ := strings.Cut(strings.TrimPrefix(r.URL.Path, "/meta/still/"), "/")
	p := a.meta().sc.StillImage(r.Context(), name, size)
	if p == "" {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Cache-Control", "public, max-age=604800")
	http.ServeFile(w, r, p)
}

type stillFile struct{ name, addr, server string }

var reSeasonDir = regexp.MustCompile(`(?i)^(?:season[ ._-]*\d+|s\d{1,2}|第.{1,3}季|specials)$`)

// stillFiles are the pictures lying with a film: in its folder and in one
// named for them. An episode's folder holds the others' too: there only
// folders of pictures count, its show's folder's as well.
func (a *AppAPI) stillFiles(q StillsReq) []stillFile {
	req, _ := a.localCopy(mpv.PlayRequest{Path: q.Path, ServerID: q.ServerID})
	server := req.ServerID
	if onThisPC(req.Path) {
		server = "local"
	}
	dir, film := parentOf(req.Path)
	if dir == "" {
		return nil
	}
	var out []stillFile
	look := func(dir string, names bool) {
		files, dirs := a.namesIn(server, dir)
		if names {
			all := make([]string, len(files))
			for i, f := range files {
				all[i] = f.name
			}
			keep := vfs.FilmStills(all, film)
			for _, f := range files {
				if slices.Contains(keep, f.name) {
					out = append(out, f)
				}
			}
		}
		for _, d := range dirs {
			if vfs.IsStillFolder(d.name) {
				in, _ := a.namesIn(server, d.addr)
				for _, f := range in {
					if vfs.IsImageFile(f.name) && !strings.HasPrefix(f.name, ".") {
						out = append(out, f)
					}
				}
			}
		}
	}
	look(dir, !q.Show && q.Episode == 0)
	if up, season := parentOf(dir); q.Show || q.Episode > 0 {
		if up != "" && reSeasonDir.MatchString(season) {
			look(up, false)
		}
	}
	return out
}

// parentOf splits an address of this PC or of a share.
func parentOf(p string) (dir, name string) {
	if onThisPC(p) {
		dir = filepath.Dir(p)
		if dir == p {
			return "", ""
		}
		return dir, filepath.Base(p)
	}
	return vfs.ParentAddress(p)
}

// namesIn lists a folder, in the order people count.
func (a *AppAPI) namesIn(server, dir string) (files, dirs []stillFile) {
	put := func(f stillFile, isDir bool) {
		if isDir {
			dirs = append(dirs, f)
		} else {
			files = append(files, f)
		}
	}
	if onThisPC(dir) {
		es, err := os.ReadDir(dir)
		if err != nil {
			return nil, nil
		}
		for _, e := range es {
			put(stillFile{e.Name(), filepath.Join(dir, e.Name()), server}, e.IsDir())
		}
	} else if srv, ok := a.serverByID(server); ok && sideSubsProtocol(srv) {
		es, err := vfs.ListRemote(srv, dir)
		if err != nil {
			return nil, nil
		}
		for _, e := range es {
			put(stillFile{e.Rel, e.Addr, server}, e.Dir)
		}
	}
	slices.SortStableFunc(files, func(a, b stillFile) int {
		switch {
		case vfs.NaturalLess(a.name, b.name):
			return -1
		case vfs.NaturalLess(b.name, a.name):
			return 1
		}
		return 0
	})
	return files, dirs
}
