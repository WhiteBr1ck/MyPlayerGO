package service

import (
	"context"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/danmaku"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 弹幕 next to the film, named after it: "film.xml", "film.danmu.ass",
// "film.弹幕.xml". They come before what the server has.

const dmFileMax = 64 << 20

// isDanmakuName says that a file is one of a film's comments by its name:
// rest is what follows the film's ("" or ".danmu.ass").
func isDanmakuName(rest string) bool {
	rest = strings.ToLower(rest)
	switch extOf(rest) {
	case ".xml":
		if rest == ".xml" {
			return true
		}
	case ".ass":
	default:
		return false
	}
	return slices.ContainsFunc(strings.Split(rest, "."), func(p string) bool {
		return p == "danmaku" || p == "danmu" || p == "弹幕"
	})
}

// dmSideFiles picks a film's comment files of a folder's, the XML first.
func dmSideFiles(film string, names []string) []string {
	base := strings.TrimSuffix(film, extOf(film))
	var out []string
	for _, n := range names {
		if base != "" && len(n) > len(base) && strings.EqualFold(n[:len(base)], base) && isDanmakuName(n[len(base):]) {
			out = append(out, n)
		}
	}
	slices.SortStableFunc(out, func(x, y string) int { return strings.Compare(extOf(strings.ToLower(y)), extOf(strings.ToLower(x))) })
	return out
}

// dmFromSide shows the comments next to the film, if there are any.
func (a *AppAPI) dmFromSide(ctx context.Context, gen int, f dmFilm) bool {
	if f.addr == "" {
		return false
	}
	if isLocalFile(f.server, f.addr) {
		return a.dmFromFolder(gen, f.addr)
	}
	srv, ok := a.serverByID(f.server)
	if !ok || !sideSubsProtocol(srv) {
		return false
	}
	dir, name := vfs.ParentAddress(f.addr)
	if dir == "" || name == "" {
		return false
	}
	list, err := vfs.ListRemote(srv, dir)
	if err != nil {
		return false
	}
	addr := map[string]string{}
	var names []string
	for _, e := range list {
		if !e.Dir && e.Size <= dmFileMax {
			names = append(names, e.Rel)
			addr[e.Rel] = e.Addr
		}
	}
	for _, n := range dmSideFiles(name, names) {
		u, ok := a.fileGatewayURL(srv, addr[n])
		if !ok {
			continue
		}
		if b, err := readURL(ctx, u); err == nil && a.dmFromBytes(gen, n, b) == nil {
			return true
		}
	}
	return false
}

// dmFromFolder does it for a file on this computer. There mpv has loaded an
// ASS next to the film as its subtitles; one of comments is taken away again.
// It may bear the film's plain name (BBDown), so it is told by its content.
func (a *AppAPI) dmFromFolder(gen int, film string) bool {
	dir, name := filepath.Split(film)
	es, err := os.ReadDir(filepath.Clean(dir))
	if err != nil {
		return false
	}
	var names []string
	for _, e := range es {
		if !e.IsDir() {
			names = append(names, e.Name())
		}
	}
	l := dmSideFiles(name, names)
	plain := strings.TrimSuffix(name, extOf(name)) + ".ass"
	for _, n := range names {
		if strings.EqualFold(n, plain) {
			l = append(l, n)
		}
	}
	for _, n := range l {
		p := filepath.Join(dir, n)
		fi, err := os.Stat(p)
		if err != nil || fi.Size() > dmFileMax {
			continue
		}
		b, err := os.ReadFile(p)
		if err != nil || strings.EqualFold(n, plain) && danmaku.ParseASS(b) == nil {
			continue
		}
		if a.dmFromBytes(gen, n, b) == nil {
			a.mpv.RemoveSubtitleFile(p)
			return true
		}
	}
	return false
}

func readURL(ctx context.Context, u string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return nil, os.ErrNotExist
	}
	return io.ReadAll(io.LimitReader(resp.Body, dmFileMax))
}
