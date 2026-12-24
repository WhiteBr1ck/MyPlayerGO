package vfs

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestEmbyContinueWatchingPage(t *testing.T) {
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		switch r.URL.Path {
		case "/Users/AuthenticateByName":
			fmt.Fprint(w, `{"AccessToken":"token","User":{"Id":"u1"}}`)
		case "/Users/u1/Items/Resume":
			if q.Get("MediaTypes") != "Video" || q.Get("Recursive") != "true" || q.Get("StartIndex") != "24" || q.Get("Limit") != "12" || q.Has("Filters") {
				t.Errorf("unexpected resume query: %v", q)
			}
			fmt.Fprint(w, `{"Items":[{"Id":"m1","Type":"Movie"}],"TotalRecordCount":25}`)
		case "/Users/u1/Items":
			if q.Get("Filters") != "IsResumable" || q.Get("Genres") != "Drama" {
				t.Errorf("unexpected filtered query: %v", q)
			}
			fmt.Fprint(w, `{"Items":[]}`)
		default:
			http.NotFound(w, r)
		}
	}))
	defer ts.Close()
	srv := serverFor("Emby", ts.URL)
	srv.ID, srv.Username, srv.Password = "resume-page", "alice", "secret"
	q := MSQuery{
		Filters: []string{"resumable"}, Recursive: true, Types: []string{"Movie", "Episode", "Video"},
		SortBy: "played", SortOrder: "desc", Start: 24, Limit: 12,
	}
	page, err := MediaServerItems(srv, "http://gw", q)
	if err != nil || page.Total != 25 || len(page.Items) != 1 || page.Items[0].ID != "m1" {
		t.Errorf("resume page: %+v, %v", page, err)
	}
	q.Genres = []string{"Drama"}
	page, err = MediaServerItems(srv, "http://gw", q)
	if err != nil || len(page.Items) != 0 {
		t.Errorf("genre-filtered page: %+v, %v", page, err)
	}
}

// A server that ignores the filter doesn't fill the favourites with its library.
func TestEmbyFavouritesFilterIgnored(t *testing.T) {
	all := true
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/Users/AuthenticateByName" {
			fmt.Fprint(w, `{"AccessToken":"token","User":{"Id":"u1"}}`)
			return
		}
		if all {
			fmt.Fprint(w, `{"Items":[{"Id":"a","Type":"Movie"},{"Id":"b","Type":"Movie","UserData":{"IsFavorite":true}}],"TotalRecordCount":645313}`)
			return
		}
		fmt.Fprint(w, `{"Items":[{"Id":"b","Type":"Movie","UserData":{"IsFavorite":true}}],"TotalRecordCount":300}`)
	}))
	defer ts.Close()
	srv := serverFor("Emby", ts.URL)
	srv.ID, srv.Username, srv.Password = "fav-page", "alice", "secret"
	q := MSQuery{Filters: []string{"favorite"}, Recursive: true, Types: []string{"Movie"}, SortBy: "name"}
	if page, err := MediaServerItems(srv, "http://gw", q); err != nil || page.Total != 1 || len(page.Items) != 1 || page.Items[0].ID != "b" {
		t.Errorf("filter ignored: %+v, %v", page, err)
	}
	all = false
	if page, err := MediaServerItems(srv, "http://gw", q); err != nil || page.Total != 300 || len(page.Items) != 1 {
		t.Errorf("filter honoured: %+v, %v", page, err)
	}
}
