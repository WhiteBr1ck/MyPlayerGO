package vfs

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// A media server hands out a film's file as it is; the subtitles lying next
// to it have addresses of their own, which only its item names.

// ServerSub is a subtitle file next to a film on a media server.
type ServerSub struct {
	// Index is Jellyfin's and Emby's number for it, Key Plex's address.
	Index int
	Key   string
	// Name is the file's name, or what the server calls it, with Ext.
	Name string
	// Suffix is what the name has after the film's (".zh.ass").
	Suffix  string
	Ext     string // with its dot
	Lang    string
	Default bool
	Forced  bool
	// item and source are what it was listed under.
	item, source string
}

const serverSubMax = 64 << 20

// serverSubExt is the kind of file for a codec's name; "" for one that
// can't be had as a file (VobSub needs two).
func serverSubExt(codec string) string {
	switch strings.ToLower(codec) {
	case "ass":
		return ".ass"
	case "ssa":
		return ".ssa"
	case "srt", "subrip", "text":
		return ".srt"
	case "vtt", "webvtt":
		return ".vtt"
	case "sup", "pgs", "pgssub", "hdmv_pgs_subtitle":
		return ".sup"
	}
	return ""
}

func fileName(p string) string { return p[strings.LastIndexAny(p, `/\`)+1:] }

func cutExt(n string) string {
	if i := strings.LastIndexByte(n, '.'); i > 0 {
		return n[:i]
	}
	return n
}

// named fills in Name and Suffix: file is the subtitle's path on the server
// ("" unknown), video the film's.
func (s *ServerSub) named(file, video, title string) {
	base := cutExt(fileName(video))
	if file != "" {
		n := cutExt(fileName(file))
		s.Name = n + s.Ext
		if base != "" && len(n) >= len(base) && strings.EqualFold(n[:len(base)], base) {
			s.Suffix = n[len(base):] + s.Ext
			if strings.HasPrefix(s.Suffix, ".") {
				return
			}
		}
	}
	if title == "" {
		title = s.Lang
	}
	if s.Name == "" {
		s.Name = strings.TrimSpace(title+" ") + s.Ext
		if title == "" {
			s.Name = base + s.Ext
		}
	}
	s.Suffix = fmt.Sprintf(".%d", s.Index)
	if s.Lang != "" {
		s.Suffix += "." + s.Lang
	}
	s.Suffix += s.Ext
}

// MediaServerSubs lists the subtitle files next to an item's version
// (sourceID "": the first).
func MediaServerSubs(srv store.MountServer, itemID, sourceID string) ([]ServerSub, error) {
	if srv.Protocol == "Plex" {
		return plexSubs(srv, itemID, sourceID)
	}
	var out []ServerSub
	err := mbCall(srv, func(s mbSession) error {
		var it struct {
			MediaSources []struct {
				ID           string `json:"Id"`
				Path         string `json:"Path"`
				MediaStreams []struct {
					Type         string `json:"Type"`
					Index        int    `json:"Index"`
					Codec        string `json:"Codec"`
					Path         string `json:"Path"`
					Title        string `json:"Title"`
					DisplayTitle string `json:"DisplayTitle"`
					Language     string `json:"Language"`
					IsDefault    bool   `json:"IsDefault"`
					IsForced     bool   `json:"IsForced"`
					IsExternal   bool   `json:"IsExternal"`
				} `json:"MediaStreams"`
			} `json:"MediaSources"`
		}
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/%s?Fields=MediaSources,MediaStreams", mbBase(srv), s.userID, url.PathEscape(itemID)), &it); err != nil {
			return err
		}
		out = nil
		for _, src := range it.MediaSources {
			if sourceID != "" && !strings.EqualFold(src.ID, sourceID) && len(it.MediaSources) > 1 {
				continue
			}
			for _, st := range src.MediaStreams {
				ext := serverSubExt(st.Codec)
				if st.Type != "Subtitle" || !st.IsExternal || ext == "" {
					continue
				}
				sub := ServerSub{Index: st.Index, Ext: ext, Lang: st.Language, Default: st.IsDefault, Forced: st.IsForced, item: itemID, source: src.ID}
				title := st.Title
				if title == "" {
					title = st.DisplayTitle
				}
				sub.named(st.Path, src.Path, title)
				out = append(out, sub)
			}
			break
		}
		return nil
	})
	return out, err
}

func plexSubs(srv store.MountServer, id, sourceID string) ([]ServerSub, error) {
	m, err := plexMeta(srv, id, "")
	if err != nil {
		return nil, err
	}
	var out []ServerSub
	for _, md := range m.Media {
		if sourceID != "" && string(md.ID) != sourceID && len(m.Media) > 1 {
			continue
		}
		for _, p := range md.Part {
			for _, st := range p.Stream {
				ext := serverSubExt(st.Codec)
				if st.StreamType != 3 || !strings.HasPrefix(st.Key, "/") || ext == "" {
					continue
				}
				sub := ServerSub{Index: len(out), Key: st.Key, Ext: ext, Lang: st.LanguageCode, Default: bool(st.Default), Forced: bool(st.Forced), item: id}
				sub.named("", p.File, firstNonEmptyStr(st.Title, st.ExtendedDisplayTitle, st.DisplayTitle))
				out = append(out, sub)
			}
			break
		}
		break
	}
	return out, nil
}

// ReadServerSub downloads one that MediaServerSubs listed.
func ReadServerSub(ctx context.Context, srv store.MountServer, sub ServerSub) ([]byte, error) {
	if srv.Protocol == "Plex" {
		return readSub(ctx, srv, plexStreamURL(srv, sub.Key))
	}
	var b []byte
	err := mbCall(srv, func(s mbSession) (err error) {
		b, err = readSub(ctx, srv, fmt.Sprintf("%s/Videos/%s/%s/Subtitles/%d/Stream%s?api_key=%s", mbBase(srv),
			url.PathEscape(sub.item), url.PathEscape(sub.source), sub.Index, sub.Ext, url.QueryEscape(s.token)))
		return err
	})
	return b, err
}

func readSub(ctx context.Context, srv store.MountServer, addr string) ([]byte, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, addr, nil)
	if err != nil {
		return nil, err
	}
	if srv.Protocol != "Plex" {
		req.Header.Set("X-Emby-Authorization", mbAuthHeader)
	}
	resp, err := streamClientFor(srv).Do(req)
	if err != nil {
		return nil, Humanize(err, EndpointOf(srv).Port)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return nil, httpStatusErr(resp.StatusCode, srv.Protocol)
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, serverSubMax+1))
	if err != nil {
		return nil, err
	}
	if len(b) == 0 || len(b) > serverSubMax {
		return nil, fmt.Errorf("subtitle of %d bytes", len(b))
	}
	return b, nil
}

// StreamVersion is the item and version a stream address of Jellyfin or
// Emby plays ("" for other addresses).
func StreamVersion(stream string) (item, source string) { return mbStreamIDs(stream) }
