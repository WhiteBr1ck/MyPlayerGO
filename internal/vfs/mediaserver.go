package vfs

import (
	"context"
	"fmt"
	"net/http"
	"net/url"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// The media-server side of MyPlayerGO: Jellyfin and Emby browsed through
// their own API (home rows, libraries, series, user data), not as folders.

// MSItem is one item of a media server, as the pages show it.
type MSItem struct {
	ID             string   `json:"id"`
	ServerID       string   `json:"serverId"`
	Type           string   `json:"type"` // Movie Series Season Episode BoxSet CollectionFolder Folder Video
	CollectionType string   `json:"collectionType,omitempty"`
	Name           string   `json:"name"`
	OriginalTitle  string   `json:"originalTitle,omitempty"`
	Year           int      `json:"year,omitempty"`
	Overview       string   `json:"overview,omitempty"`
	Genres         []string `json:"genres"`
	PosterURL      string   `json:"posterUrl,omitempty"`
	BackdropURL    string   `json:"backdropUrl,omitempty"`
	ThumbURL       string   `json:"thumbUrl,omitempty"`
	LogoURL        string   `json:"logoUrl,omitempty"`
	Rating         float64  `json:"rating,omitempty"`
	OfficialRating string   `json:"officialRating,omitempty"`
	RuntimeSec     int      `json:"runtimeSec,omitempty"`
	PositionSec    int      `json:"positionSec,omitempty"`
	Played         bool     `json:"played"`
	Favorite       bool     `json:"favorite"`
	UnplayedCount  int      `json:"unplayedCount,omitempty"`
	ChildCount     int      `json:"childCount,omitempty"`
	SeriesID       string   `json:"seriesId,omitempty"`
	SeriesName     string   `json:"seriesName,omitempty"`
	SeasonID       string   `json:"seasonId,omitempty"`
	SeasonName     string   `json:"seasonName,omitempty"`
	Index          int      `json:"index,omitempty"`
	ParentIndex    int      `json:"parentIndex,omitempty"`
	EpisodeLabel   string   `json:"episodeLabel,omitempty"`
	PremiereDate   string   `json:"premiereDate,omitempty"`
	DateCreated    int64    `json:"dateCreated,omitempty"`
	Status         string   `json:"status,omitempty"`
	// ItemCount and EpisodeCount: what a library or a series holds.
	ItemCount    int        `json:"itemCount,omitempty"`
	EpisodeCount int        `json:"episodeCount,omitempty"`
	Media        *MediaItem `json:"media,omitempty"`
}

// MSUser is the signed-in user of a media server.
type MSUser struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	AvatarURL string `json:"avatarUrl,omitempty"`
	IsAdmin   bool   `json:"isAdmin"`
}

// MSShelf is a row of the home page.
type MSShelf struct {
	View  MSItem   `json:"view"`
	Items []MSItem `json:"items"`
}

// MSHome is everything a media server's home page shows.
type MSHome struct {
	ServerID   string    `json:"serverId"`
	ServerName string    `json:"serverName"`
	Product    string    `json:"product"`
	User       MSUser    `json:"user"`
	Views      []MSItem  `json:"views"`
	Resume     []MSItem  `json:"resume"`
	NextUp     []MSItem  `json:"nextUp"`
	Latest     []MSShelf `json:"latest"`
	Featured   []MSItem  `json:"featured"`
	Favorites  []MSItem  `json:"favorites"`
	// Pending are the libraries whose newest items are still to be asked for
	// (MediaServerLatest); NeedCounts says the libraries' sizes are
	// (MediaServerViewCounts).
	Pending    []string `json:"pending"`
	NeedCounts bool     `json:"needCounts,omitempty"`
}

// MSContinue is what goes on: started, and the next episodes.
type MSContinue struct {
	Resume []MSItem `json:"resume"`
	NextUp []MSItem `json:"nextUp"`
}

// MSViewCount is how much one library holds. OK: the server answered.
type MSViewCount struct {
	ID       string `json:"id"`
	Type     string `json:"type"` // the library's CollectionType (asked with)
	Items    int    `json:"items"`
	Episodes int    `json:"episodes"`
	OK       bool   `json:"ok"`
}

// MSQuery asks a media server for items.
type MSQuery struct {
	ParentID  string   `json:"parentId"`
	Types     []string `json:"types"`
	SortBy    string   `json:"sortBy"`    // name added premiere rating runtime played random
	SortOrder string   `json:"sortOrder"` // asc desc
	Filters   []string `json:"filters"`   // unplayed played favorite resumable
	Genres    []string `json:"genres"`
	PersonIDs []string `json:"personIds"`
	StudioIDs []string `json:"studioIds"`
	Tags      []string `json:"tags"`
	Years     []int    `json:"years"`
	Search    string   `json:"search"`
	Start     int      `json:"start"`
	Limit     int      `json:"limit"`
	Recursive bool     `json:"recursive"`
}

// MSPage is a page of items.
type MSPage struct {
	Items []MSItem `json:"items"`
	Total int      `json:"total"`
}

type msRaw struct {
	mbItem
	Overview        string   `json:"Overview"`
	Genres          []string `json:"Genres"`
	CommunityRating float64  `json:"CommunityRating"`
	OfficialRating  string   `json:"OfficialRating"`
	SeriesID        string   `json:"SeriesId"`
	SeasonID        string   `json:"SeasonId"`
	SeasonName      string   `json:"SeasonName"`
	PremiereDate    string   `json:"PremiereDate"`
	Status          string   `json:"Status"`
	SeriesPrimary   string   `json:"SeriesPrimaryImageTag"`
	ParentThumbID   string   `json:"ParentThumbItemId"`
	ParentThumbTag  string   `json:"ParentThumbImageTag"`
	ParentLogoID    string   `json:"ParentLogoItemId"`
	ParentLogoTag   string   `json:"ParentLogoImageTag"`
	RecursiveCount  int      `json:"RecursiveItemCount"`
}

// msListFields are the fields list pages ask for (no media sources: they
// are heavy, and playing works without them).
const msListFields = "PrimaryImageAspectRatio,Overview,Genres,CommunityRating,OfficialRating,ProductionYear,RunTimeTicks,OriginalTitle,UserData,ChildCount,DateCreated,PremiereDate,Path,SeriesPrimaryImage,Status"

func msConvert(srv store.MountServer, gw string, s mbSession, r msRaw) MSItem {
	it := r.mbItem
	m := MSItem{
		ID: it.ID, ServerID: srv.ID, Type: it.Type, CollectionType: it.CollectionType, Name: it.Name,
		OriginalTitle: it.OriginalTitle, Year: it.ProductionYear, Overview: strings.TrimSpace(r.Overview),
		Genres: r.Genres, Rating: r.CommunityRating, OfficialRating: r.OfficialRating,
		RuntimeSec: int(it.RunTimeTicks / 10_000_000), PositionSec: int(it.UserData.PlaybackPositionTicks / 10_000_000),
		Played: it.UserData.Played, Favorite: it.UserData.IsFavorite, UnplayedCount: it.UserData.UnplayedItemCount,
		ChildCount: it.ChildCount, SeriesID: r.SeriesID, SeriesName: it.SeriesName, SeasonID: r.SeasonID,
		SeasonName: r.SeasonName, Index: it.IndexNumber, ParentIndex: it.ParentIndex, Status: r.Status,
	}
	if it.Type == "Series" {
		m.EpisodeCount = r.RecursiveCount
	}
	if len(r.PremiereDate) >= 10 {
		m.PremiereDate = r.PremiereDate[:10]
	}
	if t, err := time.Parse(time.RFC3339Nano, it.DateCreated); err == nil {
		m.DateCreated = t.UnixMilli()
	}
	if it.Type == "Episode" {
		m.EpisodeLabel = fmt.Sprintf("S%02dE%02d", it.ParentIndex, it.IndexNumber)
	}
	if it.ImageTags.Primary != "" {
		m.PosterURL = mbImage(srv, gw, s, it.ID, "Primary", it.ImageTags.Primary)
	} else if r.SeriesPrimary != "" && r.SeriesID != "" {
		m.PosterURL = mbImage(srv, gw, s, r.SeriesID, "Primary", r.SeriesPrimary)
	}
	switch {
	case len(it.BackdropImageTags) > 0:
		m.BackdropURL = mbImage(srv, gw, s, it.ID, "Backdrop", it.BackdropImageTags[0])
	case len(it.ParentBackdropImageTags) > 0 && it.ParentBackdropItemID != "":
		m.BackdropURL = mbImage(srv, gw, s, it.ParentBackdropItemID, "Backdrop", it.ParentBackdropImageTags[0])
	}
	switch {
	case it.Type == "Episode" && it.ImageTags.Primary != "":
		m.ThumbURL = mbImage(srv, gw, s, it.ID, "Primary", it.ImageTags.Primary) + "&w=720"
	case it.ImageTags.Thumb != "":
		m.ThumbURL = mbImage(srv, gw, s, it.ID, "Thumb", it.ImageTags.Thumb) + "&w=720"
	case r.ParentThumbID != "" && r.ParentThumbTag != "":
		m.ThumbURL = mbImage(srv, gw, s, r.ParentThumbID, "Thumb", r.ParentThumbTag) + "&w=720"
	case m.BackdropURL != "":
		m.ThumbURL = m.BackdropURL + "&w=720"
	}
	if id, tag := logoItem(it.Type, it.ID, it.ImageTags.Logo, r.ParentLogoID, r.ParentLogoTag); id != "" {
		m.LogoURL = mbImage(srv, gw, s, id, "Logo", tag)
	}
	if it.playable() {
		media := mbToMedia(srv, gw, s, it)
		if it.Type == "Episode" {
			media.Title = it.Name
		}
		m.Media = &media
	}
	if m.Genres == nil {
		m.Genres = []string{}
	}
	return m
}

func msList(srv store.MountServer, gw string, s mbSession, endpoint string) ([]MSItem, int, error) {
	return msListCtx(context.Background(), srv, gw, s, endpoint)
}

func msListCtx(ctx context.Context, srv store.MountServer, gw string, s mbSession, endpoint string) ([]MSItem, int, error) {
	var resp struct {
		Items            []msRaw `json:"Items"`
		TotalRecordCount int     `json:"TotalRecordCount"`
	}
	if err := mbGetJSONCtx(ctx, srv, s, endpoint, &resp); err != nil {
		return nil, 0, err
	}
	out := make([]MSItem, 0, len(resp.Items))
	for _, r := range resp.Items {
		mbNames.Store(r.ID, r.Name)
		out = append(out, msConvert(srv, gw, s, r))
	}
	return out, resp.TotalRecordCount, nil
}

// MediaServerUser is the signed-in user, with their avatar.
func msUser(srv store.MountServer, gw string, s mbSession) MSUser {
	var u struct {
		ID              string `json:"Id"`
		Name            string `json:"Name"`
		PrimaryImageTag string `json:"PrimaryImageTag"`
		Policy          struct {
			IsAdministrator bool `json:"IsAdministrator"`
		} `json:"Policy"`
	}
	out := MSUser{ID: s.userID, Name: srv.Username}
	if mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s", mbBase(srv), s.userID), &u) == nil {
		out.Name, out.IsAdmin = u.Name, u.Policy.IsAdministrator
		if u.PrimaryImageTag != "" {
			out.AvatarURL = fmt.Sprintf("%s/proxy/image/%s/%s?token=%s&owner=user&w=160&tag=%s", gw, url.PathEscape(srv.ID), url.PathEscape(s.userID), url.QueryEscape(s.token), url.QueryEscape(u.PrimaryImageTag))
		}
	}
	return out
}

// featuredCount is how many films and shows the top of the home page turns
// through; featuredWait is how long the page waits for them.
const featuredCount = 10

var featuredWait = 6 * time.Second

// msFeatured picks random films and shows that have a backdrop. Asking the
// server for those with one takes a large Emby library longer than any
// request may last, so more are asked for and those without are dropped; a
// library where nearly none has one is asked the exact way after all.
func msFeatured(srv store.MountServer, gw string, s mbSession, common url.Values) []MSItem {
	ctx, cancel := context.WithTimeout(context.Background(), featuredWait)
	defer cancel()
	ask := func(limit string, exact bool) []MSItem {
		q := cloneValues(common)
		q.Set("IncludeItemTypes", "Movie,Series")
		q.Set("Recursive", "true")
		q.Set("SortBy", "Random")
		q.Set("Limit", limit)
		if exact {
			q.Set("ImageTypes", "Backdrop")
		}
		items, _, _ := msListCtx(ctx, srv, gw, s, fmt.Sprintf("%s/Users/%s/Items?%s", mbBase(srv), s.userID, q.Encode()))
		return items
	}
	all := ask("30", false)
	var out []MSItem
	for _, it := range all {
		if it.BackdropURL != "" && len(out) < featuredCount {
			out = append(out, it)
		}
	}
	if len(all) > 0 && len(out) < 3 {
		if more := ask("10", true); len(more) > len(out) {
			return more
		}
	}
	return out
}

// homeShelves is how many libraries' newest items come with the home page's
// first part; msAtOnce is how many requests a server gets at the same time (a
// hundred at once, two or three for each library, choke a large one).
const (
	homeShelves = 4
	msAtOnce    = 6
)

// eachAtOnce runs fn for 0..n-1, msAtOnce of them at a time.
func eachAtOnce(n int, fn func(i int)) {
	var wg sync.WaitGroup
	slots := make(chan struct{}, msAtOnce)
	for i := 0; i < n; i++ {
		slots <- struct{}{}
		wg.Add(1)
		go func() {
			defer func() { <-slots; wg.Done() }()
			fn(i)
		}()
	}
	wg.Wait()
}

func msCommon() url.Values {
	q := url.Values{}
	q.Set("Fields", msListFields)
	q.Set("EnableImageTypes", "Primary,Backdrop,Thumb,Logo")
	q.Set("ImageTypeLimit", "1")
	return q
}

func msResume(srv store.MountServer, gw string, s mbSession) ([]MSItem, error) {
	items, _, err := msResumePage(srv, gw, s, 0, 24)
	return nonNil(items), err
}

func msResumePage(srv store.MountServer, gw string, s mbSession, start, limit int) ([]MSItem, int, error) {
	q := msCommon()
	q.Set("Limit", strconv.Itoa(limit))
	if start > 0 {
		q.Set("StartIndex", strconv.Itoa(start))
	}
	q.Set("MediaTypes", "Video")
	q.Set("Recursive", "true")
	return msList(srv, gw, s, fmt.Sprintf("%s/Users/%s/Items/Resume?%s", mbBase(srv), s.userID, q.Encode()))
}

func msNextUp(srv store.MountServer, gw string, s mbSession) ([]MSItem, error) {
	q := msCommon()
	q.Set("UserId", s.userID)
	q.Set("Limit", "24")
	items, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Shows/NextUp?%s", mbBase(srv), q.Encode()))
	return nonNil(items), err
}

// msLatest is a library's newest items.
func msLatest(srv store.MountServer, gw string, s mbSession, id string) []MSItem {
	q := msCommon()
	q.Set("ParentId", id)
	q.Set("Limit", "20")
	var raw []msRaw
	if mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/Latest?%s", mbBase(srv), s.userID, q.Encode()), &raw) != nil {
		return []MSItem{}
	}
	items := make([]MSItem, 0, len(raw))
	for _, r := range raw {
		items = append(items, msConvert(srv, gw, s, r))
	}
	return items
}

// MediaServerHome gathers the first part of a media server's home page: its
// libraries, the rows at the top and the newest items of the first libraries.
// The rest (Pending, NeedCounts) is asked for once the page shows.
func MediaServerHome(srv store.MountServer, gw string) (MSHome, error) {
	if srv.Protocol == "Plex" {
		return plexHome(srv, gw)
	}
	home := MSHome{ServerID: srv.ID, ServerName: srv.Name, Product: srv.Protocol}
	err := mbCall(srv, func(s mbSession) error {
		base := mbBase(srv)
		views, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Users/%s/Views", base, s.userID))
		if err != nil {
			return err
		}
		home.Views, home.Pending, home.Latest = views, nil, nil
		home.NeedCounts = len(views) > 0
		var first []MSItem
		for _, v := range views {
			switch v.CollectionType {
			case "movies", "tvshows", "homevideos", "musicvideos", "mixed", "":
				if len(first) < homeShelves {
					first = append(first, v)
				} else {
					home.Pending = append(home.Pending, v.ID)
				}
			}
		}

		// Each fills its own field. The rows at the top don't wait for a slot.
		var wg sync.WaitGroup
		run := func(fn func()) {
			wg.Add(1)
			go func() {
				defer wg.Done()
				fn()
			}()
		}
		run(func() { home.User = msUser(srv, gw, s) })
		run(func() { home.Resume, _ = msResume(srv, gw, s) })
		run(func() { home.NextUp, _ = msNextUp(srv, gw, s) })
		run(func() { home.Featured = msFeatured(srv, gw, s, msCommon()) })
		run(func() {
			q := msCommon()
			q.Set("Filters", "IsFavorite")
			q.Set("Recursive", "true")
			q.Set("IncludeItemTypes", "Movie,Series,Episode")
			q.Set("SortBy", "DatePlayed,SortName")
			q.Set("SortOrder", "Descending")
			q.Set("Limit", "24")
			home.Favorites, _, _ = msList(srv, gw, s, fmt.Sprintf("%s/Users/%s/Items?%s", base, s.userID, q.Encode()))
			if srv.Protocol == "Emby" {
				home.Favorites, _ = onlyFavorites(home.Favorites, 0)
			}
		})
		shelves := make([]MSShelf, len(first))
		for i, v := range first {
			run(func() { shelves[i] = MSShelf{View: v, Items: msLatest(srv, gw, s, v.ID)} })
		}
		wg.Wait()
		for _, sh := range shelves {
			if len(sh.Items) > 0 {
				home.Latest = append(home.Latest, sh)
			}
		}
		return nil
	})
	home.Views = nonNil(home.Views)
	home.Resume = nonNil(home.Resume)
	home.NextUp = nonNil(home.NextUp)
	home.Featured = nonNil(home.Featured)
	home.Favorites = nonNil(home.Favorites)
	if home.Latest == nil {
		home.Latest = []MSShelf{}
	}
	if home.Pending == nil {
		home.Pending = []string{}
	}
	return home, err
}

// MediaServerContinue is the two rows of the home page that change when
// something was played.
func MediaServerContinue(srv store.MountServer, gw string) (MSContinue, error) {
	if srv.Protocol == "Plex" {
		resume, next := plexContinue(srv, gw, plexFavSet(srv))
		return MSContinue{Resume: nonNil(resume), NextUp: nonNil(next)}, nil
	}
	var out MSContinue
	err := mbCall(srv, func(s mbSession) error {
		var e1, e2 error
		var wg sync.WaitGroup
		wg.Add(2)
		go func() { defer wg.Done(); out.Resume, e1 = msResume(srv, gw, s) }()
		go func() { defer wg.Done(); out.NextUp, e2 = msNextUp(srv, gw, s) }()
		wg.Wait()
		if e1 != nil {
			return e1
		}
		return e2
	})
	return out, err
}

// MediaServerLatest is the newest items of the libraries ids, in their order.
func MediaServerLatest(srv store.MountServer, gw string, ids []string) ([][]MSItem, error) {
	out := make([][]MSItem, len(ids))
	err := mbCall(srv, func(s mbSession) error {
		eachAtOnce(len(ids), func(i int) { out[i] = msLatest(srv, gw, s, ids[i]) })
		return nil
	})
	return out, err
}

// MediaServerViewCounts is how much each library holds: films, or series and
// their episodes. views name the libraries (ID and Type).
func MediaServerViewCounts(srv store.MountServer, views []MSViewCount) ([]MSViewCount, error) {
	out := append([]MSViewCount{}, views...)
	err := mbCall(srv, func(s mbSession) error {
		count := func(parent, types string) (int, bool) {
			q := url.Values{}
			q.Set("ParentId", parent)
			q.Set("Recursive", "true")
			q.Set("IncludeItemTypes", types)
			q.Set("Limit", "0")
			var resp struct {
				Total int `json:"TotalRecordCount"`
			}
			err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items?%s", mbBase(srv), s.userID, q.Encode()), &resp)
			return resp.Total, err == nil
		}
		eachAtOnce(len(out), func(i int) {
			v := &out[i]
			switch v.Type {
			case "movies":
				v.Items, v.OK = count(v.ID, "Movie")
			case "tvshows":
				if v.Items, v.OK = count(v.ID, "Series"); v.OK {
					v.Episodes, v.OK = count(v.ID, "Episode")
				}
			case "homevideos", "musicvideos", "mixed", "":
				v.Items, v.OK = count(v.ID, "Movie,Series,Video,MusicVideo")
			}
		})
		return nil
	})
	return out, err
}

func nonNil(v []MSItem) []MSItem {
	if v == nil {
		return []MSItem{}
	}
	return v
}

func cloneValues(v url.Values) url.Values {
	out := url.Values{}
	for k, vs := range v {
		out[k] = append([]string(nil), vs...)
	}
	return out
}

var msSort = map[string]string{
	"name":     "SortName",
	"added":    "DateCreated,SortName",
	"premiere": "PremiereDate,ProductionYear,SortName",
	"rating":   "CommunityRating,SortName",
	"runtime":  "Runtime,SortName",
	"played":   "DatePlayed,SortName",
	"random":   "Random",
}

// onlyFavorites guards against a server that ignores the filter and
// answers with everything it has.
func onlyFavorites(items []MSItem, total int) ([]MSItem, int) {
	kept := make([]MSItem, 0, len(items))
	for _, it := range items {
		if it.Favorite {
			kept = append(kept, it)
		}
	}
	if len(kept) < len(items) {
		total = len(kept)
	}
	return kept, total
}

// Emby may ignore IsResumable on the general items endpoint. Use the
// home row’s endpoint for its full list, keeping other queries intact.
func (q MSQuery) isResumePage() bool {
	return len(q.Filters) == 1 && q.Filters[0] == "resumable" && q.Recursive &&
		q.SortBy == "played" && q.SortOrder == "desc" &&
		slices.Equal(q.Types, []string{"Movie", "Episode", "Video"}) &&
		q.ParentID == "" && q.Search == "" && len(q.Genres) == 0 && len(q.PersonIDs) == 0 &&
		len(q.StudioIDs) == 0 && len(q.Tags) == 0 && len(q.Years) == 0
}

// MediaServerItems runs a query: a library's films, a search, favourites.
func MediaServerItems(srv store.MountServer, gw string, mq MSQuery) (MSPage, error) {
	if srv.Protocol == "Plex" {
		return plexQuery(srv, gw, mq)
	}
	var page MSPage
	err := mbCall(srv, func(s mbSession) error {
		limit := mq.Limit
		if limit <= 0 || limit > 500 {
			limit = 120
		}
		if srv.Protocol == "Emby" && mq.isResumePage() {
			var err error
			page.Items, page.Total, err = msResumePage(srv, gw, s, mq.Start, limit)
			return err
		}
		q := msCommon()
		if mq.ParentID != "" {
			q.Set("ParentId", mq.ParentID)
		}
		if len(mq.Types) > 0 {
			q.Set("IncludeItemTypes", strings.Join(mq.Types, ","))
		}
		if mq.Recursive {
			q.Set("Recursive", "true")
		}
		sortBy := msSort[mq.SortBy]
		if sortBy == "" {
			sortBy = "SortName"
		}
		q.Set("SortBy", sortBy)
		if mq.SortOrder == "desc" {
			q.Set("SortOrder", "Descending")
		} else {
			q.Set("SortOrder", "Ascending")
		}
		var filters []string
		for _, f := range mq.Filters {
			switch f {
			case "unplayed":
				filters = append(filters, "IsUnplayed")
			case "played":
				filters = append(filters, "IsPlayed")
			case "favorite":
				filters = append(filters, "IsFavorite")
			case "resumable":
				filters = append(filters, "IsResumable")
			}
		}
		if len(filters) > 0 {
			q.Set("Filters", strings.Join(filters, ","))
		}
		if len(mq.Genres) > 0 {
			q.Set("Genres", strings.Join(mq.Genres, "|"))
		}
		if len(mq.PersonIDs) > 0 {
			q.Set("PersonIds", strings.Join(mq.PersonIDs, ","))
		}
		if len(mq.StudioIDs) > 0 {
			q.Set("StudioIds", strings.Join(mq.StudioIDs, ","))
		}
		if len(mq.Tags) > 0 {
			q.Set("Tags", strings.Join(mq.Tags, "|"))
		}
		if len(mq.Years) > 0 {
			ys := make([]string, 0, len(mq.Years))
			for _, y := range mq.Years {
				ys = append(ys, strconv.Itoa(y))
			}
			q.Set("Years", strings.Join(ys, ","))
		}
		if mq.Search != "" {
			q.Set("SearchTerm", mq.Search)
		}
		if mq.Start > 0 {
			q.Set("StartIndex", strconv.Itoa(mq.Start))
		}
		q.Set("Limit", strconv.Itoa(limit))
		items, total, err := msList(srv, gw, s, fmt.Sprintf("%s/Users/%s/Items?%s", mbBase(srv), s.userID, q.Encode()))
		if err != nil {
			return err
		}
		if srv.Protocol == "Emby" && slices.Contains(mq.Filters, "favorite") {
			items, total = onlyFavorites(items, total)
		}
		page = MSPage{Items: items, Total: total}
		return nil
	})
	page.Items = nonNil(page.Items)
	return page, err
}

// MediaServerItem is one item with everything its page shows.
func MediaServerItem(srv store.MountServer, gw, id string) (MSItem, error) {
	if srv.Protocol == "Plex" {
		return plexItem(srv, gw, id)
	}
	var out MSItem
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("Fields", msListFields+",MediaSources,RecursiveItemCount")
		var r msRaw
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Users/%s/Items/%s?%s", mbBase(srv), s.userID, url.PathEscape(id), q.Encode()), &r); err != nil {
			return err
		}
		mbNames.Store(r.ID, r.Name)
		out = msConvert(srv, gw, s, r)
		return nil
	})
	return out, err
}

// MediaServerSeasons lists a series' seasons.
func MediaServerSeasons(srv store.MountServer, gw, seriesID string) ([]MSItem, error) {
	if srv.Protocol == "Plex" {
		return plexSeasons(srv, gw, seriesID)
	}
	var out []MSItem
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("UserId", s.userID)
		q.Set("Fields", msListFields)
		items, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Shows/%s/Seasons?%s", mbBase(srv), url.PathEscape(seriesID), q.Encode()))
		out = items
		return err
	})
	return nonNil(out), err
}

// MediaServerEpisodes lists the episodes of a season (or of the whole
// series when seasonID is empty).
func MediaServerEpisodes(srv store.MountServer, gw, seriesID, seasonID string) ([]MSItem, error) {
	if srv.Protocol == "Plex" {
		return plexEpisodes(srv, gw, seriesID, seasonID)
	}
	var out []MSItem
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("UserId", s.userID)
		q.Set("Fields", msListFields+",MediaSources")
		if seasonID != "" {
			q.Set("SeasonId", seasonID)
		}
		items, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Shows/%s/Episodes?%s", mbBase(srv), url.PathEscape(seriesID), q.Encode()))
		out = items
		return err
	})
	return nonNil(out), err
}

// MediaServerNextUp is the next episode to watch of one series.
func MediaServerNextUp(srv store.MountServer, gw, seriesID string) (*MSItem, error) {
	if srv.Protocol == "Plex" {
		return plexNextUp(srv, gw, seriesID)
	}
	var out *MSItem
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("UserId", s.userID)
		q.Set("SeriesId", seriesID)
		q.Set("Fields", msListFields+",MediaSources")
		q.Set("Limit", "1")
		items, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Shows/NextUp?%s", mbBase(srv), q.Encode()))
		if err == nil && len(items) > 0 {
			out = &items[0]
		}
		return err
	})
	return out, err
}

// MediaServerSimilar lists items like this one.
func MediaServerSimilar(srv store.MountServer, gw, id string) ([]MSItem, error) {
	if srv.Protocol == "Plex" {
		return plexSimilar(srv, gw, id)
	}
	var out []MSItem
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("UserId", s.userID)
		q.Set("Limit", "16")
		q.Set("Fields", msListFields)
		items, _, err := msList(srv, gw, s, fmt.Sprintf("%s/Items/%s/Similar?%s", mbBase(srv), url.PathEscape(id), q.Encode()))
		out = items
		return err
	})
	return nonNil(out), err
}

// MediaServerGenres lists the genres of a library.
func MediaServerGenres(srv store.MountServer, parentID string) ([]string, error) {
	if srv.Protocol == "Plex" {
		return plexGenres(srv, parentID)
	}
	var out []string
	err := mbCall(srv, func(s mbSession) error {
		q := url.Values{}
		q.Set("UserId", s.userID)
		q.Set("SortBy", "SortName")
		if parentID != "" {
			q.Set("ParentId", parentID)
		}
		var resp struct {
			Items []struct {
				Name string `json:"Name"`
			} `json:"Items"`
		}
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Genres?%s", mbBase(srv), q.Encode()), &resp); err != nil {
			return err
		}
		for _, g := range resp.Items {
			if g.Name != "" {
				out = append(out, g.Name)
			}
		}
		sort.Strings(out)
		return nil
	})
	if out == nil {
		out = []string{}
	}
	return out, err
}

// MediaServerSetPlayed marks an item watched or not, on the server.
func MediaServerSetPlayed(srv store.MountServer, id string, played bool) error {
	if srv.Protocol == "Plex" {
		return plexSetPlayed(srv, id, played)
	}
	method := http.MethodDelete
	if played {
		method = http.MethodPost
	}
	return mbCall(srv, func(s mbSession) error {
		return mbSend(srv, s, method, fmt.Sprintf("%s/Users/%s/PlayedItems/%s", mbBase(srv), s.userID, url.PathEscape(id)))
	})
}

// MediaServerSetFavorite adds an item to the user's favourites or removes it.
func MediaServerSetFavorite(srv store.MountServer, id string, fav bool) error {
	method := http.MethodDelete
	if fav {
		method = http.MethodPost
	}
	return mbCall(srv, func(s mbSession) error {
		return mbSend(srv, s, method, fmt.Sprintf("%s/Users/%s/FavoriteItems/%s", mbBase(srv), s.userID, url.PathEscape(id)))
	})
}

func mbSend(srv store.MountServer, s mbSession, method, endpoint string) error {
	req, err := http.NewRequest(method, endpoint, nil)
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
	resp.Body.Close()
	if resp.StatusCode >= 400 {
		return httpStatusErr(resp.StatusCode, srv.Protocol)
	}
	return nil
}

// MediaServerUser returns the signed-in user (name and avatar).
func MediaServerUser(srv store.MountServer, gw string) (MSUser, error) {
	if srv.Protocol == "Plex" {
		return plexUser(srv), nil
	}
	var u MSUser
	err := mbCall(srv, func(s mbSession) error {
		u = msUser(srv, gw, s)
		return nil
	})
	return u, err
}

// MSCounts is how much a media server holds, for its card.
type MSCounts struct {
	Movies   int `json:"movies"`
	Series   int `json:"series"`
	Episodes int `json:"episodes"`
	Albums   int `json:"albums"`
	Songs    int `json:"songs"`
	Boxsets  int `json:"boxsets"`
}

// MediaServerCounts asks the server for its totals (/Items/Counts).
func MediaServerCounts(srv store.MountServer) (MSCounts, error) {
	if srv.Protocol == "Plex" {
		return plexCounts(srv)
	}
	var out MSCounts
	err := mbCall(srv, func(s mbSession) error {
		var r struct {
			MovieCount   int `json:"MovieCount"`
			SeriesCount  int `json:"SeriesCount"`
			EpisodeCount int `json:"EpisodeCount"`
			AlbumCount   int `json:"AlbumCount"`
			SongCount    int `json:"SongCount"`
			BoxSetCount  int `json:"BoxSetCount"`
		}
		q := url.Values{}
		q.Set("UserId", s.userID)
		if err := mbGetJSON(srv, s, fmt.Sprintf("%s/Items/Counts?%s", mbBase(srv), q.Encode()), &r); err != nil {
			return err
		}
		out = MSCounts{Movies: r.MovieCount, Series: r.SeriesCount, Episodes: r.EpisodeCount, Albums: r.AlbumCount, Songs: r.SongCount, Boxsets: r.BoxSetCount}
		return nil
	})
	return out, err
}
