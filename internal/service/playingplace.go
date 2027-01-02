package service

import (
	"path/filepath"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// PlayingPlace is where the playing file lies in the library.
type PlayingPlace struct {
	// Kind: "shortcut" or "server" (the folder Path of ID), "item" (Item of
	// the media server ID), "file" (Path on this PC, in no added folder), or
	// "" for nowhere.
	Kind string `json:"kind"`
	ID   string `json:"id"`
	Path string `json:"path"`
	Item string `json:"item"`
	// Name is the folder's, or the media server's.
	Name string `json:"name"`
}

// PlayingPlace finds the playing file, for 正在播放's way to its folder.
func (a *AppAPI) PlayingPlace() PlayingPlace {
	return a.placeOf(a.mpv.CurrentRequest())
}

func (a *AppAPI) placeOf(req mpv.PlayRequest) PlayingPlace {
	p := req.DisplayPath
	if p == "" {
		p = req.Path
	}
	if req.Live || p == "" {
		return PlayingPlace{}
	}
	srv, ok := a.serverByID(req.ServerID)
	if ok && vfs.IsMediaServer(srv.Protocol) {
		if req.ReportItemID == "" {
			return PlayingPlace{}
		}
		return PlayingPlace{Kind: "item", ID: srv.ID, Item: req.ReportItemID, Name: srv.Name}
	}
	if onThisPC(p) {
		dir := filepath.Dir(p)
		st := a.store.Snapshot()
		var bestLib store.LocalLibrary
		bestLibRoot, bestLibRel := "", ""
		for _, lib := range st.Libraries {
			for _, folder := range lib.Folders {
				if r, err := filepath.Rel(folder, dir); err == nil && filepath.IsLocal(r) && len(folder) > len(bestLibRoot) {
					bestLib, bestLibRoot, bestLibRel = lib, folder, r
				}
			}
		}
		var best store.FolderShortcut
		rel := ""
		for _, s := range st.Shortcuts {
			if r, err := filepath.Rel(s.Path, dir); err == nil && filepath.IsLocal(r) && len(s.Path) > len(best.Path) {
				best, rel = s, r
			}
		}
		if bestLib.ID != "" && len(bestLibRoot) >= len(best.Path) {
			at := "/" + strings.TrimPrefix(filepath.ToSlash(bestLibRel), ".")
			return PlayingPlace{Kind: "library", ID: bestLib.ID, Path: at, Name: folderName(at, bestLib.Name)}
		}
		if best.ID == "" {
			return PlayingPlace{Kind: "file", Path: p, Name: filepath.Base(dir)}
		}
		at := "/" + strings.TrimPrefix(filepath.ToSlash(rel), ".")
		return PlayingPlace{Kind: "shortcut", ID: best.ID, Path: at, Name: folderName(at, best.Name)}
	}
	if ok {
		dir, _ := vfs.ParentAddress(p)
		if at := vfs.BrowsePath(srv, dir); at != "" {
			return PlayingPlace{Kind: "server", ID: srv.ID, Path: at, Name: folderName(at, srv.Name)}
		}
	}
	return PlayingPlace{}
}

// folderName is the last part of a browser's path, root at its top.
func folderName(p, root string) string {
	if n := p[strings.LastIndexByte(p, '/')+1:]; n != "" {
		return n
	}
	return root
}
