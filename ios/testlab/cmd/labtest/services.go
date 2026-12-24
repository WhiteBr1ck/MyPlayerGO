package main

import (
	"context"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/danmaku"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/iptv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func mediaServers() []store.MountServer {
	l := []store.MountServer{
		{ID: "lab-jf", Name: "jellyfin", Protocol: "Jellyfin", Scheme: "http", Host: "127.0.0.1", Port: 18096, Username: "test", Password: "test123"},
		{ID: "lab-emby", Name: "emby", Protocol: "Emby", Scheme: "http", Host: "127.0.0.1", Port: 18196, Username: "test", Password: "test123"},
		{ID: "lab-plex", Name: "plex", Protocol: "Plex", Scheme: "http", Host: "127.0.0.1", Port: 13240, Username: "test", Password: "lab-plex-token"},
	}
	for i := range l {
		l[i] = vfs.NormalizeServer(l[i])
	}
	return l
}

func image(u string) error {
	b, err := get(u, 0, -1)
	if err == nil && len(b) < 500 {
		err = fmt.Errorf("only %d bytes", len(b))
	}
	return err
}

// mediaServer opens its home, films, a series, a detail page with its
// pictures, and reads the start and the end of a film.
func mediaServer(srv store.MountServer, gw string) {
	if r := vfs.TestServer(srv); !r.OK {
		bad(srv.Name, "connection test: %s %s", r.Message, r.Detail)
		return
	}
	home, err := vfs.MediaServerHome(srv, gw)
	if err != nil {
		bad(srv.Name, "home: %v", err)
		return
	}
	films, err := vfs.MediaServerItems(srv, gw, vfs.MSQuery{Types: []string{"Movie"}, Recursive: true, Limit: 100})
	if err != nil || len(films.Items) == 0 {
		bad(srv.Name, "films: %d, %v", len(films.Items), err)
		return
	}
	shows, err := vfs.MediaServerItems(srv, gw, vfs.MSQuery{Types: []string{"Series"}, Recursive: true, Limit: 100})
	if err != nil || len(shows.Items) == 0 {
		bad(srv.Name, "shows: %d, %v", len(shows.Items), err)
		return
	}
	posters, backdrops, episodes := 0, 0, 0
	for _, i := range append(append([]vfs.MSItem{}, films.Items...), shows.Items...) {
		if i.PosterURL != "" {
			posters++
		}
		if i.BackdropURL != "" {
			backdrops++
		}
	}
	for _, s := range shows.Items {
		seasons, err := vfs.MediaServerSeasons(srv, gw, s.ID)
		if err != nil {
			bad(srv.Name, "seasons of %s: %v", s.Name, err)
		}
		for _, se := range seasons {
			eps, err := vfs.MediaServerEpisodes(srv, gw, s.ID, se.ID)
			if err != nil {
				bad(srv.Name, "episodes of %s: %v", s.Name, err)
			}
			episodes += len(eps)
		}
	}
	for _, f := range films.Items {
		if f.PosterURL == "" {
			continue
		}
		if err := image(f.PosterURL); err != nil {
			bad(srv.Name, "poster of %s: %v", f.Name, err)
		}
		if d, err := vfs.MediaServerDetail(srv, gw, f.ID); err != nil || d.Name == "" {
			bad(srv.Name, "detail of %s: %v", f.Name, err)
		}
		break
	}
	good(srv.Name, "%d libraries, %d films, %d shows with %d episodes, %d posters, %d backdrops", len(home.Views), len(films.Items), len(shows.Items), episodes, posters, backdrops)

	// A film through the gateway.
	var stream string
	var size int64
	var look func(p string, depth int)
	look = func(p string, depth int) {
		if stream != "" || depth > 3 {
			return
		}
		l, err := vfs.ListDir(srv, gw, p)
		if err != nil {
			bad(srv.Name, "list %s: %v", p, err)
			return
		}
		for _, e := range l.Entries {
			if e.Media != nil && e.Media.StreamURL != "" && e.Media.SizeBytes > 1<<20 {
				stream, size = e.Media.StreamURL, e.Media.SizeBytes
				return
			}
			if e.Media == nil {
				look(e.Path, depth+1)
			}
		}
	}
	look("/", 0)
	if stream == "" {
		bad(srv.Name, "no film to read")
		return
	}
	for _, from := range []int64{0, size - 200000} {
		if b, err := get(stream, from, from+99999); err != nil || len(b) != 100000 {
			bad(srv.Name, "read at %d of %d: %d bytes, %v", from, size, len(b), err)
			return
		}
	}
	good(srv.Name, "a film read at its start and its end")
}

func live(dir string) {
	const name = "iptv"
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	m := iptv.NewManager(dir)
	s, err := m.SaveSource(ctx, iptv.Source{Name: "lab", URL: "http://127.0.0.1:18800/playlist.m3u"})
	if err == nil {
		err = m.Refresh(ctx, s.ID, true)
	}
	if err != nil {
		bad(name, "%v", err)
		return
	}
	now := time.Now().UnixMilli()
	guided := 0
	for _, c := range m.Channels() {
		on := false
		for _, p := range m.Guide(c.ID, now-86400000, 200) {
			on = on || (p.Start <= now && now < p.Stop)
		}
		if on {
			guided++
		}
		if strings.Contains(c.URL, "/off/") {
			continue
		}
		if err := image(c.Logo); err != nil {
			bad(name, "logo of %s: %v", c.Name, err)
		}
		if strings.HasSuffix(c.URL, ".m3u8") {
			b, err := get(c.URL, 0, -1)
			if err != nil {
				bad(name, "%s: %v", c.Name, err)
				continue
			}
			for _, l := range strings.Split(string(b), "\n") {
				if l == "" || l[0] == '#' {
					continue
				}
				base, _ := url.Parse(c.URL)
				ref, _ := base.Parse(l)
				seg, err := get(ref.String(), 0, -1)
				if err != nil || len(seg) < 100000 || len(seg)%188 != 0 || seg[0] != 0x47 {
					bad(name, "%s %s: %d bytes, %v", c.Name, l, len(seg), err)
				}
			}
			continue
		}
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, c.URL, nil)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			bad(name, "%s: %v", c.Name, err)
			continue
		}
		start := time.Now()
		n, err := io.CopyN(io.Discard, resp.Body, 600<<10)
		_ = resp.Body.Close()
		if err != nil {
			bad(name, "%s: %d bytes, %v", c.Name, n, err)
		} else {
			good(name, "%s: 600 KB of transport stream in %v", c.Name, time.Since(start).Round(100*time.Millisecond))
		}
	}
	good(name, "%d channels, %d with a programme on now, every HLS segment there", len(m.Channels()), guided)
}

func comments() {
	const name = "danmaku"
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	c := danmaku.Client{Base: "http://127.0.0.1:18900/token-lab"}
	l, err := c.Search(ctx, "葬送的芙莉莲")
	if err != nil || len(l) == 0 {
		bad(name, "search: %v %v", l, err)
		return
	}
	eps, err := c.EpisodesOf(ctx, l[0].Bangumi)
	if err != nil || danmaku.PickEpisode(eps, "", 3) == nil {
		bad(name, "episodes: %v %v", eps, err)
		return
	}
	m, err := c.MatchFile(ctx, "Sousou no Frieren S01E03", 420)
	if err != nil || m == nil || !strings.Contains(m.Episode, "3") {
		bad(name, "match: %+v %v", m, err)
		return
	}
	cs, err := c.Comments(ctx, m.EpisodeID)
	if err != nil || len(cs) < 1000 {
		bad(name, "comments: %d %v", len(cs), err)
		return
	}
	if _, err := (danmaku.Client{Base: "http://127.0.0.1:18900/other"}).Search(ctx, "x"); err != danmaku.ErrToken {
		bad(name, "a wrong token: %v", err)
	}
	if _, err := c.Search(ctx, "busy"); err != danmaku.ErrBusy {
		bad(name, "busy: %v", err)
	}
	good(name, "search, %d episodes, match %q, %d comments, errors", len(eps), m.Anime+" "+m.Episode, len(cs))
}

// discs reads every disc folder and image of the library.
func discs() {
	const name = "discs"
	read := func(rel string, d vfs.DiscFS) {
		info, err := vfs.ReadDisc(d)
		if err != nil {
			bad(name, "%s: %v", rel, err)
			return
		}
		var l []string
		for _, t := range info.Titles {
			l = append(l, fmt.Sprintf("%s %.1fs %d clips %d chapters %d streams", t.Playlist, t.Duration, len(t.Clips), len(t.Chapters), len(t.Streams)))
		}
		if len(info.Titles) != 2 || len(info.Titles[0].Clips) != 2 || len(info.Titles[0].Chapters) < 4 {
			bad(name, "%s: %s", rel, strings.Join(l, "; "))
			return
		}
		good(name, "%s: %s", rel, strings.Join(l, "; "))
	}
	_ = filepath.WalkDir(filepath.Join(media, "电影"), func(p string, e fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		rel, _ := filepath.Rel(media, p)
		if e.IsDir() && e.Name() == "BDMV" {
			read(rel, vfs.LocalDiscFS{Root: filepath.Dir(p)})
			return filepath.SkipDir
		}
		if strings.HasSuffix(p, ".iso") {
			f, err := os.Open(p)
			if err != nil {
				return nil
			}
			defer f.Close()
			u, err := vfs.OpenUDF(f)
			if err != nil {
				bad(name, "%s: %v", rel, err)
				return nil
			}
			read(rel, vfs.ISODiscFS{U: u})
		}
		return nil
	})
}
