package service

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// Other PCs know a server by its first address, whichever is in use here.
func TestServerIdentityWithLines(t *testing.T) {
	one := vfs.NormalizeServer(store.MountServer{Protocol: "Emby", Host: "10.0.0.2"})
	two := one
	two.Lines = []store.ServerLine{{Host: "10.0.0.2"}, {Scheme: "https", Host: "emby.example.com", Port: 443}}
	two = vfs.NormalizeServer(vfs.OnLine(two, two.Lines[1]))
	if two.Host != "emby.example.com" || serverIdentity(one) != serverIdentity(two) {
		t.Fatal(two.Host, serverIdentity(one), serverIdentity(two))
	}
}

// Several addresses reach the account's other devices, outlive a v0.2.1 among
// them, and go everywhere when they are removed on purpose.
func TestLinesSync(t *testing.T) {
	dav, port := testDav(t)
	pcA := newTestPC(t, "Alice", port)
	home, far := store.ServerLine{Name: "Home", Host: "10.0.0.2"}, store.ServerLine{Scheme: "https", Host: "jf.example.com", Port: 443}
	_ = pcA.a.store.Update(func(s *store.State) {
		s.Servers = []store.MountServer{vfs.NormalizeServer(store.MountServer{ID: "srv-a", Name: "JF", Protocol: "Jellyfin", Host: "10.0.0.2", Lines: []store.ServerLine{home, far}})}
	})
	pcA.sync(t)
	pcB := newTestPC(t, "Alice", port)
	pcB.sync(t)
	// B uses the second line: its own choice.
	_ = pcB.a.store.Update(func(s *store.State) {
		s.Servers[0] = vfs.NormalizeServer(vfs.OnLine(s.Servers[0], s.Servers[0].Lines[1]))
	})
	check := func(step, name string, lines int, host string) {
		t.Helper()
		for n, pc := range map[string]*testPC{"A": pcA, "B": pcB} {
			st := pc.a.store.Snapshot()
			if len(st.Servers) != 1 || len(st.Servers[0].Lines) != lines || st.Servers[0].Name != name {
				t.Fatalf("%s: %s has %+v", step, n, st.Servers)
			}
		}
		if h := pcB.a.store.Snapshot().Servers[0].Host; h != host {
			t.Fatalf("%s: B is on %s", step, h)
		}
	}
	pcA.sync(t)
	pcB.sync(t)
	check("joined", "JF", 2, "jf.example.com")

	// What v0.2.1 leaves: only sections it knows, and the server written again.
	doc := readDoc(t, dav)
	delete(doc.Sections, "lines")
	for k, r := range doc.Sections["servers"] {
		var rec map[string]any
		_ = json.Unmarshal(r.V, &rec)
		if _, ok := rec["lines"]; ok {
			t.Error("the server's record has lines")
		}
		rec["name"] = "Renamed"
		doc.Sections["servers"][k] = syncRec{T: time.Now().UnixMilli() + 1000, V: mustJSON(rec)}
	}
	doc.Sections["future"] = syncSection{"x": {T: 1, V: mustJSON("kept")}}
	if err := os.WriteFile(filepath.Join(dav, "shared", accountFiles(t, dav)[0]), mustJSON(doc), 0o644); err != nil {
		t.Fatal(err)
	}
	pcB.sync(t)
	pcA.sync(t)
	pcB.sync(t)
	check("after v0.2.1", "Renamed", 2, "jf.example.com")
	doc = readDoc(t, dav)
	if len(doc.Sections["lines"]) != 1 || len(doc.Sections["future"]) != 1 {
		t.Errorf("sections: %v", doc.Sections)
	}

	time.Sleep(2 * time.Millisecond)
	_ = pcA.a.store.Update(func(s *store.State) {
		x := vfs.FirstLine(s.Servers[0])
		x.Lines = nil
		s.Servers[0] = vfs.NormalizeServer(x)
	})
	pcA.sync(t)
	pcB.sync(t)
	pcA.sync(t)
	check("removed", "Renamed", 0, "10.0.0.2")
}
