package service

import (
	"encoding/json"
	"path/filepath"
	"testing"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/fonts"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/iptv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// These run in a simulator: ios/scripts/test-go.sh.

// hostApp is the backend as the iOS app starts it; loads gets what the
// Swift player is asked to open.
func hostApp(t *testing.T) (*AppAPI, chan HostMedia) {
	t.Helper()
	dir := t.TempDir()
	st := store.NewManagerAt(dir, dir)
	gw, err := vfs.StartGateway(st)
	if err != nil {
		t.Fatal(err)
	}
	fi := fonts.NewIndexer(filepath.Join(dir, "font-stage"))
	a := NewAppAPI(st, fi, gw, mpv.NewController(dir, st, fi), false)
	loads := make(chan HostMedia, 16)
	mygo.Host.Emit = func(name string, payload []byte) {
		if name == HostLoadEvent.Name() {
			var m HostMedia
			_ = json.Unmarshal(payload, &m)
			loads <- m
		}
	}
	a.HostInit()
	liveReset()
	t.Cleanup(func() { a.HostClose(); liveReset(); time.Sleep(200 * time.Millisecond) })
	return a, loads
}

func loaded(t *testing.T, what string, loads chan HostMedia, url string) {
	t.Helper()
	select {
	case m := <-loads:
		if m.URL != url && m.Path != url {
			t.Fatalf("%s: opened %q %q", what, m.URL, m.Path)
		}
	case <-time.After(4 * time.Second):
		t.Fatalf("%s: the player wasn't asked to open anything", what)
	}
}

func nothing(t *testing.T, what string, loads chan HostMedia) {
	t.Helper()
	select {
	case m := <-loads:
		t.Fatalf("%s: opened %q", what, m.URL)
	case <-time.After(1500 * time.Millisecond):
	}
}

func channelOf(id string) iptv.Channel {
	return iptv.Channel{ID: id, Name: id, URL: "http://127.0.0.1:1/" + id + ".m3u8"}
}

func watch(t *testing.T, a *AppAPI, id string) {
	t.Helper()
	if _, err := a.playChannel(channelOf(id), ""); err != nil {
		t.Fatalf("channel %s: %v", id, err)
	}
}

func quickly(t *testing.T, what string, f func()) {
	t.Helper()
	done := make(chan struct{})
	go func() { f(); close(done) }()
	select {
	case <-done:
	case <-time.After(5 * time.Second):
		t.Fatalf("%s hangs", what)
	}
}

// A channel can be the first thing that plays; then anything after anything,
// also with the player closed in between.
func TestHostPlaysInAnyOrder(t *testing.T) {
	a, loads := hostApp(t)
	film := mpv.PlayRequest{Path: "http://127.0.0.1:1/film.mkv", Title: "Film", ServerID: "url"}
	watch(t, a, "one")
	loaded(t, "the first channel", loads, channelOf("one").URL)
	watch(t, a, "two")
	loaded(t, "the second channel", loads, channelOf("two").URL)
	if err := a.HostPlay(film); err != nil {
		t.Fatal(err)
	}
	loaded(t, "a film after a channel", loads, film.Path)
	for range 3 {
		a.HostClose()
		watch(t, a, "one")
		loaded(t, "a channel after closing", loads, channelOf("one").URL)
		a.HostClose()
		if err := a.HostPlay(film); err != nil {
			t.Fatal(err)
		}
		loaded(t, "a film after closing", loads, film.Path)
	}
}

// Nothing starts by itself once the player is closed.
func TestHostReconnectAfterClosing(t *testing.T) {
	a, loads := hostApp(t)
	watch(t, a, "one")
	loaded(t, "the channel", loads, channelOf("one").URL)
	reconnect := func() {
		live.mu.Lock()
		live.st, live.phase = IptvLiveState{ChannelID: "one", Max: liveMaxTries}, "wait"
		g := live.gen
		live.mu.Unlock()
		quickly(t, "reconnecting", func() { a.liveReconnect("one", g) })
	}
	reconnect()
	loaded(t, "reconnecting while it is open", loads, channelOf("one").URL)
	a.HostClose()
	reconnect()
	nothing(t, "reconnecting at once after closing", loads)
	reconnect()
	nothing(t, "reconnecting later", loads)
	if a.mpv.IsRunning() {
		t.Error("the controller runs after closing")
	}
	watch(t, a, "two")
	loaded(t, "another channel", loads, channelOf("two").URL)
}

// The connection to the player broke while the player was open.
func TestHostPlaysAfterBrokenConnection(t *testing.T) {
	a, loads := hostApp(t)
	watch(t, a, "one")
	loaded(t, "the channel", loads, channelOf("one").URL)
	a.mpv.Stop()
	watch(t, a, "two")
	loaded(t, "after it broke", loads, channelOf("two").URL)
}

// What would need a real mpv says so.
func TestHostHasNoMpv(t *testing.T) {
	a, loads := hostApp(t)
	check := func(when string) {
		quickly(t, "Probe "+when, func() {
			if _, err := a.mpv.Probe("http://127.0.0.1:1/film.mkv"); err == nil {
				t.Errorf("Probe %s: no error", when)
			}
		})
		quickly(t, "Thumbnail "+when, func() {
			if _, err := a.mpv.Thumbnail(3); err == nil {
				t.Errorf("Thumbnail %s: no error", when)
			}
		})
		quickly(t, "HTTPDiscs "+when, func() { _ = a.mpv.HTTPDiscs() })
		if a.mpv.Exe() != "" {
			t.Errorf("there is an mpv %s: %s", when, a.mpv.Exe())
		}
	}
	check("before anything plays")
	quickly(t, "Launch without a player", func() {
		if _, err := a.mpv.Launch(mpv.PlayRequest{Path: "http://127.0.0.1:1/x.mkv"}, 1); err == nil {
			t.Error("Launch without a player: no error")
		}
	})
	watch(t, a, "one")
	loaded(t, "the channel", loads, channelOf("one").URL)
	check("while a channel plays")
}

// An app ended between taking a cloud account and giving it its server: the
// server comes from the account it was found through, once.
func TestHostRestoreSyncServer(t *testing.T) {
	a := newTestAPI(t)
	srv := store.MountServer{ID: "srv-nas", Name: "NAS", Protocol: "WebDAV", Host: "127.0.0.1", Username: "u", Password: "p"}
	if err := a.store.Update(func(st *store.State) { st.Servers = append(st.Servers, srv) }); err != nil {
		t.Fatal(err)
	}
	if HostRestoreSyncServer(a) {
		t.Fatal("an account that doesn't sync got a server")
	}
	p, err := a.store.CreateAccount(store.LocalProfile{Username: "anna", Name: "anna", SyncEnabled: true, SyncServerID: "srv-nas", SyncFolder: "/x", SyncError: "gone"}, false)
	if err != nil {
		t.Fatal(err)
	}
	if err := a.store.SwitchAccount(p.ID); err != nil {
		t.Fatal(err)
	}
	if n := len(a.store.Snapshot().Servers); n != 0 {
		t.Fatalf("the new account has %d servers already", n)
	}
	if !HostRestoreSyncServer(a) {
		t.Fatal("not restored")
	}
	got, ok := serverIn(a.store.Snapshot(), "srv-nas")
	if !ok || got.Password != "p" {
		t.Fatalf("server %+v %v", got, ok)
	}
	if q, _ := a.activeProfile(); q.SyncError != "" {
		t.Fatalf("still says %q", q.SyncError)
	}
	if HostRestoreSyncServer(a) || len(a.store.Snapshot().Servers) != 1 {
		t.Fatal("restored twice")
	}
}
