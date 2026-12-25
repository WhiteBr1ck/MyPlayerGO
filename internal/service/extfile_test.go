package service

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/extcat"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func bdjEntry(z []byte, sum, url string) extcat.Entry {
	return extcat.Entry{ID: extBDJ, Platform: extcat.CurrentPlatform(), Version: "1.0", Size: int64(len(z)), SHA256: sum, URL: url}
}

func useMirrors(t *testing.T, urls ...string) {
	old := extMirrors
	extMirrors = func(string) []string { return urls }
	t.Cleanup(func() { extMirrors = old })
}

func parts(root string) []os.DirEntry {
	es, _ := os.ReadDir(extPartsDir(root))
	return es
}

func saveZip(t *testing.T, data []byte) string {
	p := filepath.Join(t.TempDir(), "a.zip")
	if err := os.WriteFile(p, data, 0o644); err != nil {
		t.Fatal(err)
	}
	return p
}

// No online catalogue, GitHub refuses the zip: the built-in snapshot says
// what it is, a mirror has it.
func TestExtensionInstallFromSnapshotAndMirror(t *testing.T) {
	noCatalog(t)
	z, sum := bdjZip(t)
	gone := httptest.NewServer(http.NotFoundHandler())
	defer gone.Close()
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: []extcat.Entry{bdjEntry(z, sum, gone.URL+"/bdj.zip")}})
	useMirrors(t, serveBytes(t, z, nil).URL)

	a := newTestAPI(t)
	a.syncExtensions()
	if e := find(a.store.Snapshot().Extensions, extBDJ); e.SizeBytes != int64(len(z)) {
		t.Fatalf("size before any download: %+v", e)
	}
	if c := a.ExtensionCatalog(false); c.State != "none" || len(c.Items) != 1 || c.Items[0].Size != int64(len(z)) {
		t.Fatalf("catalogue: %+v", c)
	}
	if _, err := a.ExtensionInstall(extBDJ); err != nil {
		t.Fatal(err)
	}
	if !a.extInstalled(extBDJ) {
		t.Fatal("not installed")
	}
	if _, err := os.Stat(extPartsDir(a.store.DataDir)); !os.IsNotExist(err) {
		t.Fatal("the download should be gone")
	}
}

// An online catalogue wins over the snapshot.
func TestOnlineCatalogWins(t *testing.T) {
	z, sum := bdjZip(t)
	srv := catalogServer(t, nil, []extcat.Entry{bdjEntry(z, sum, "new.zip")}, nil)
	useCatalog(t, srv.URL+"/rel/extensions.json")
	old := bdjEntry(z, sum, "https://example.invalid/old.zip")
	old.Size, old.Version = 1, "0.9"
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: []extcat.Entry{old}})
	a := newTestAPI(t)
	a.syncExtensions()
	if e := find(a.store.Snapshot().Extensions, extBDJ); e.SizeBytes != 1 {
		t.Fatalf("before: %+v", e)
	}
	if c := a.ExtensionCatalog(false); c.State != "ok" || c.Items[0].Version != "1.0" {
		t.Fatalf("%+v", c)
	}
	if e := find(a.store.Snapshot().Extensions, extBDJ); e.SizeBytes != int64(len(z)) {
		t.Fatalf("after: %+v", e)
	}
}

// The labels an older version saved go; one the catalogue lacks has its own.
func TestSavedSizeLabelsAreRefreshed(t *testing.T) {
	noCatalog(t)
	a := newTestAPI(t)
	_ = a.store.Update(func(st *store.State) {
		for i := range st.Extensions {
			st.Extensions[i].Size, st.Extensions[i].SizeBytes = "126 MB", 5
		}
	})
	a.syncExtensions()
	exts := a.store.Snapshot().Extensions
	if e := find(exts, extBDJ); e.Size != "" || e.SizeBytes != 0 {
		t.Fatalf("bdj: %+v", e)
	}
	if e := find(exts, "ext-speech-subtitles"); e.Size != "197 MB" || e.SizeBytes != 0 {
		t.Fatalf("speech: %+v", e)
	}
}

// A download given up says where the browser gets the zip; the part stays,
// and the app's next start goes on from it.
func TestExtensionDownloadFailsThenResumes(t *testing.T) {
	z, sum := bdjZip(t)
	refuse := true
	var asked string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if refuse {
			http.Error(w, "no", http.StatusForbidden)
			return
		}
		asked = r.Header.Get("Range")
		http.ServeContent(w, r, "a.zip", time.Time{}, bytes.NewReader(z))
	}))
	defer srv.Close()
	useMirrors(t)
	root := t.TempDir()
	src, err := entrySource(bdjEntry(z, sum, srv.URL), extSources[extBDJ])
	if err != nil {
		t.Fatal(err)
	}
	_ = os.MkdirAll(extPartsDir(root), 0o755)
	part := filepath.Join(extPartsDir(root), sum+".part")
	_ = os.WriteFile(part, z[:100], 0o644)
	err = installExtension(context.Background(), srv.Client(), src, root, func(ExtensionProgress) {})
	if _, ok := err.(extDownloadError); !ok || !strings.Contains(err.Error(), "403") {
		t.Fatalf("refused: %v", err)
	}

	a := &AppAPI{store: store.NewManager(t.TempDir())}
	a.store.DataDir = root
	old := filepath.Join(extPartsDir(root), "old.part")
	_ = os.WriteFile(old, z, 0o644)
	long := time.Now().Add(-2 * extPartKeep)
	_ = os.Chtimes(old, long, long)
	a.dropExtLeftovers()
	if es := parts(root); len(es) != 1 || es[0].Name() != sum+".part" {
		t.Fatalf("after a start: %v", es)
	}

	refuse = false
	if err := installExtension(context.Background(), srv.Client(), src, root, func(ExtensionProgress) {}); err != nil {
		t.Fatal(err)
	}
	if asked != "bytes=100-" || !mpv.BDJValid(mpv.BDJDir(root)) {
		t.Fatalf("asked %q", asked)
	}
}

func TestExtensionInstallFile(t *testing.T) {
	noCatalog(t)
	z, sum := bdjZip(t)
	other, otherSum := zipOf(t, map[string]string{"x": "for another system"})
	late, lateSum := zipOf(t, map[string]string{"y": "for a later app, this one"})
	entries := []extcat.Entry{
		// The id of builds up to 0.0.2 shares its zip with 画面增强's.
		{ID: extAnime4K, Version: "4.0.1", Size: int64(len(z)), SHA256: sum, URL: "a.zip"},
		{ID: extBDJ, Platform: "plan9-386", Version: "1.0", Size: int64(len(other)), SHA256: otherSum, URL: "o.zip"},
		{ID: extBDJ, Platform: extcat.CurrentPlatform(), Version: "2.0", Size: int64(len(late)), SHA256: lateSum, URL: "l.zip", MinApp: "99.0.0"},
		bdjEntry(z, sum, "b.zip"),
	}
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: entries})
	ver := buildinfo.Version
	buildinfo.Version = "0.1.0"
	t.Cleanup(func() { buildinfo.Version = ver })

	a := newTestAPI(t)
	a.syncExtensions()
	unknown, _ := zipOf(t, map[string]string{"z": "whatever"})
	changed := bytes.Clone(z)
	changed[len(changed)/2] ^= 1
	if _, err := a.installExtFile(saveZip(t, changed)); err == nil || err.Error() != i18n.T("ext.err.fileUnknown") {
		t.Errorf("changed: %v", err)
	}
	for want, data := range map[string][]byte{
		i18n.T("ext.err.fileUnknown"):        unknown,
		i18n.T("ext.err.fileOtherSystem"):    other,
		i18n.T("ext.err.needApp", "v99.0.0"): late,
	} {
		if _, err := a.installExtFile(saveZip(t, data)); err == nil || err.Error() != want {
			t.Errorf("want %q, got %v", want, err)
		}
	}
	if a.extInstalled(extBDJ) {
		t.Fatal("nothing should be installed")
	}
	id, err := a.installExtFile(saveZip(t, z))
	if err != nil || id != extBDJ {
		t.Fatal(id, err)
	}
	if e := find(a.store.Snapshot().Extensions, extBDJ); !e.Installed || !e.Enabled || e.Version != "1.0" {
		t.Fatalf("%+v", e)
	}
	if m, _ := extcat.ReadMarker(mpv.BDJDir(a.store.DataDir)); m.SHA256 != sum {
		t.Fatalf("marker %+v", m)
	}
	if len(parts(a.store.DataDir)) != 0 {
		t.Fatal("copy left behind")
	}
}

// A zip only the online catalogue knows (published after this build).
func TestExtensionInstallFileKnownOnline(t *testing.T) {
	z, sum := bdjZip(t)
	srv := catalogServer(t, nil, []extcat.Entry{bdjEntry(z, sum, "b.zip")}, nil)
	useCatalog(t, srv.URL+"/rel/extensions.json")
	a := newTestAPI(t)
	if _, err := a.installExtFile(saveZip(t, z)); err != nil {
		t.Fatal(err)
	}
}

// The file wins over a download that gets nowhere, and whoever waits for
// that download gets the file's result.
func TestExtensionInstallFileReplacesDownload(t *testing.T) {
	noCatalog(t)
	z, sum := bdjZip(t)
	asked := make(chan struct{}, 9)
	hang := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked <- struct{}{}
		<-r.Context().Done()
	}))
	defer hang.Close()
	useMirrors(t)
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: []extcat.Entry{bdjEntry(z, sum, hang.URL)}})
	a := newTestAPI(t)
	first := make(chan error, 1)
	go func() {
		_, err := a.ExtensionInstall(extBDJ)
		first <- err
	}()
	<-asked
	if _, err := a.installExtFile(saveZip(t, z)); err != nil {
		t.Fatal(err)
	}
	if err := <-first; err != nil || !a.extInstalled(extBDJ) || a.ExtensionStatus(extBDJ).Phase != "" {
		t.Fatalf("the download's waiter: %v", err)
	}
}

// Stopped, a download says so and leaves no error behind.
func TestExtensionCancel(t *testing.T) {
	noCatalog(t)
	z, sum := bdjZip(t)
	asked := make(chan struct{}, 9)
	hang := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked <- struct{}{}
		<-r.Context().Done()
	}))
	defer hang.Close()
	useMirrors(t)
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: []extcat.Entry{bdjEntry(z, sum, hang.URL)}})
	a := newTestAPI(t)
	first := make(chan error, 1)
	go func() {
		_, err := a.ExtensionInstall(extBDJ)
		first <- err
	}()
	<-asked
	a.ExtensionCancel(extBDJ)
	select {
	case err := <-first:
		if err != errExtStopped || a.extInstalled(extBDJ) || a.ExtensionStatus(extBDJ).Phase != "" {
			t.Fatal(err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("still running")
	}
}
