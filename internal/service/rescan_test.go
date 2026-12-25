package service

import (
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func TestRescanDue(t *testing.T) {
	now := time.Now()
	drive := store.MountServer{Protocol: "WebDAV", Host: "quark-00112233aa.drive.invalid", Path: "/dav/quark-00112233aa", LibraryPaths: []string{"/a"}}
	nas := store.MountServer{Protocol: "WebDAV", Host: "nas.lan", LibraryPaths: []string{"/a"}}
	at := func(s store.MountServer, rescan string) store.MountServer { s.Rescan = rescan; return s }
	for _, c := range []struct {
		name string
		srv  store.MountServer
		ago  time.Duration
		due  bool
	}{
		{"drive, an hour ago", drive, time.Hour, false},
		{"drive, yesterday", drive, 25 * time.Hour, true},
		{"drive, each launch", at(drive, "start"), time.Minute, true},
		{"drive, by hand", at(drive, "manual"), 9000 * time.Hour, false},
		{"WebDAV", nas, time.Minute, true},
		{"WebDAV, weekly", at(nas, "7d"), 100 * time.Hour, false},
	} {
		n := scanNote{At: now.Add(-c.ago).UnixMilli(), Of: scanOf(c.srv)}
		if g := rescanDue(c.srv, n, now); g != c.due {
			t.Errorf("%s: due %v", c.name, g)
		}
	}
	n := scanNote{At: now.UnixMilli(), Of: scanOf(drive)}
	drive.LibraryPaths = append(drive.LibraryPaths, "/b")
	if !rescanDue(drive, n, now) || !rescanDue(at(drive, "manual"), scanNote{}, now) {
		t.Error("another folder, or never read: not due")
	}
}

// What a refresh of one server found is there at the next launch, which
// doesn't read it again.
func TestKeepScan(t *testing.T) {
	a := newTestAPI(t)
	a.gateway = &vfs.Gateway{BaseURL: "http://127.0.0.1:1"}
	srv := store.MountServer{ID: "w", Name: "w", Protocol: "WebDAV", Scheme: "http", Host: "127.0.0.1", Port: 1, LibraryPaths: []string{"/a"}, Rescan: "manual"}
	_ = a.store.Update(func(st *store.State) { st.Settings.SearchIndexOff = true; st.Servers = []store.MountServer{srv} })
	a.writeLibraryCache([]vfs.MediaItem{{ID: "old", ServerID: "w"}, {ID: "else", ServerID: "x"}}, nil)
	a.keepScan(srv, []vfs.MediaItem{{ID: "new", ServerID: "w"}})
	if l := a.ScanAllSources(); len(l) != 1 || l[0].ID != "new" {
		t.Fatalf("%+v", l)
	}
	if l := a.ScanAllSources(); len(l) != 1 || l[0].ID != "new" || statusOf(a, "w").Status == "error" {
		t.Fatalf("second launch: %+v", l)
	}
}
