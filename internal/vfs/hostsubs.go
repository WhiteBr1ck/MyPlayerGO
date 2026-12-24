//go:build ios || hosttest

package vfs

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// A film of a media server is played from its stream address: what lies
// beside it on the server's disk is only known to the server, which lists it
// among the item's streams and hands each out by itself.

// HostSub is a subtitle file beside an item of a media server.
type HostSub struct {
	// Key opens it with OpenHostSub.
	Key string
	// Order: its place among the external subtitles the item's page lists.
	Order    int
	Name     string // as the file is called
	Format   string // srt, ass, vtt, sup
	Language string
	Forced   bool
	Impaired bool
}

// hostSubFormat is the form a subtitle is asked for in ("" for one the
// player has no use for alone: VobSub is two files).
func hostSubFormat(codec string) string {
	switch strings.ToLower(codec) {
	case "ass", "ssa":
		return "ass"
	case "vtt", "webvtt":
		return "vtt"
	case "pgssub", "pgs", "sup", "hdmv_pgs_subtitle":
		return "sup"
	case "dvdsub", "vobsub", "dvd_subtitle", "idx", "dvbsub", "dvb_subtitle":
		return ""
	}
	return "srt"
}

func hostSubName(file, title, format string) string {
	if i := strings.LastIndexAny(file, `/\`); i >= 0 {
		file = file[i+1:]
	}
	return firstNonEmptyStr(file, title, "subtitle."+format)
}

// HostItemSubs lists the subtitle files beside an item: of the version
// stream plays, or of its first.
func HostItemSubs(srv store.MountServer, itemID, stream string) ([]HostSub, error) {
	if srv.Protocol == "Plex" {
		return plexItemSubs(srv, itemID, stream)
	}
	item, source := mbStreamIDs(stream)
	itemID = firstNonEmptyStr(item, itemID)
	if itemID == "" {
		return nil, nil
	}
	var it struct {
		MediaSources []struct {
			ID           string `json:"Id"`
			MediaStreams []struct {
				mbStream
				Path              string `json:"Path"`
				IsHearingImpaired bool   `json:"IsHearingImpaired"`
			} `json:"MediaStreams"`
		} `json:"MediaSources"`
	}
	err := mbCall(srv, func(s mbSession) error {
		return mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/%s?Fields=MediaSources,MediaStreams", mbBase(srv), url.PathEscape(s.userID), url.PathEscape(itemID)), &it)
	})
	if err != nil || len(it.MediaSources) == 0 {
		return nil, err
	}
	src := it.MediaSources[0]
	for _, m := range it.MediaSources {
		if m.ID == source {
			src = m
		}
	}
	var out []HostSub
	n := -1
	for _, st := range src.MediaStreams {
		if st.Type != "Subtitle" || !st.IsExternal {
			continue
		}
		n++
		f := hostSubFormat(st.Codec)
		if f == "" {
			continue
		}
		out = append(out, HostSub{Key: fmt.Sprintf("%s/%s/%d", itemID, src.ID, st.Index), Order: n, Name: hostSubName(st.Path, firstNonEmptyStr(st.Title, st.DisplayTitle), f),
			Format: f, Language: st.Language, Forced: st.IsForced, Impaired: st.IsHearingImpaired})
	}
	return out, nil
}

func plexItemSubs(srv store.MountServer, itemID, stream string) ([]HostSub, error) {
	if itemID == "" {
		return nil, nil
	}
	m, err := plexMeta(srv, itemID, "")
	if err != nil {
		return nil, err
	}
	var part *pxPart
	for i := range m.Media {
		for j := range m.Media[i].Part {
			p := &m.Media[i].Part[j]
			if part == nil || p.Key != "" && strings.Contains(stream, p.Key+"?") {
				part = p
			}
		}
	}
	if part == nil {
		return nil, nil
	}
	var out []HostSub
	n := -1
	for _, st := range part.Stream {
		if st.StreamType != 3 || st.Key == "" {
			continue
		}
		n++
		f := hostSubFormat(st.Codec)
		if f == "" {
			continue
		}
		out = append(out, HostSub{Key: st.Key, Order: n, Name: firstNonEmptyStr(st.Title, st.ExtendedDisplayTitle, st.DisplayTitle, "subtitle."+f), Format: f, Language: st.LanguageCode, Forced: bool(st.Forced)})
	}
	return out, nil
}

var (
	mbSubKey   = regexp.MustCompile(`^([0-9A-Za-z_-]+)/([0-9A-Za-z_-]+)/([0-9]+)$`)
	plexSubKey = regexp.MustCompile(`^/library/streams/[0-9]+(\.[a-z]+)?$`)
)

// OpenHostSub reads a subtitle HostItemSubs listed.
func OpenHostSub(ctx context.Context, srv store.MountServer, key, format string) (io.ReadCloser, error) {
	var body io.ReadCloser
	get := func(target string, sign func(*http.Request)) error {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
		if err != nil {
			return err
		}
		sign(req)
		resp, err := clientFor(srv).Do(req)
		if err != nil {
			return Humanize(err, EndpointOf(srv).Port)
		}
		if resp.StatusCode >= 400 {
			resp.Body.Close()
			return httpStatusErr(resp.StatusCode, srv.Protocol)
		}
		body = resp.Body
		return nil
	}
	if srv.Protocol == "Plex" {
		if !plexSubKey.MatchString(key) {
			return nil, fmt.Errorf("not a subtitle: %q", key)
		}
		err := get(plexBase(srv)+key, func(r *http.Request) { plexHeaders(r, srv.Password) })
		return body, err
	}
	k := mbSubKey.FindStringSubmatch(key)
	if k == nil || hostSubFormat(format) != format {
		return nil, fmt.Errorf("not a subtitle: %q", key)
	}
	err := mbCall(srv, func(s mbSession) error {
		return get(fmt.Sprintf("%s/Videos/%s/%s/Subtitles/%s/Stream.%s", mbBase(srv), k[1], k[2], k[3], format), func(r *http.Request) {
			r.Header.Set("X-Emby-Token", s.token)
			r.Header.Set("X-Emby-Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
			r.Header.Set("Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
		})
	})
	return body, err
}
