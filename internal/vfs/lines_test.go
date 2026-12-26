package vfs

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestLines(t *testing.T) {
	home := store.ServerLine{Scheme: "http", Host: "10.0.0.2"}
	far := store.ServerLine{Name: "CDN", Scheme: "https", Host: "Emby.example.com", Port: 443, Path: "/emby"}
	s := NormalizeServer(store.MountServer{ID: "s", Protocol: "Emby", Host: "10.0.0.2", Lines: []store.ServerLine{home, far, {Host: " "}, {Host: "10.0.0.2", Port: 8096}}})
	if len(s.Lines) != 2 || LineAt(s) != 0 || s.Address != "http://10.0.0.2:8096" {
		t.Fatalf("%+v", s)
	}
	on := NormalizeServer(OnLine(s, s.Lines[1]))
	if LineAt(on) != 1 || on.Host != "Emby.example.com" || on.Address != "https://Emby.example.com/emby" || FirstLine(on).Host != "10.0.0.2" {
		t.Fatalf("%+v", on)
	}
	// Addresses made on one line are played on another, and back.
	a := "http://10.0.0.2:8096/Videos/7/stream?Static=true"
	b := "https://Emby.example.com/emby/Videos/7/stream?Static=true"
	if got := ToLine(on, a); got != b {
		t.Error(got)
	}
	if got := ToLine(on, b); got != b {
		t.Error(got)
	}
	if got := ToLine(FirstLine(on), b); got != a {
		t.Error(got)
	}
	for _, other := range []string{"http://10.0.0.2:80960/x", "https://emby.example.com/embyother/x", "smb://10.0.0.2/x", ""} {
		if got := ToLine(on, other); got != other {
			t.Error(got)
		}
	}
	// The line in use was taken out: the first is used. One left: no lines.
	gone := on
	gone.Lines = []store.ServerLine{home, {Host: "10.0.0.9"}}
	if gone = NormalizeServer(gone); LineAt(gone) != 0 || gone.Host != "10.0.0.2" {
		t.Fatalf("%+v", gone)
	}
	gone.Lines = gone.Lines[:1]
	if gone = NormalizeServer(gone); gone.Lines != nil || gone.Host != "10.0.0.2" {
		t.Fatalf("%+v", gone)
	}
	if p := NormalizeServer(store.MountServer{Protocol: "WebDAV", Host: "a", Lines: s.Lines}); p.Lines != nil {
		t.Error("lines of a WebDAV server")
	}
	if k := KeepLine(s, on); LineAt(k) != 1 {
		t.Error("the line in use changed")
	}
}

func TestLinesAnswer(t *testing.T) {
	signIns := 0
	serve := func(id string) store.ServerLine {
		ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			switch r.URL.Path {
			case "/System/Info/Public":
				_, _ = w.Write([]byte(`{"ServerName":"x","Id":"` + id + `"}`))
			case "/Users/AuthenticateByName":
				signIns++
				_, _ = w.Write([]byte(`{"AccessToken":"t","User":{"Id":"u"}}`))
			}
		}))
		t.Cleanup(ts.Close)
		u, _ := url.Parse(ts.URL)
		port, _ := strconv.Atoi(u.Port())
		return store.ServerLine{Scheme: "http", Host: u.Hostname(), Port: port}
	}
	one, two, other := serve("A"), serve("A"), serve("B")
	s := OnLine(store.MountServer{ID: "lines-test", Protocol: "Jellyfin", Username: "n", Password: "p", Lines: []store.ServerLine{one, two, other, {Scheme: "http", Host: "127.0.0.1", Port: 1}}}, one)
	got := PingLines(s)
	if got[0].Ms < 1 || got[1].Ms < 1 || got[0].Other || got[1].Other || !got[2].Other || got[3].Ms != 0 || got[3].Other {
		t.Fatalf("%+v", got)
	}
	// The session goes along: signing in again would end the one in use.
	if _, _, err := MediaServerToken(s); err != nil {
		t.Fatal(err)
	}
	next := OnLine(s, two)
	CarrySession(s, next)
	if tok, _, err := MediaServerToken(next); err != nil || tok != "t" || signIns != 1 {
		t.Fatal(tok, err, signIns)
	}
}
