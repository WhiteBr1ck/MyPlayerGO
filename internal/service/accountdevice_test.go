package service

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

const (
	phoneRoot = "/private/var/mobile/Containers/Data/Application/0A1B"
	pcFolder  = `D:\Films`
	pcFilm    = `D:\Films\Dune.mkv`
	nasFilm   = "smb://nas/movies/Heat.mkv"
)

func nas(id string) store.MountServer {
	return store.MountServer{ID: id, Name: "NAS", Protocol: "SMB", Host: "nas", Path: "movies"}
}

// asPhone runs f as the iOS app does.
func (pc *testPC) asPhone(f func()) {
	SyncDeviceFiles = false
	defer func() { SyncDeviceFiles = true }()
	f()
}

func phoneSync(t *testing.T, pc *testPC) {
	t.Helper()
	pc.asPhone(func() { pc.sync(t) })
}

// deviceDesktop is a PC with folders and files of its own disks.
func deviceDesktop(t *testing.T, port int) *testPC {
	pc := newTestPC(t, "Alice", port)
	_ = pc.a.store.Update(func(s *store.State) {
		s.Servers = []store.MountServer{nas("srv-pc")}
		s.Shortcuts = []store.FolderShortcut{{ID: "sc-1", Name: "Films <HD> & more", Path: pcFolder}}
		s.Pins = []store.SidebarPin{{ID: "p1", ServerID: "sc-1", Kind: "shortcut", Path: `D:\Films\SciFi`, Name: "SciFi"}, {ID: "p2", ServerID: "srv-pc", Kind: "server", Path: "/A", Name: "A"}}
		s.SidebarOrder = []string{"pin:p1", "server:srv-pc", "shortcut:sc-1", "pin:p2"}
		s.History = []store.HistoryEntry{
			{MediaID: "m1", Title: "Dune", Path: pcFilm, ServerID: "local", PlayedAt: 1000, PositionSec: 60},
			{MediaID: "m2", Title: "Heat", Path: nasFilm, ServerID: "srv-pc", PlayedAt: 2000, PositionSec: 70},
		}
		s.FavoriteIDs = []string{"file:" + pcFilm, "m2"}
		s.Watched = []string{"file:" + pcFilm}
		s.Settings.BlurayMenuEnabled = true
	})
	pc.run(func(a *AppAPI) {
		_ = a.meta().store.Put("local|"+pcFilm, scrape.Meta{Source: "custom", Custom: true, Locked: true, Kind: "movie", Title: "沙丘"})
	})
	return pc
}

// devicePhone is a phone with a folder, a film of its own and a download.
func devicePhone(t *testing.T, port int, n string) *testPC {
	pc := newTestPC(t, "Alice", port)
	root := phoneRoot + n
	_ = pc.a.store.Update(func(s *store.State) {
		s.Servers = []store.MountServer{nas("srv-ph")}
		s.Settings.DownloadDir = root + "/Documents/Downloads"
		s.Settings.BlurayMenuEnabled = false
		s.Shortcuts = []store.FolderShortcut{{ID: "dev-1", Name: "Phone", Path: root + "/Folder"}}
		s.Pins = []store.SidebarPin{{ID: "q1", ServerID: "dev-1", Kind: "shortcut", Path: root + "/Folder/Sub", Name: "Sub"}}
		s.SidebarOrder = []string{"shortcut:dev-1", "server:srv-ph", "pin:q1"}
		s.History = []store.HistoryEntry{
			{MediaID: "file:" + root + "/Clip.mov", Title: "Clip", Path: root + "/Clip.mov", ServerID: "local", PlayedAt: 5000, PositionSec: 9},
			// One file of a downloaded folder, known only by its copy.
			{MediaID: "d1", Title: "Copy", Path: root + "/Documents/Downloads/Show/E1.mkv", ServerID: "srv-ph", PlayedAt: 5100, PositionSec: 9},
		}
		s.FavoriteIDs = []string{"file:" + root + "/Clip.mov"}
		s.Watched = []string{"file:" + root + "/Clip.mov"}
	})
	pc.run(func(a *AppAPI) {
		_ = a.meta().store.Put("local|"+root+"/Clip.mov", scrape.Meta{Source: "custom", Custom: true, Locked: true, Kind: "movie", Title: "手机"})
	})
	return pc
}

func cloudDoc(t *testing.T, dav string) (accountDoc, string) {
	t.Helper()
	files := accountFiles(t, dav)
	if len(files) != 1 {
		t.Fatalf("account files: %v", files)
	}
	raw, err := os.ReadFile(filepath.Join(dav, "shared", files[0]))
	if err != nil {
		t.Fatal(err)
	}
	var d accountDoc
	if err := json.Unmarshal(raw, &d); err != nil {
		t.Fatal(err)
	}
	return d, string(raw)
}

// deviceItems are the PC's items in the account that a phone leaves alone,
// as they are written.
func deviceItems(t *testing.T, d accountDoc) map[string]string {
	t.Helper()
	fk := folderKey(pcFolder)
	out := map[string]string{}
	for _, k := range [][2]string{
		{"shortcuts", fk}, {"pins", fk + `|D:\Films\SciFi`}, {"history", "@local|" + pcFilm}, {"corrections", "@local|" + pcFilm},
		{"favorites", "file:" + pcFilm}, {"watched", "file:" + pcFilm}, {"sidebar", sidebarOrderKey}, {"settings", "app.blurayMenuEnabled"},
	} {
		r, ok := d.Sections[k[0]][k[1]]
		if !ok || r.Del {
			t.Fatalf("%s %s is not in the account: %+v", k[0], k[1], r)
		}
		b, _ := json.Marshal(r)
		out[k[0]+" "+k[1]] = string(b)
	}
	return out
}

func sameItems(t *testing.T, when string, want, got map[string]string) {
	t.Helper()
	for k, v := range want {
		if got[k] != v {
			t.Errorf("%s: %s\n was %s\n is  %s", when, k, v, got[k])
		}
	}
}

func noPhonePaths(t *testing.T, when, raw string) {
	t.Helper()
	if strings.Contains(strings.ToLower(raw), "/private/var") {
		t.Errorf("%s: the account's file holds a path of the phone", when)
	}
}

func checkPhone(t *testing.T, pc *testPC, n string) {
	t.Helper()
	root := phoneRoot + n
	s := pc.a.store.Snapshot()
	if len(s.Shortcuts) != 1 || s.Shortcuts[0].Path != root+"/Folder" {
		t.Errorf("the phone's folders: %+v", s.Shortcuts)
	}
	have := historyPaths(s)
	if have[pcFilm] || !have[nasFilm] || !have[root+"/Clip.mov"] || !have[root+"/Documents/Downloads/Show/E1.mkv"] {
		t.Errorf("the phone's history: %v", have)
	}
	if strings.Contains(strings.Join(append(s.FavoriteIDs, s.Watched...), " "), `D:\`) || len(s.Watched) != 1 {
		t.Errorf("the phone's marks: %v %v", s.FavoriteIDs, s.Watched)
	}
	if strings.Join(s.SidebarOrder, " ") != "shortcut:dev-1 server:srv-ph pin:q1" {
		t.Errorf("the phone's order: %v", s.SidebarOrder)
	}
	if s.Settings.BlurayMenuEnabled {
		t.Error("disc menus were switched on on the phone")
	}
	if _, ok := pc.a.meta().store.Corrections()["local|"+pcFilm]; ok {
		t.Error("a correction of the PC's film came to the phone")
	}
	raw, _ := os.ReadFile(ledgerPath(pc.a.store.AccountDir()))
	for _, bad := range []string{"/private/var", "/Private/Var", `D:\\`, "d:/films", "@local", "blurayMenuEnabled", `"order"`} {
		if strings.Contains(string(raw), bad) {
			t.Errorf("the phone's ledger notes %q", bad)
		}
	}
}

func checkDesktop(t *testing.T, pc *testPC) {
	t.Helper()
	s := pc.a.store.Snapshot()
	if len(s.Shortcuts) != 1 || s.Shortcuts[0].Path != pcFolder || len(s.Pins) != 2 {
		t.Errorf("the PC's folders and pins: %+v %+v", s.Shortcuts, s.Pins)
	}
	have := historyPaths(s)
	if len(have) != 2 || !have[pcFilm] || !have[nasFilm] {
		t.Errorf("the PC's history: %v", have)
	}
	if strings.Join(s.SidebarOrder, " ") != "pin:p1 server:srv-pc shortcut:sc-1 pin:p2" {
		t.Errorf("the PC's order: %v", s.SidebarOrder)
	}
	if !s.Settings.BlurayMenuEnabled || len(s.FavoriteIDs) != 2 || len(s.Watched) != 1 {
		t.Errorf("the PC's marks: %v %v %v", s.Settings.BlurayMenuEnabled, s.FavoriteIDs, s.Watched)
	}
}

func TestPhoneKeepsDeviceFiles(t *testing.T) {
	dav, port := testDav(t)
	pc, phone := deviceDesktop(t, port), devicePhone(t, port, "")
	pc.sync(t)
	d, _ := cloudDoc(t, dav)
	want := deviceItems(t, d)
	for i := range 3 {
		phoneSync(t, phone)
		d, raw := cloudDoc(t, dav)
		sameItems(t, "after the phone", want, deviceItems(t, d))
		noPhonePaths(t, "after the phone", raw)
		phone.run(func(*AppAPI) { checkPhone(t, phone, "") })
		pc.sync(t)
		checkDesktop(t, pc)
		// Real changes go on travelling both ways.
		if i == 0 {
			_ = phone.a.store.Update(func(s *store.State) { s.FavoriteIDs = append(s.FavoriteIDs, "m9") })
			phoneSync(t, phone)
			pc.sync(t)
			if l := pc.a.store.Snapshot().FavoriteIDs; len(l) != 3 {
				t.Errorf("the phone's favourite didn't arrive: %v", l)
			}
			_ = pc.a.store.Update(func(s *store.State) { s.FavoriteIDs = []string{"file:" + pcFilm, "m2"} })
			pc.sync(t)
		}
	}
	// What the PC removes is gone from the account, and nothing brings it back.
	_ = pc.a.store.Update(func(s *store.State) { s.Shortcuts, s.Pins = nil, s.Pins[1:] })
	pc.sync(t)
	phoneSync(t, phone)
	pc.sync(t)
	if l := pc.a.store.Snapshot().Shortcuts; len(l) != 0 {
		t.Errorf("a removed folder came back: %+v", l)
	}
}

func TestPhoneSyncsFirst(t *testing.T) {
	dav, port := testDav(t)
	phone, pc := devicePhone(t, port, ""), deviceDesktop(t, port)
	phoneSync(t, phone)
	d, raw := cloudDoc(t, dav)
	noPhonePaths(t, "the first sync", raw)
	if len(d.Sections["shortcuts"])+len(d.Sections["sidebar"]) != 0 {
		t.Errorf("the phone sent folders: %+v %+v", d.Sections["shortcuts"], d.Sections["sidebar"])
	}
	pc.sync(t)
	checkDesktop(t, pc)
	d, _ = cloudDoc(t, dav)
	want := deviceItems(t, d)
	phoneSync(t, phone)
	pc.sync(t)
	d, raw = cloudDoc(t, dav)
	sameItems(t, "after both", want, deviceItems(t, d))
	noPhonePaths(t, "after both", raw)
	checkDesktop(t, pc)
}

func TestTwoPhones(t *testing.T) {
	dav, port := testDav(t)
	pc, one, two := deviceDesktop(t, port), devicePhone(t, port, "1"), devicePhone(t, port, "2")
	pc.sync(t)
	d, _ := cloudDoc(t, dav)
	want := deviceItems(t, d)
	for range 2 {
		phoneSync(t, one)
		phoneSync(t, two)
	}
	d, raw := cloudDoc(t, dav)
	sameItems(t, "after two phones", want, deviceItems(t, d))
	noPhonePaths(t, "after two phones", raw)
	one.run(func(*AppAPI) { checkPhone(t, one, "1") })
	two.run(func(*AppAPI) { checkPhone(t, two, "2") })
	pc.sync(t)
	checkDesktop(t, pc)
}

// A ledger that noted such items before (a build without the switch) makes
// no removals of them.
func TestPhoneForgetsNotedDeviceFiles(t *testing.T) {
	dav, port := testDav(t)
	pc, phone := deviceDesktop(t, port), devicePhone(t, port, "")
	pc.sync(t)
	d, _ := cloudDoc(t, dav)
	want := deviceItems(t, d)
	phone.run(func(a *AppAPI) {
		s := a.acct()
		s.led, s.loaded = syncLedger{Version: 1, Sections: map[string]map[string]ledgerRec{
			"shortcuts": {folderKey(pcFolder): {H: "x", T: 1}}, "history": {"@local|" + pcFilm: {H: "x", T: 1}}, "sidebar": {sidebarOrderKey: {H: "x", T: 1}},
		}}, true
	})
	phoneSync(t, phone)
	d, _ = cloudDoc(t, dav)
	sameItems(t, "after the phone", want, deviceItems(t, d))
}

// What a download is played from doesn't show in what syncs.
func TestDownloadPathsDontTravel(t *testing.T) {
	dav, port := testDav(t)
	phone := devicePhone(t, port, "")
	copyOf := filepath.Join(t.TempDir(), "Heat.mkv")
	if err := os.WriteFile(copyOf, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	e := dlEntry{}
	e.ServerID, e.Path, e.LocalPath, e.State = "srv-ph", nasFilm, copyOf, "done"
	p, _, ok := matchLocalCopy([]dlEntry{e}, mpv.PlayRequest{Path: nasFilm, ServerID: "srv-ph"}, fileExists)
	if !ok || p != copyOf {
		t.Fatalf("no copy found: %q", p)
	}
	phone.run(func(a *AppAPI) {
		a.recordHistory(mpv.PlayRequest{Path: copyOf, DisplayPath: nasFilm, LocalCopy: true, ServerID: "srv-ph", MediaID: "m2", Title: "Heat"}, 60, 900, false)
	})
	phoneSync(t, phone)
	d, raw := cloudDoc(t, dav)
	if _, ok := d.Sections["history"]["smb://nas:445/movies|"+nasFilm]; !ok {
		t.Errorf("the film's own address isn't in the account: %v", d.Sections["history"])
	}
	if strings.Contains(raw, copyOf) || strings.Contains(raw, "Downloads") {
		t.Error("the account's file holds the path of a download")
	}
	noPhonePaths(t, "with a download", raw)
}

// The default: folders and local files sync between PCs as they did.
func TestDeviceFilesSyncBetweenPCs(t *testing.T) {
	if !SyncDeviceFiles {
		t.Fatal("the default must be on")
	}
	_, port := testDav(t)
	a, b := deviceDesktop(t, port), newTestPC(t, "Alice", port)
	a.sync(t)
	b.sync(t)
	s := b.a.store.Snapshot()
	if len(s.Shortcuts) != 1 || s.Shortcuts[0].Path != pcFolder || len(s.Pins) != 2 || len(s.SidebarOrder) != 4 {
		t.Errorf("folders: %+v %+v %v", s.Shortcuts, s.Pins, s.SidebarOrder)
	}
	if h := historyPaths(s); !h[pcFilm] || !h[nasFilm] || len(s.FavoriteIDs) != 2 || len(s.Watched) != 1 || !s.Settings.BlurayMenuEnabled {
		t.Errorf("items: %v %v %v", h, s.FavoriteIDs, s.Watched)
	}
}
