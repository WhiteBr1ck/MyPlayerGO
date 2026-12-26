package vfs

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"runtime"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// Jellyfin and Emby share the MediaBrowser API.

var mbAuthHeader = mbDevice("")

// SetDevice tells the servers this computer from the user's others by id: a
// server keeps one session for a device, and two computers signed in as the
// same one end each other's. To be called before the first request.
func SetDevice(id string) { mbAuthHeader = mbDevice(id) }

func mbDevice(id string) string {
	name, dev := "Windows", "myplayergo-windows"
	switch runtime.GOOS {
	case "darwin":
		name, dev = "macOS", "myplayergo-macos"
	case "linux":
		name, dev = "Linux", "myplayergo-linux"
	case "ios":
		name, dev = "iOS", "myplayergo-ios"
	}
	if id != "" {
		dev += "-" + id
	}
	return fmt.Sprintf(`MediaBrowser Client="MyPlayerGO", Device="%s", DeviceId="%s", Version="1.0.0"`, name, dev)
}

type mbSession struct {
	token  string
	userID string
	at     time.Time
}

var mbSessions = struct {
	sync.Mutex
	m map[string]mbSession
}{m: map[string]mbSession{}}

var mbNames sync.Map // item id -> name, for breadcrumbs

func mbKey(srv store.MountServer) string {
	return strings.Join([]string{srv.ID, EndpointOf(srv).BaseURL(srv.Protocol), srv.Username, srv.Password}, "\x00")
}

func mbBase(srv store.MountServer) string { return EndpointOf(srv).BaseURL(srv.Protocol) }

// MediaServerInfo is what /System/Info/Public says.
type MediaServerInfo struct {
	ServerName  string `json:"ServerName"`
	Version     string `json:"Version"`
	ProductName string `json:"ProductName"`
	ID          string `json:"Id"`
}

func mbPublicInfoWith(hc *http.Client, srv store.MountServer) (MediaServerInfo, error) {
	var info MediaServerInfo
	req, err := http.NewRequest("GET", mbBase(srv)+"/System/Info/Public", nil)
	if err != nil {
		return info, userErr(i18n.T("vfs.err.badAddress"), err)
	}
	resp, err := hc.Do(req)
	if err != nil {
		return info, Humanize(err, EndpointOf(srv).Port)
	}
	defer resp.Body.Close()
	if resp.StatusCode == 404 {
		return info, &UserError{Message: i18n.T("vfs.err.notProtocolServer", srv.Protocol), Detail: "HTTP 404"}
	}
	if resp.StatusCode == 403 {
		return info, refusedErr(resp)
	}
	if resp.StatusCode >= 400 {
		return info, httpStatusErr(resp.StatusCode, srv.Protocol)
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&info); err != nil {
		return info, userErr(i18n.T("vfs.err.notProtocolServer", srv.Protocol), err)
	}
	return info, nil
}

// mbSignIns holds a lock for each account. A server ends a device's session
// when the device signs in again, so requests that need one at the same time
// wait for a single sign-in: each for itself, they ended one another's.
var mbSignIns sync.Map // mbKey -> *sync.Mutex

// mbAuth is the account's session, signed in if there is none; force signs in
// again.
func mbAuth(srv store.MountServer, force bool) (mbSession, error) {
	began := time.Now()
	return mbSignIn(srv, func(s mbSession) bool {
		return !force && time.Since(s.at) < 12*time.Hour || s.at.After(began)
	})
}

// mbAuthAfter is a session after the server refused the token refused: a new
// one, unless someone else has signed in since.
func mbAuthAfter(srv store.MountServer, refused string) (mbSession, error) {
	return mbSignIn(srv, func(s mbSession) bool {
		return s.token != refused && time.Since(s.at) < 12*time.Hour
	})
}

// mbSignIn signs in, unless there is a session that good takes.
func mbSignIn(srv store.MountServer, good func(mbSession) bool) (_ mbSession, failed error) {
	key := mbKey(srv)
	cached := func() (mbSession, bool) {
		mbSessions.Lock()
		defer mbSessions.Unlock()
		s, ok := mbSessions.m[key]
		return s, ok && good(s)
	}
	s, ok := cached()
	if ok {
		return s, nil
	}
	l, _ := mbSignIns.LoadOrStore(key, &sync.Mutex{})
	asked := time.Now()
	l.(*sync.Mutex).Lock()
	defer l.(*sync.Mutex).Unlock()
	if s, ok = cached(); ok {
		return s, nil
	}
	if err := mbFailedSince(key, asked); err != nil { // iOS (hostlogin.go)
		return mbSession{}, err
	}
	defer func() { mbNoteFailed(key, failed) }()
	base := mbBase(srv)
	if srv.Username == "" && srv.Password != "" {
		// An API key: find a user to browse as.
		s = mbSession{token: srv.Password, at: time.Now()}
		var users []struct {
			ID     string `json:"Id"`
			Policy struct {
				IsAdministrator bool `json:"IsAdministrator"`
			} `json:"Policy"`
		}
		if err := mbGetJSON(srv, s, base+"/Users", &users); err != nil {
			return mbSession{}, err
		}
		for _, u := range users {
			if s.userID == "" || u.Policy.IsAdministrator {
				s.userID = u.ID
				if u.Policy.IsAdministrator {
					break
				}
			}
		}
	} else {
		payload, _ := json.Marshal(map[string]string{"Username": srv.Username, "Pw": srv.Password})
		req, err := http.NewRequest("POST", base+"/Users/AuthenticateByName", bytes.NewReader(payload))
		if err != nil {
			return mbSession{}, userErr(i18n.T("vfs.err.badAddress"), err)
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Emby-Authorization", mbAuthHeader)
		req.Header.Set("Authorization", mbAuthHeader)
		resp, err := clientFor(srv).Do(req)
		if err != nil {
			return mbSession{}, Humanize(err, EndpointOf(srv).Port)
		}
		defer resp.Body.Close()
		if resp.StatusCode == 403 {
			return mbSession{}, refusedErr(resp)
		}
		if resp.StatusCode >= 400 {
			return mbSession{}, httpStatusErr(resp.StatusCode, srv.Protocol)
		}
		var out struct {
			AccessToken string `json:"AccessToken"`
			User        struct {
				ID string `json:"Id"`
			} `json:"User"`
		}
		if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
			return mbSession{}, userErr(i18n.T("vfs.err.badLoginData"), err)
		}
		s = mbSession{token: out.AccessToken, userID: out.User.ID, at: time.Now()}
	}
	mbSessions.Lock()
	mbSessions.m[key] = s
	mbSessions.Unlock()
	return s, nil
}

func mbGetJSON(srv store.MountServer, s mbSession, endpoint string, dst any) error {
	return mbGetJSONCtx(context.Background(), srv, s, endpoint, dst)
}

func mbGetJSONCtx(ctx context.Context, srv store.MountServer, s mbSession, endpoint string, dst any) error {
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return userErr(i18n.T("vfs.err.badAddress"), err)
	}
	req.Header.Set("X-Emby-Token", s.token)
	req.Header.Set("X-Emby-Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
	req.Header.Set("Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
	resp, err := clientFor(srv).Do(req)
	if err != nil {
		return Humanize(err, EndpointOf(srv).Port)
	}
	defer resp.Body.Close()
	if resp.StatusCode == 403 {
		return &UserError{Message: i18n.T("vfs.err.accessDenied"), Detail: statusSaid(resp)}
	}
	if resp.StatusCode >= 400 {
		return httpStatusErr(resp.StatusCode, srv.Protocol)
	}
	return json.NewDecoder(resp.Body).Decode(dst)
}

// mbCall runs fn with a session, logging in again once if the token was
// revoked.
func mbCall(srv store.MountServer, fn func(s mbSession) error) error {
	s, err := mbAuth(srv, false)
	if err != nil {
		return err
	}
	err = fn(s)
	if ue, ok := err.(*UserError); ok && strings.Contains(ue.Detail, "401") {
		if s, err = mbAuthAfter(srv, s.token); err != nil {
			return err
		}
		return fn(s)
	}
	return err
}

type mbItem struct {
	ID             string `json:"Id"`
	Name           string `json:"Name"`
	OriginalTitle  string `json:"OriginalTitle"`
	ProductionYear int    `json:"ProductionYear"`
	Type           string `json:"Type"`
	CollectionType string `json:"CollectionType"`
	IsFolder       bool   `json:"IsFolder"`
	Path           string `json:"Path"`
	RunTimeTicks   int64  `json:"RunTimeTicks"`
	ChildCount     int    `json:"ChildCount"`
	IndexNumber    int    `json:"IndexNumber"`
	SeriesName     string `json:"SeriesName"`
	ParentIndex    int    `json:"ParentIndexNumber"`
	ImageTags      struct {
		Primary string `json:"Primary"`
		Thumb   string `json:"Thumb"`
		Logo    string `json:"Logo"`
	} `json:"ImageTags"`
	BackdropImageTags       []string `json:"BackdropImageTags"`
	ParentBackdropImageTags []string `json:"ParentBackdropImageTags"`
	ParentBackdropItemID    string   `json:"ParentBackdropItemId"`
	DateCreated             string   `json:"DateCreated"`
	UserData                struct {
		PlaybackPositionTicks int64   `json:"PlaybackPositionTicks"`
		PlayedPercentage      float64 `json:"PlayedPercentage"`
		Played                bool    `json:"Played"`
		IsFavorite            bool    `json:"IsFavorite"`
		UnplayedItemCount     int     `json:"UnplayedItemCount"`
	} `json:"UserData"`
	MediaSources []struct {
		ID        string `json:"Id"`
		Size      int64  `json:"Size"`
		Container string `json:"Container"`
		Bitrate   int64  `json:"Bitrate"`
		Path      string `json:"Path"`
		VideoType string `json:"VideoType"`
		Protocol  string `json:"Protocol"`
	} `json:"MediaSources"`
}

const mbFields = "Path,MediaSources,OriginalTitle,ProductionYear,ChildCount,UserData,RunTimeTicks"

func (it mbItem) playable() bool {
	switch it.Type {
	case "Movie", "Episode", "Video", "MusicVideo", "Trailer":
		return true
	}
	return !it.IsFolder && it.Type != "Series" && it.Type != "Season" && it.Type != "BoxSet"
}

func mbToMedia(srv store.MountServer, gatewayBase string, s mbSession, it mbItem) MediaItem {
	var size int64
	var br float64
	container := ""
	if len(it.MediaSources) > 0 {
		size = it.MediaSources[0].Size
		br = float64(it.MediaSources[0].Bitrate) / 1_000_000.0
		container = it.MediaSources[0].Container
	}
	sourceID := ""
	if len(it.MediaSources) > 0 {
		sourceID = it.MediaSources[0].ID
	}
	stream := mbStreamURL(srv, s, it.ID, sourceID)
	for _, ms := range it.MediaSources {
		noteSource(srv, it.ID, ms.ID, it.Path, ms.Path, ms.Container, ms.Protocol)
	}
	src := it.Path
	if src == "" {
		src = it.Name + "." + container
	}
	m := BuildMediaItemFromPath(src, it.Name, size, srv.ID, "", stream, false)
	// A disc as the version that plays (the first) is one, whatever the
	// item's own path says (a film with an ISO and an MP4 version).
	if len(it.MediaSources) > 0 {
		m.HasBlurayMenu = mbDiscSource(it.MediaSources[0].VideoType, it.MediaSources[0].Path)
		if !m.HasBlurayMenu && (m.Container == "ISO" || m.Container == "BDMV") && container != "" {
			m.Container = strings.ToUpper(container)
		}
	}
	m.ID = fmt.Sprintf("%s-%s", srv.ID, it.ID)
	m.Title = it.Name
	if it.Type == "Episode" && it.SeriesName != "" {
		m.Kind = "series"
		m.EpisodeLabel = fmt.Sprintf("S%02dE%02d", it.ParentIndex, it.IndexNumber)
		m.OriginalTitle = it.SeriesName
	} else if it.OriginalTitle != "" {
		m.OriginalTitle = it.OriginalTitle
	}
	if it.ProductionYear > 0 {
		m.Year = it.ProductionYear
	}
	if it.RunTimeTicks > 0 {
		m.DurationSec = int(it.RunTimeTicks / 10_000_000)
		if it.UserData.PlaybackPositionTicks > 0 {
			m.Progress = float64(it.UserData.PlaybackPositionTicks) / float64(it.RunTimeTicks)
		}
	}
	if br > 0 {
		m.BitrateMbps = br
	}
	if it.ImageTags.Primary != "" {
		m.PosterURL = mbPoster(srv, gatewayBase, s, it.ID, it.ImageTags.Primary)
	}
	switch {
	case it.Type == "Episode" && it.ImageTags.Primary != "":
		// An episode's own still (16:9) beats the series' backdrop.
		m.BackdropURL = mbImage(srv, gatewayBase, s, it.ID, "Primary", it.ImageTags.Primary) + "&w=720"
	case len(it.BackdropImageTags) > 0:
		m.BackdropURL = mbImage(srv, gatewayBase, s, it.ID, "Backdrop", it.BackdropImageTags[0])
	case len(it.ParentBackdropImageTags) > 0 && it.ParentBackdropItemID != "":
		m.BackdropURL = mbImage(srv, gatewayBase, s, it.ParentBackdropItemID, "Backdrop", it.ParentBackdropImageTags[0])
	case it.ImageTags.Thumb != "":
		m.BackdropURL = mbImage(srv, gatewayBase, s, it.ID, "Thumb", it.ImageTags.Thumb)
	}
	if t, err := time.Parse(time.RFC3339Nano, it.DateCreated); err == nil {
		m.ModTime = t.UnixMilli()
	}
	m.RemoteID = it.ID
	m.Watched = it.UserData.Played
	return m
}

// mbImage is one of an item's images through the gateway's image proxy. The
// tag names the picture's version: servers answer faster with it, and a new
// picture gets a new address.
func mbImage(srv store.MountServer, gatewayBase string, s mbSession, id, kind, tag string) string {
	return mbPoster(srv, gatewayBase, s, id, tag) + "&type=" + url.QueryEscape(kind)
}

func mbPoster(srv store.MountServer, gatewayBase string, s mbSession, id, tag string) string {
	u := fmt.Sprintf("%s/proxy/image/%s/%s?token=%s", gatewayBase, url.PathEscape(srv.ID), url.PathEscape(id), url.QueryEscape(s.token))
	if tag != "" {
		u += "&tag=" + url.QueryEscape(tag)
	}
	return u
}

// listMediaServer browses "/" (libraries) and "/<id>/<id>…" (folders,
// series, seasons) of a Jellyfin/Emby server.
func listMediaServer(srv store.MountServer, gatewayBase, p string) ([]Entry, []Crumb, error) {
	segs := []string{}
	for _, s := range strings.Split(strings.Trim(p, "/"), "/") {
		if s != "" {
			segs = append(segs, s)
		}
	}
	var out []Entry
	var crumbs []Crumb
	err := mbCall(srv, func(s mbSession) error {
		out = out[:0]
		base := mbBase(srv)
		crumbs = []Crumb{{Name: srv.Name, Path: "/"}}
		acc := ""
		for _, id := range segs {
			acc += "/" + id
			name, _ := mbNames.Load(id)
			n, _ := name.(string)
			if n == "" {
				// Opened directly (history, restart): ask the server.
				var it mbItem
				if mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/%s", base, s.userID, url.PathEscape(id)), &it) == nil && it.Name != "" {
					n = it.Name
					mbNames.Store(id, n)
				} else {
					n = "…"
				}
			}
			crumbs = append(crumbs, Crumb{Name: n, Path: acc})
		}
		var resp struct {
			Items []mbItem `json:"Items"`
		}
		if len(segs) == 0 {
			if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Views", base, s.userID), &resp); err != nil {
				return err
			}
			for _, it := range resp.Items {
				mbNames.Store(it.ID, it.Name)
				e := Entry{Name: it.Name, Path: "/" + it.ID, Kind: "library", ChildCount: it.ChildCount}
				if it.ImageTags.Primary != "" {
					e.PosterURL = mbPoster(srv, gatewayBase, s, it.ID, it.ImageTags.Primary)
				}
				out = append(out, e)
			}
			return nil
		}
		parent := segs[len(segs)-1]
		q := url.Values{}
		q.Set("ParentId", parent)
		q.Set("Fields", mbFields)
		q.Set("SortBy", "IsFolder,SortName")
		q.Set("SortOrder", "Ascending")
		q.Set("ImageTypeLimit", "1")
		q.Set("EnableImageTypes", "Primary")
		q.Set("Limit", "800")
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items?%s", base, s.userID, q.Encode()), &resp); err != nil {
			return err
		}
		for _, it := range resp.Items {
			mbNames.Store(it.ID, it.Name)
			child := strings.TrimRight(p, "/") + "/" + it.ID
			if it.playable() {
				m := mbToMedia(srv, gatewayBase, s, it)
				out = append(out, Entry{Name: it.Name, Path: child, Kind: "video", Size: m.SizeBytes, Year: it.ProductionYear, PosterURL: m.PosterURL, Media: &m})
				continue
			}
			kind := "folder"
			switch it.Type {
			case "Series":
				kind = "series"
			case "Season":
				kind = "season"
			}
			e := Entry{Name: it.Name, Path: child, Kind: kind, Year: it.ProductionYear, ChildCount: it.ChildCount}
			if it.ImageTags.Primary != "" {
				e.PosterURL = mbPoster(srv, gatewayBase, s, it.ID, it.ImageTags.Primary)
			}
			out = append(out, e)
		}
		return nil
	})
	if err != nil {
		return nil, nil, err
	}
	return out, crumbs, nil
}

// scanMediaServer lists the newest films and episodes of each library (or
// folder) the user added to the home page, tagged with its name.
func scanMediaServer(srv store.MountServer, gatewayBase string, roots []string) ([]MediaItem, error) {
	var items []MediaItem
	err := mbCall(srv, func(s mbSession) error {
		items = items[:0]
		base := mbBase(srv)
		for _, root := range roots {
			segs := strings.Split(strings.Trim(root, "/"), "/")
			parent := segs[len(segs)-1]
			if parent == "" {
				continue
			}
			name := mbName(srv, s, parent)
			q := url.Values{}
			q.Set("ParentId", parent)
			q.Set("IncludeItemTypes", "Movie,Episode,Video")
			q.Set("Recursive", "true")
			q.Set("Limit", "120")
			q.Set("Fields", mbFields+",DateCreated")
			q.Set("SortBy", "DateCreated")
			q.Set("SortOrder", "Descending")
			q.Set("ImageTypeLimit", "1")
			q.Set("EnableImageTypes", "Primary,Backdrop,Thumb")
			var resp struct {
				Items []mbItem `json:"Items"`
			}
			if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items?%s", base, s.userID, q.Encode()), &resp); err != nil {
				return err
			}
			for _, it := range resp.Items {
				m := mbToMedia(srv, gatewayBase, s, it)
				m.Library = name
				m.LibraryPath = root
				items = append(items, m)
			}
		}
		return nil
	})
	if items == nil {
		items = []MediaItem{}
	}
	return items, err
}

// mbName is an item's name, from the breadcrumb cache or the server.
func mbName(srv store.MountServer, s mbSession, id string) string {
	if v, ok := mbNames.Load(id); ok {
		if n, _ := v.(string); n != "" {
			return n
		}
	}
	var it mbItem
	if mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/%s", mbBase(srv), s.userID, url.PathEscape(id)), &it) == nil && it.Name != "" {
		mbNames.Store(id, it.Name)
		return it.Name
	}
	return srv.Name
}

// ListEmbyJellyfin lists recent films and episodes for the library wall.
func ListEmbyJellyfin(srv store.MountServer, gatewayBase string) ([]MediaItem, error) {
	var items []MediaItem
	err := mbCall(srv, func(s mbSession) error {
		items = items[:0]
		q := url.Values{}
		q.Set("IncludeItemTypes", "Movie,Episode")
		q.Set("Recursive", "true")
		q.Set("Limit", "160")
		q.Set("Fields", mbFields)
		q.Set("SortBy", "DateCreated")
		q.Set("SortOrder", "Descending")
		q.Set("ImageTypeLimit", "1")
		var resp struct {
			Items []mbItem `json:"Items"`
		}
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items?%s", mbBase(srv), s.userID, q.Encode()), &resp); err != nil {
			return err
		}
		for _, it := range resp.Items {
			items = append(items, mbToMedia(srv, gatewayBase, s, it))
		}
		return nil
	})
	return items, err
}

// MediaServerToken returns a valid token for the gateway's image proxy and
// for progress reports.
func MediaServerToken(srv store.MountServer) (token, userID string, err error) {
	if srv.Protocol == "Plex" {
		if srv.Password == "" {
			return "", "", plexNeedLogin()
		}
		return srv.Password, "", nil
	}
	s, err := mbAuth(srv, false)
	return s.token, s.userID, err
}

// RefreshMediaServerToken signs in again (the token was refused).
func RefreshMediaServerToken(srv store.MountServer) (string, error) {
	if srv.Protocol == "Plex" {
		return srv.Password, nil
	}
	s, err := mbAuth(srv, true)
	return s.token, err
}

// PlayState is what a playback report tells a media server.
type PlayState string

const (
	PlayStarted  PlayState = "start"
	PlayProgress PlayState = "timeupdate"
	PlayPaused   PlayState = "pause"
	PlayResumed  PlayState = "unpause"
	PlayStopped  PlayState = "stopped"
)

// ReportPlayback tells a media server where playback is and whether it is
// paused or over, so the server's resume point, "watched" state and list of
// what is playing follow MyPlayerGO.
func ReportPlayback(srv store.MountServer, itemID string, positionSec float64, state PlayState) error {
	if srv.Protocol == "Plex" {
		return plexReport(srv, itemID, positionSec, state)
	}
	return mbCall(srv, func(s mbSession) error {
		endpoint := "/Sessions/Playing/Progress"
		body := map[string]any{
			"ItemId":        itemID,
			"PositionTicks": int64(positionSec * 10_000_000),
			"CanSeek":       true,
			"PlayMethod":    "DirectStream",
		}
		if v, ok := mbPlays.Load(mbPlayKey(srv, itemID)); ok {
			p := v.(mbPlay)
			if p.source != "" {
				body["MediaSourceId"] = p.source
			}
			if p.session != "" {
				body["PlaySessionId"] = p.session
			}
		}
		switch state {
		case PlayStopped:
			endpoint = "/Sessions/Playing/Stopped"
		case PlayStarted: // the server's session has nothing playing before
			endpoint = "/Sessions/Playing"
			body["IsPaused"] = false
		default:
			body["IsPaused"] = state == PlayPaused
			body["EventName"] = string(state)
		}
		payload, _ := json.Marshal(body)
		req, err := http.NewRequest("POST", mbBase(srv)+endpoint, bytes.NewReader(payload))
		if err != nil {
			return err
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("X-Emby-Token", s.token)
		req.Header.Set("X-Emby-Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
		req.Header.Set("Authorization", mbAuthHeader+`, Token="`+s.token+`"`)
		resp, err := clientFor(srv).Do(req)
		if err != nil {
			return err
		}
		resp.Body.Close()
		if resp.StatusCode >= 400 {
			return httpStatusErr(resp.StatusCode, srv.Protocol)
		}
		return nil
	})
}
