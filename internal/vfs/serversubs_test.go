package vfs

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestMediaServerSubs(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/Users/AuthenticateByName", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"AccessToken":"tok","User":{"Id":"u1"}}`))
	})
	mux.HandleFunc("/Users/u1/Items/i1", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"MediaSources":[
		 {"Id":"v1","Path":"/m/Other.mkv","MediaStreams":[{"Type":"Subtitle","Index":0,"Codec":"srt","IsExternal":true,"Path":"/m/Other.srt"}]},
		 {"Id":"v2","Path":"D:\\m\\Film.mkv","MediaStreams":[
		  {"Type":"Subtitle","Index":0,"Codec":"ass","IsExternal":true,"Path":"D:\\m\\Film.sc.ass","Language":"chi"},
		  {"Type":"Subtitle","Index":1,"Codec":"subrip","IsExternal":true,"DisplayTitle":"English - SUBRIP","Language":"eng"},
		  {"Type":"Subtitle","Index":2,"Codec":"dvdsub","IsExternal":true,"Path":"D:\\m\\Film.idx"},
		  {"Type":"Subtitle","Index":3,"Codec":"ass","Language":"jpn"},{"Type":"Audio","Index":4,"Codec":"aac"}]}]}`))
	})
	mux.HandleFunc("/Videos/i1/v2/Subtitles/0/Stream.ass", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("api_key") != "tok" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		_, _ = w.Write([]byte("[Script Info]"))
	})
	s := httptest.NewServer(mux)
	defer s.Close()
	u, _ := url.Parse(s.URL)
	port, _ := strconv.Atoi(u.Port())
	srv := store.MountServer{ID: "subs-test", Protocol: "Jellyfin", Scheme: "http", Host: u.Hostname(), Port: port, Username: "a", Password: "b"}
	l, err := MediaServerSubs(srv, "i1", "v2")
	if err != nil || len(l) != 2 {
		t.Fatalf("%+v %v", l, err)
	}
	if l[0].Name != "Film.sc.ass" || l[0].Suffix != ".sc.ass" || l[1].Name != "English - SUBRIP.srt" || l[1].Suffix != ".1.eng.srt" {
		t.Errorf("%+v", l)
	}
	if b, err := ReadServerSub(context.Background(), srv, l[0]); err != nil || string(b) != "[Script Info]" {
		t.Errorf("%q %v", b, err)
	}
	if l, _ = MediaServerSubs(srv, "i1", ""); len(l) != 1 || l[0].Name != "Other.srt" {
		t.Errorf("first version: %+v", l)
	}
}
