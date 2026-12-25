package service

import (
	"archive/zip"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/drives"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/extcat"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/shaders"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/speech"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subsync"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subtrans"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/update"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

/*
 * Extensions (Settings › 扩展插件). None ship with the app: 蓝光菜单 (the
 * BD-J runtime), 画面增强 (Anime4K's shaders; installing it turns the
 * whole feature on), HDR 分析 (its shader, stamped with the ABI this build
 * expects) are fetched on request from
 * the extension catalogue (package extcat: one "extensions" release of the
 * app's repository with a zip per package and extensions.json; a snapshot
 * of that built into the app stands in when it can't be read), checked
 * against the manifest's SHA-256 and unpacked into <data>\extensions\<dir>,
 * with a marker that records the version (ExtensionCatalog says when a
 * newer one is out). A download goes on where it broke off, after a restart
 * too, and turns to mirrors when GitHub fails (update.Get); a zip the user
 * got another way installs from the file (ExtensionInstallFile). 画面增强
 * falls back to Anime4K's official release when no catalogue has it. An HDR
 * 分析 of another ABI counts as
 * installed but outdated: mpv never loads it, the page offers its update.
 * A part that is switched off, missing, or whose extension is off is taken
 * out of every 画质增强 setup sent to mpv; a disc without 蓝光菜单 plays
 * its main feature directly (bluray.go).
 *
 * A download reports its progress as ExtensionProgressEvent to every
 * window (ExtensionStatus answers a page that opens mid-download), and any
 * change to the list goes out as ExtensionsEvent.
 */

const (
	// extEnhance is 画面增强: Anime4K's shaders, and with them the feature.
	extEnhance = store.EnhanceExtensionID
	// extAnime4K is what builds up to 0.0.2 called 画面增强's download;
	// a request for it is one for extEnhance.
	extAnime4K = "ext-anime4k"
	// extBDJ is 蓝光菜单 (libbluray's BD-J jars and a Java runtime).
	extBDJ = "ext-bdj-menu"
	// extHDR is HDR 分析 (its shader).
	extHDR = "ext-hdr-falsecolor"
	// extOLEDRetired was the OLED 暗室 mapping preset (up to 0.0.15): its
	// folder is removed at launch.
	extOLEDRetired = "oled-preset"
)

// extID is the extension a request names (the old Anime4K id included).
func extID(id string) string {
	if id == extAnime4K {
		return extEnhance
	}
	return id
}

// extSource is how a downloadable extension is fetched and laid out.
type extSource struct {
	// ID is the extension (its marker records it).
	ID string
	// URL, SHA256 and Size are the archive's (the catalogue's entry, or the
	// built-in fallback); an empty URL has no fallback. Size is for progress
	// when the server sends none; MaxSize stops a runaway download.
	URL     string
	SHA256  string
	Size    int64
	MaxSize int64
	// Listed: the catalogue describes the archive, so Size is exact and
	// mirrors may serve it.
	Listed bool
	// Version is what the archive installs.
	Version string
	// Files are the archive entries kept (matched by base name; nil keeps
	// the whole archive, folders included); Notes extra files written beside
	// them (name → text).
	Files []string
	Notes map[string]string
	// Dir is the install folder under the data folder; Installed says the
	// data folder has it; Valid checks an unpacked folder; Legacy is the
	// folder of builds that bundled it ("" when absent).
	Dir       func(root string) string
	Installed func(root string) bool
	Valid     func(dir string) bool
	Legacy    func(portableRoot string) string
	// More are further folders that go with it when it is removed; Program
	// is one of its programs that may still run then.
	More    []func(root string) string
	Program func(root string) string
	// Outdated says an installed copy doesn't fit this build (nil: never);
	// ABI is the catalogue entry's ABI this build takes (0: any).
	Outdated func(root string) bool
	ABI      int
}

// extSources are the downloadable extensions (tests swap the URL).
var extSources = map[string]extSource{
	extEnhance: {
		ID:        extEnhance,
		URL:       mpv.Anime4KUpstreamURL,
		SHA256:    mpv.Anime4KUpstreamSHA256,
		Size:      mpv.Anime4KUpstreamSize,
		MaxSize:   16 << 20,
		Version:   "1.0",
		Files:     mpv.Anime4KFiles(),
		Notes:     map[string]string{"LICENSE.txt": mpv.Anime4KLicense},
		Dir:       mpv.Anime4KDir,
		Installed: mpv.Anime4KInstalled,
		Valid:     mpv.Anime4KValid,
	},
	extHDR: {
		ID:        extHDR,
		Version:   "1.1",
		Dir:       mpv.HDRAnalysisDir,
		Installed: func(root string) bool { return mpv.HDRAnalysisValid(mpv.HDRAnalysisDir(root)) },
		Valid:     mpv.HDRAnalysisValid,
		Outdated:  func(root string) bool { return mpv.HDRAnalysisState(mpv.HDRAnalysisDir(root)) == "outdated" },
		ABI:       shaders.HDRAnalysisABI,
	},
	subsync.ID: {
		ID:        subsync.ID,
		Version:   "1.0",
		Dir:       subsync.Dir,
		Installed: func(root string) bool { return subsync.Valid(subsync.Dir(root), extcat.CurrentPlatform()) },
		Valid:     func(dir string) bool { return subsync.Valid(dir, extcat.CurrentPlatform()) },
	},
	speech.ID: {
		ID:        speech.ID,
		MaxSize:   400 << 20,
		Version:   "1.0",
		Dir:       speech.Dir,
		Installed: func(root string) bool { return speech.Valid(speech.Dir(root), extcat.CurrentPlatform()) },
		Valid:     func(dir string) bool { return speech.Valid(dir, extcat.CurrentPlatform()) },
	},
	extSubTrans: {
		ID:        extSubTrans,
		Version:   "1.0",
		Dir:       subtrans.Dir,
		Installed: func(root string) bool { return subtrans.Valid(subtrans.Dir(root)) },
		Valid:     subtrans.Valid,
	},
	extBDJ: {
		ID:        extBDJ,
		Version:   "1.0",
		Dir:       mpv.BDJDir,
		Installed: func(root string) bool { return mpv.BDJValid(mpv.BDJDir(root)) },
		Valid:     mpv.BDJValid,
		Legacy:    mpv.LegacyBDJDir,
	},
	extNvidiaInterp: {
		ID:        extNvidiaInterp,
		Version:   "1.0",
		Dir:       mpv.NvidiaInterpDir,
		Installed: func(root string) bool { return mpv.NvidiaInterpValid(mpv.NvidiaInterpDir(root)) },
		Valid:     mpv.NvidiaInterpValid,
		More:      []func(root string) string{mpv.NvidiaVfxDir},
		Program:   mpv.NvidiaWorker,
	},
	extDrives: {
		ID:        extDrives,
		Version:   "1.0",
		Dir:       drives.ProgramDir,
		Installed: func(root string) bool { return drives.ProgramValid(drives.ProgramDir(root)) },
		Valid:     drives.ProgramValid,
	},
}

// ExtensionProgress is a download's state. Phase: "download", "verify",
// "extract", "done", "error" ("" when nothing runs).
type ExtensionProgress struct {
	ID    string `json:"id"`
	Phase string `json:"phase"`
	Bytes int64  `json:"bytes"`
	Total int64  `json:"total"`
	Error string `json:"error,omitempty"`
	// URL is the zip's address when its download failed for good: it can be
	// fetched in the browser and installed from the file.
	URL string `json:"url,omitempty"`
}

var (
	ExtensionProgressEvent = mygo.NewEvent[ExtensionProgress]("myplayergo:extension-progress")
	ExtensionsEvent        = mygo.NewEvent[[]store.ExtensionItem]("myplayergo:extensions")
)

// extJob is a download in flight; a second request for it waits on done.
type extJob struct {
	done   chan struct{}
	err    error
	prog   ExtensionProgress
	cancel context.CancelFunc // nil: it can't be stopped
	next   *extJob            // took over from this one (an install from a file)
}

var extJobs = struct {
	sync.Mutex
	m map[string]*extJob
}{m: map[string]*extJob{}}

// enhWant is the last 画质增强 setup the player asked for, before the
// extensions were taken out (put back when one is switched on again).
var enhWant = struct {
	sync.Mutex
	e   mpv.Enhance
	set bool
}{}

/* ---------- RPCs ---------- */

// ExtensionInstall downloads an extension (or its newer version), checks it
// and puts it in place; it returns the updated list. Progress arrives as
// ExtensionProgressEvent.
func (a *AppAPI) ExtensionInstall(id string) ([]store.ExtensionItem, error) {
	id = extID(id)
	base, ok := extSources[id]
	if !ok {
		return nil, errors.New(i18n.T("ext.err.noDownload"))
	}
	extJobs.Lock()
	job, running := extJobs.m[id]
	if !running {
		job = a.startExtJob(id, func(ctx context.Context, report func(ExtensionProgress)) (extSource, error) {
			src, err := extDownloadSource(ctx, id, base)
			if err != nil {
				return src, err
			}
			return src, installExtension(ctx, extClient(), src, a.store.DataDir, report)
		})
	}
	extJobs.Unlock()
	if err := job.wait(); err != nil {
		return nil, err
	}
	return a.store.Snapshot().Extensions, nil
}

// ExtensionInstallFile has the user pick an extension's zip, fetched some
// other way, and installs it; it returns the extension's id ("" when nothing
// was picked).
func (a *AppAPI) ExtensionInstallFile() (string, error) {
	a.mu.Lock()
	mw := a.mainWin
	a.mu.Unlock()
	paths, err := mygo.Dialog.Open(mygo.OpenDialogOptions{
		Parent:  mw,
		Title:   i18n.T("dialog.openExt.title"),
		Filters: []mygo.FileFilter{{Name: i18n.T("dialog.openExt.filter"), Extensions: []string{"zip"}}},
	})
	if err != nil || len(paths) == 0 {
		return "", nil
	}
	return a.installExtFile(paths[0])
}

// installExtFile installs the zip at file when a catalogue knows it; a
// download of the same extension in flight gives way.
func (a *AppAPI) installExtFile(file string) (string, error) {
	src, err := extFileSource(file)
	if err != nil {
		return "", err
	}
	extJobs.Lock()
	if old := extJobs.m[src.ID]; old != nil && old.cancel == nil {
		extJobs.Unlock()
		return "", errors.New(i18n.T("ext.err.downloading"))
	}
	job := a.startExtJob(src.ID, func(_ context.Context, report func(ExtensionProgress)) (extSource, error) {
		return src, installExtensionFile(file, src, a.store.DataDir, report)
	})
	extJobs.Unlock()
	return src.ID, job.wait()
}

// errExtStopped: the user stopped the download (the page shows no message).
var errExtStopped = errors.New("cancelled")

// ExtensionCancel stops an extension's download; what has arrived stays for
// the next time.
func (a *AppAPI) ExtensionCancel(id string) {
	extJobs.Lock()
	defer extJobs.Unlock()
	if j := extJobs.m[extID(id)]; j != nil && j.cancel != nil && j.prog.Phase == "download" {
		j.cancel()
	}
}

// wait waits for the job, or for the one that took over from it.
func (j *extJob) wait() error {
	<-j.done
	extJobs.Lock()
	next := j.next
	extJobs.Unlock()
	if next != nil {
		return next.wait()
	}
	return j.err
}

// startExtJob runs install as id's job (extJobs is locked), once the one in
// flight has ended: that one is cancelled, and its waiters get this one's
// result.
func (a *AppAPI) startExtJob(id string, install func(context.Context, func(ExtensionProgress)) (extSource, error)) *extJob {
	ctx, cancel := context.WithCancel(context.Background())
	begin := ExtensionProgress{ID: id, Phase: "download", Total: extKnownSize(id)}
	job := &extJob{done: make(chan struct{}), prog: begin, cancel: cancel}
	old := extJobs.m[id]
	if old != nil {
		old.next = job
		old.cancel()
	}
	extJobs.m[id] = job
	go func() {
		defer cancel()
		if old != nil {
			<-old.done
		}
		report := func(p ExtensionProgress) {
			p.ID = id
			extJobs.Lock()
			job.prog = p
			gone := job.next != nil
			extJobs.Unlock()
			if !gone {
				a.emitExtProgress(p)
			}
		}
		report(begin)
		src, err := install(ctx, report)
		if err == nil {
			// Installed into the data folder: the bundled copy of an older
			// build is no longer needed (best effort, it may be in use).
			if src.Legacy != nil {
				if old := src.Legacy(a.store.PortableRoot); old != "" {
					_ = removeDir(old)
				}
			}
			err = a.store.Update(func(st *store.State) {
				setExtInstalled(st.Extensions, id, true)
				setExtVersion(st.Extensions, id, src.Version)
			})
		}
		if err != nil && ctx.Err() != nil {
			err = errExtStopped
			report(ExtensionProgress{Phase: "stopped"})
		} else if err != nil {
			p := ExtensionProgress{Phase: "error", Error: err.Error()}
			if errors.As(err, &extDownloadError{}) && src.Listed {
				p.URL = src.URL
			}
			report(p)
		} else {
			extJobs.Lock()
			t := max(job.prog.Total, job.prog.Bytes)
			extJobs.Unlock()
			report(ExtensionProgress{Phase: "done", Bytes: t, Total: t})
		}
		job.err = err
		extJobs.Lock()
		if extJobs.m[id] == job {
			delete(extJobs.m, id)
		}
		extJobs.Unlock()
		close(job.done)
		if err == nil {
			a.extensionsChanged()
		}
	}()
	return job
}

// ExtensionUninstall removes a downloaded extension's files (the bundled
// copy of an older build too); it returns the updated list.
func (a *AppAPI) ExtensionUninstall(id string) ([]store.ExtensionItem, error) {
	id = extID(id)
	src, ok := extSources[id]
	if !ok {
		return nil, errors.New(i18n.T("ext.err.builtin"))
	}
	extJobs.Lock()
	_, running := extJobs.m[id]
	extJobs.Unlock()
	if running {
		return nil, errors.New(i18n.T("ext.err.downloading"))
	}
	if id == extNvidiaInterp {
		a.NvidiaVfxCancel()
	}
	if err := a.store.Update(func(st *store.State) { setExtInstalled(st.Extensions, id, false) }); err != nil {
		return nil, err
	}
	// mpv lets go of the shaders first, and OpenList ends.
	a.reapplyEnhance()
	if id == extDrives {
		stopDrives()
	}
	if id == speech.ID {
		a.SpeechStop()
	}
	if src.Program != nil {
		_ = winx.StopProgram(src.Program(a.store.DataDir))
	}
	dirs := []string{src.Dir(a.store.DataDir)}
	for _, more := range src.More {
		dirs = append(dirs, more(a.store.DataDir))
	}
	if src.Legacy != nil {
		if old := src.Legacy(a.store.PortableRoot); old != "" {
			dirs = append(dirs, old)
		}
	}
	for _, d := range dirs {
		if err := removeDir(d); err != nil {
			a.syncExtensions()
			a.extensionsChanged()
			return nil, errors.New(i18n.T("ext.err.delete", err))
		}
	}
	// HDR 分析 and a preset leave mpv with their files.
	a.extensionsChanged()
	return a.store.Snapshot().Extensions, nil
}

// ExtCatalogItem is a package as the catalogue offers it.
type ExtCatalogItem struct {
	ID      string `json:"id"`
	Version string `json:"version"`
	Size    int64  `json:"size"`
	// Newer: installed, and this version is newer. Compatible: this app
	// version can use it (else MinApp says which can). PlatformUnavailable:
	// the catalogue is live but has no archive for this OS/architecture yet.
	Newer               bool   `json:"newer"`
	Compatible          bool   `json:"compatible"`
	MinApp              string `json:"minApp,omitempty"`
	PlatformUnavailable bool   `json:"platformUnavailable,omitempty"`
}

// ExtCatalog is what 扩展插件 knows about the catalogue. State: "ok",
// "none" (not published yet) or "unavailable" (couldn't be read now): Items
// are then what was read before, or the built-in snapshot's.
// Installed maps each downloadable extension to its installed version
// ("" when it isn't installed).
type ExtCatalog struct {
	State     string            `json:"state"`
	Items     []ExtCatalogItem  `json:"items"`
	Installed map[string]string `json:"installed"`
}

// ExtensionCatalog reads the catalogue (cached for a few minutes; refresh
// reads it again) and says which installed extensions have an update.
func (a *AppAPI) ExtensionCatalog(refresh bool) ExtCatalog {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	m, err := extCatalog(ctx, refresh)
	if a.syncExtensions() { // the sizes may be news
		a.emitExtensions()
	}
	out := ExtCatalog{State: "ok", Items: []ExtCatalogItem{}, Installed: map[string]string{}}
	for id := range extSources {
		out.Installed[id] = a.extInstalledVersion(id)
	}
	switch {
	case errors.Is(err, extcat.ErrNoCatalog):
		out.State = "none"
	case err != nil:
		out.State = "unavailable"
	}
	if m == nil {
		return out
	}
	curPlat := extcat.CurrentPlatform()
	matched := map[string]bool{}
	otherPlat := map[string]bool{}
	for _, e := range m.Extensions {
		if _, ok := extSources[e.ID]; !ok {
			continue
		}
		if !e.MatchesPlatform(curPlat) {
			otherPlat[e.ID] = true
			continue
		}
		matched[e.ID] = true
		it := ExtCatalogItem{ID: e.ID, Version: e.Version, Size: e.Size, MinApp: e.MinApp, Compatible: extCompatible(e)}
		if cur := out.Installed[e.ID]; cur != "" && it.Compatible {
			// An outdated copy takes any version that fits this build.
			it.Newer = extcat.Newer(e.Version, cur) || a.extOutdated(e.ID)
		}
		out.Items = append(out.Items, it)
	}
	for id, src := range extSources {
		if matched[id] || src.URL != "" {
			continue
		}
		if otherPlat[id] {
			out.Items = append(out.Items, ExtCatalogItem{ID: id, PlatformUnavailable: true})
		}
	}
	return out
}

// ExtensionStatus is the download of id in flight (Phase "" for none).
func (a *AppAPI) ExtensionStatus(id string) ExtensionProgress {
	id = extID(id)
	extJobs.Lock()
	defer extJobs.Unlock()
	if j, ok := extJobs.m[id]; ok {
		return j.prog
	}
	return ExtensionProgress{ID: id}
}

/* ---------- The list ---------- */

// setExtInstalled marks the download id installed or not (installing
// switches it on; 画面增强's Anime4K part follows it).
func setExtInstalled(exts []store.ExtensionItem, id string, on bool) {
	for i := range exts {
		e := &exts[i]
		if e.ID != id {
			continue
		}
		e.Installed = on
		if on {
			e.Enabled, e.Outdated = true, false
		}
		if id == extEnhance {
			f := enhanceParts(e)
			f.Anime4KInstalled = on
			if on {
				f.Anime4K = true
			}
		}
	}
}

// setExtVersion records the version a download installed in its own entry.
func setExtVersion(exts []store.ExtensionItem, id, v string) {
	for i := range exts {
		if exts[i].ID == id && v != "" {
			exts[i].Version = v
		}
	}
}

// enhanceParts is the entry's parts, made with the defaults when missing.
func enhanceParts(e *store.ExtensionItem) *store.EnhanceFeatures {
	if e.Enhance == nil {
		e.Enhance = store.EnhanceExtension().Enhance
	}
	return e.Enhance
}

// extInstalled says the download id is on disk: in the data folder, or the
// bundled copy of an older build.
func (a *AppAPI) extInstalled(id string) bool {
	src, ok := extSources[id]
	if !ok {
		return false
	}
	return src.Installed(a.store.DataDir) || (src.Legacy != nil && src.Legacy(a.store.PortableRoot) != "")
}

// extInstalledVersion is the installed version of the download id: its
// marker's, else (a bundled copy, or one installed before markers) the
// version this build knows; "" when it isn't installed.
func (a *AppAPI) extInstalledVersion(id string) string {
	src, ok := extSources[id]
	if !ok || !a.extInstalled(id) {
		return ""
	}
	// A marker of another id: 画面增强's folder downloaded as ext-anime4k.
	if m, ok := extcat.ReadMarker(src.Dir(a.store.DataDir)); ok && m.ID == id && src.Installed(a.store.DataDir) {
		return extcat.InstalledVersion(m.Version)
	}
	return src.Version
}

// extOutdated says the installed id doesn't fit this build.
func (a *AppAPI) extOutdated(id string) bool {
	src, ok := extSources[id]
	return ok && src.Outdated != nil && src.Outdated(a.store.DataDir)
}

// extCompatible says this build can use the catalogue's entry: its
// minimum app version, and the ABI of a package loaded as it is.
func extCompatible(e extcat.Entry) bool {
	if !appSatisfies(e.MinApp) {
		return false
	}
	src, ok := extSources[e.ID]
	return !ok || src.ABI == 0 || e.ABI == src.ABI
}

// syncExtensions makes the list agree with the disk: an extension is
// installed when its files are there, at the version its marker records,
// and outdated when they don't fit this build (画面增强's Anime4K part
// follows it). The sizes follow the catalogue, else this build's labels
// (whatever an older one saved). It reports whether anything changed.
func (a *AppAPI) syncExtensions() bool {
	installed := map[string]bool{}
	outdated := map[string]bool{}
	versions := map[string]string{}
	for id := range extSources {
		installed[id], versions[id] = a.extInstalled(id), a.extInstalledVersion(id)
		outdated[id] = installed[id] && a.extOutdated(id)
	}
	labels := map[string]string{}
	for _, e := range store.DefaultState().Extensions {
		labels[e.ID] = e.Size
	}
	fix := func(e *store.ExtensionItem) bool {
		changed := false
		if _, ok := extSources[e.ID]; ok {
			if n := extKnownSize(e.ID); e.SizeBytes != n || e.Size != labels[e.ID] {
				e.SizeBytes, e.Size, changed = n, labels[e.ID], true
			}
			if e.Installed != installed[e.ID] || e.Kind != "download" || e.Outdated != outdated[e.ID] {
				e.Installed, e.Kind, e.Outdated, changed = installed[e.ID], "download", outdated[e.ID], true
			}
			// One not installed shows the version this build knows.
			v := versions[e.ID]
			if v == "" {
				v = extSources[e.ID].Version
			}
			if v != "" && e.Version != v {
				e.Version, changed = v, true
			}
		}
		if a4k := installed[extEnhance]; e.ID == extEnhance && (e.Enhance == nil || e.Enhance.Anime4KInstalled != a4k) {
			enhanceParts(e).Anime4KInstalled, changed = a4k, true
		}
		return changed
	}
	changed := false
	for _, e := range a.store.Snapshot().Extensions {
		if e.Enhance != nil {
			f := *e.Enhance
			e.Enhance = &f
		}
		changed = fix(&e) || changed
	}
	if !changed {
		return false
	}
	_ = a.store.Update(func(st *store.State) {
		for i := range st.Extensions {
			fix(&st.Extensions[i])
		}
	})
	return true
}

// saveExtensions keeps the page's list (switches) but not its idea of
// what is installed, and keeps the known entries it left out.
func (a *AppAPI) saveExtensions(exts []store.ExtensionItem) error {
	prev := a.store.Snapshot().Extensions
	seen := map[string]bool{}
	for _, e := range exts {
		seen[e.ID] = true
	}
	for _, e := range prev {
		if extSources[e.ID].Dir != nil && !seen[e.ID] {
			exts = append(exts, e)
		}
	}
	was := DrivesOn(a.store)
	err := a.store.Update(func(st *store.State) { st.Extensions = exts })
	a.syncExtensions()
	a.extensionsChanged()
	if on := DrivesOn(a.store); on != was {
		a.drivesSwitched(on)
	}
	return err
}

// extOn says the extension is in the list, installed and switched on.
func extOn(exts []store.ExtensionItem, id string) bool {
	for _, e := range exts {
		if e.ID == id {
			return e.Installed && e.Enabled
		}
	}
	return false
}

// enhanceOn is 画面增强's parts while the extension is on (all off when
// it is off or missing).
func enhanceOn(exts []store.ExtensionItem) store.EnhanceFeatures {
	for _, e := range exts {
		if e.ID == extEnhance && e.Installed && e.Enabled && e.Enhance != nil {
			return *e.Enhance
		}
	}
	return store.EnhanceFeatures{}
}

// gateEnhance takes out of e what the extensions don't allow: a stale
// setup in a page's storage can't turn on what is switched off or gone.
// A part applies only while 画面增强 is on and the part is switched on
// (Anime4K: and downloaded).
func gateEnhance(e mpv.Enhance, exts []store.ExtensionItem, root string) mpv.Enhance {
	f := enhanceOn(exts)
	if !f.Anime4K || !f.Anime4KInstalled || !mpv.Anime4KInstalled(root) {
		e.Anime4K, e.Anime4KHQ = "", false
	}
	if !f.SdrToHdr {
		e.SdrToHdr, e.SdrToHdrPeak = false, 0
	}
	if !f.HdrToSdr {
		e.HdrCurve, e.HdrContrast, e.HdrHighlights, e.HdrSaturation = "", 0, "", 0
	}
	// NVIDIA AI 插帧 is an extension of its own.
	if e.Interp == "nvidia" && !extOn(exts, extNvidiaInterp) || e.Interp != "nvidia" && !f.Interp {
		e.Interp = ""
		e.InterpRate = 0
	}
	if !f.RTX {
		e.NvidiaVSR, e.NvidiaHDR, e.IntelVSR = false, false, false
	}
	return e
}

// extensionsChanged re-applies the 画质增强 setup, HDR 分析's shader and
// the HDR look (a preset may have come or gone) and tells the windows.
func (a *AppAPI) extensionsChanged() {
	a.reapplyEnhance()
	if a.mpv != nil {
		a.mpv.RefreshHdr()
	}
	a.emitExtensions()
}

// reapplyEnhance sends the player's last setup again through the gate.
func (a *AppAPI) reapplyEnhance() {
	if a.mpv == nil {
		return
	}
	enhWant.Lock()
	e, set := enhWant.e, enhWant.set
	enhWant.Unlock()
	if !set {
		e = a.mpv.EnhanceState()
	}
	_ = a.mpv.ApplyEnhance(a.gatedEnhance(e))
}

func (a *AppAPI) extWindows() []*mygo.Window {
	a.mu.Lock()
	mw := a.mainWin
	a.mu.Unlock()
	ws := a.playerWindows()
	if mw != nil {
		ws = append(ws, mw)
	}
	var out []*mygo.Window
	for _, w := range ws {
		if w != nil && !w.IsDestroyed() {
			out = append(out, w)
		}
	}
	return out
}

func (a *AppAPI) emitExtensions() {
	list := a.store.Snapshot().Extensions
	for _, w := range a.extWindows() {
		_ = ExtensionsEvent.Emit(w, list)
	}
}

func (a *AppAPI) emitExtProgress(p ExtensionProgress) {
	for _, w := range a.extWindows() {
		_ = ExtensionProgressEvent.Emit(w, p)
	}
}

/* ---------- The catalogue ---------- */

// extCat caches the manifest (a few minutes; a failure for less).
var extCat = struct {
	sync.Mutex
	err error
	at  time.Time
}{}

var (
	// extOnline is extCat's manifest, for reading while it is being fetched.
	extOnline atomic.Pointer[extcat.Manifest]
	// Replaced in tests.
	extBuiltin = extcat.Builtin
	extMirrors = extcat.MirrorURLs
)

// extKnown is the catalogue as far as it is known without asking: the online
// one read last, else the built-in snapshot.
func extKnown() *extcat.Manifest {
	if m := extOnline.Load(); m != nil {
		return m
	}
	return extBuiltin()
}

// extKnownSize is the size of id's zip for this platform (0: not known).
func extKnownSize(id string) int64 {
	if e := extKnown().Find(id); e != nil {
		return e.Size
	}
	return 0
}

// extCatalog is the manifest, read again when the cache is stale or refresh
// asks. When reading fails, a stale one stays usable, or the built-in
// snapshot stands in (with the error).
func extCatalog(ctx context.Context, refresh bool) (*extcat.Manifest, error) {
	extCat.Lock()
	defer extCat.Unlock()
	ttl := 10 * time.Minute
	if extCat.err != nil {
		ttl = time.Minute
	}
	if !refresh && !extCat.at.IsZero() && time.Since(extCat.at) < ttl {
		return extKnown(), extCat.err
	}
	m, err := extcat.Fetch(ctx, extClient(), extcat.FeedURL())
	extCat.at, extCat.err = time.Now(), err
	if err == nil || errors.Is(err, extcat.ErrNoCatalog) {
		extOnline.Store(m)
	}
	return extKnown(), err
}

// appSatisfies says this build can use what needs app version min. A
// development build takes everything.
func appSatisfies(min string) bool {
	return min == "" || !buildinfo.IsRelease() || !update.Newer(min, buildinfo.Version)
}

// extDownloadSource is where id comes from: the catalogue's entry (the whole
// zip, folders included), else base's built-in fallback (Anime4K's official
// release).
func extDownloadSource(ctx context.Context, id string, base extSource) (extSource, error) {
	m, err := extCatalog(ctx, false)
	if e := m.Find(id); e != nil {
		return entrySource(*e, base)
	}
	if base.URL != "" {
		return base, nil
	}
	if err != nil && !errors.Is(err, extcat.ErrNoCatalog) {
		return base, errors.New(i18n.T("ext.err.catalog", err))
	}
	if m != nil {
		for _, e := range m.Extensions {
			if e.ID == id {
				return base, errors.New(i18n.T("ext.err.platformUnavailable"))
			}
		}
	}
	return base, errors.New(i18n.T("ext.err.notPublished"))
}

// entrySource is base with the archive the catalogue's entry describes (the
// whole zip, folders included).
func entrySource(e extcat.Entry, base extSource) (extSource, error) {
	if !appSatisfies(e.MinApp) {
		return base, errors.New(i18n.T("ext.err.needApp", "v"+strings.TrimPrefix(e.MinApp, "v")))
	}
	if !extCompatible(e) {
		return base, errors.New(i18n.T("ext.err.incompatible"))
	}
	src := base
	src.URL, src.SHA256, src.Size, src.MaxSize, src.Version, src.Listed = e.URL, e.SHA256, e.Size, e.Size, e.Version, true
	src.Files, src.Notes = nil, nil
	return src, nil
}

// extFileSource recognises an extension's zip by its size and SHA-256: in
// what is known of the catalogue, then in the online one read now.
func extFileSource(file string) (extSource, error) {
	fi, err := os.Stat(file)
	if err != nil {
		return extSource{}, err
	}
	sum, other := "", false
	match := func(m *extcat.Manifest) (*extcat.Entry, error) {
		if m == nil {
			return nil, nil
		}
		for _, e := range m.Extensions {
			if _, ok := extSources[e.ID]; !ok || e.Size != fi.Size() {
				continue
			}
			if sum == "" {
				if sum, err = update.FileSHA256(file); err != nil {
					return nil, err
				}
			}
			if e.SHA256 != sum {
				continue
			}
			if e.MatchesPlatform(extcat.CurrentPlatform()) {
				return &e, nil
			}
			other = true
		}
		return nil, nil
	}
	for _, get := range []func() *extcat.Manifest{extOnline.Load, extBuiltin, func() *extcat.Manifest {
		m, _ := extCatalog(context.Background(), false)
		return m
	}} {
		e, err := match(get())
		if err != nil {
			return extSource{}, err
		}
		if e != nil {
			return entrySource(*e, extSources[e.ID])
		}
		if other {
			return extSource{}, errors.New(i18n.T("ext.err.fileOtherSystem"))
		}
	}
	return extSource{}, errors.New(i18n.T("ext.err.fileUnknown"))
}

/* ---------- Downloading ---------- */

// extDownloadError is a download that failed for good.
type extDownloadError struct{ error }

// extPartsDir holds the archives being downloaded, each named by its SHA-256.
func extPartsDir(root string) string { return filepath.Join(root, "extensions", ".download") }

// installExtension downloads src's archive (or the rest of it), checked
// against its SHA-256, and unpacks it into place. What has arrived stays for
// the next try when it fails.
func installExtension(ctx context.Context, hc *http.Client, src extSource, root string, report func(ExtensionProgress)) error {
	dir := extPartsDir(root)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	defer os.Remove(dir) // when empty
	part := filepath.Join(dir, strings.ToLower(src.SHA256)+".part")
	var n int64
	job := update.Job{
		URLs: []string{src.URL}, Part: part, MaxSize: src.MaxSize, SHA256: src.SHA256,
		OnProgress: func(p update.Progress) {
			n = p.Bytes
			report(ExtensionProgress{Phase: "download", Bytes: n, Total: max(p.Total, n, src.Size)})
		},
		OnVerify: func() {
			if fi, err := os.Stat(part); err == nil {
				n = fi.Size()
			}
			report(ExtensionProgress{Phase: "verify", Bytes: n, Total: n})
		},
	}
	if src.Listed {
		job.Size = src.Size
		job.URLs = append(job.URLs, extMirrors(src.URL)...)
	}
	if err := update.Get(ctx, hc, job); err != nil {
		if errors.Is(err, update.ErrChecksum) || errors.Is(err, update.ErrSize) {
			// Another file than the catalogue's: read that again next time.
			extCat.Lock()
			extCat.at = time.Time{}
			extCat.Unlock()
		}
		return extDownloadError{downloadError(err)}
	}
	if err := unpackExtension(part, src, root, report); err != nil {
		return err
	}
	_ = os.Remove(part)
	return nil
}

// installExtensionFile installs src from a copy of the zip at file, checked
// again as it is copied.
func installExtensionFile(file string, src extSource, root string, report func(ExtensionProgress)) error {
	dir := extPartsDir(root)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	defer os.Remove(dir) // when empty
	in, err := os.Open(file)
	if err != nil {
		return err
	}
	defer in.Close()
	tmp, err := os.CreateTemp(dir, "file-*.part")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	report(ExtensionProgress{Phase: "verify", Bytes: src.Size, Total: src.Size})
	h := sha256.New()
	_, err = io.Copy(io.MultiWriter(tmp, h), io.LimitReader(in, src.Size+1))
	if cerr := tmp.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return err
	}
	if !strings.EqualFold(hex.EncodeToString(h.Sum(nil)), src.SHA256) {
		return errors.New(i18n.T("ext.err.fileUnknown"))
	}
	if err := unpackExtension(tmp.Name(), src, root, report); err != nil {
		return err
	}
	// A download it makes needless.
	_ = os.Remove(filepath.Join(dir, strings.ToLower(src.SHA256)+".part"))
	return nil
}

// unpackExtension unpacks what src needs of its checked archive into a fresh
// folder (with a marker of the version) and swaps that folder in.
func unpackExtension(archive string, src extSource, root string, report func(ExtensionProgress)) error {
	if fi, err := os.Stat(archive); err == nil {
		report(ExtensionProgress{Phase: "extract", Bytes: fi.Size(), Total: fi.Size()})
	}
	final := src.Dir(root)
	parent := filepath.Dir(final)
	if err := os.MkdirAll(parent, 0o755); err != nil {
		return err
	}
	stage, err := os.MkdirTemp(parent, "."+filepath.Base(final)+"-")
	if err != nil {
		return err
	}
	defer discard(stage)

	// 1. The files the extension uses (the whole archive when it is ours).
	out := filepath.Join(stage, "files")
	if err := os.Mkdir(out, 0o755); err != nil {
		return err
	}
	if src.Files != nil {
		err = extractFiles(archive, out, src.Files)
	} else {
		err = extractAll(archive, out)
	}
	if err != nil {
		return err
	}
	for name, text := range src.Notes {
		if err := os.WriteFile(filepath.Join(out, name), []byte(text), 0o644); err != nil {
			return err
		}
	}
	if src.Valid != nil && !src.Valid(out) {
		return errors.New(i18n.T("ext.err.badZipContent"))
	}
	_ = extcat.WriteMarker(out, extcat.Marker{ID: src.ID, Version: src.Version, SHA256: strings.ToLower(src.SHA256), Installed: time.Now().Unix()})

	// 2. Swap it in.
	return swapDir(out, final, filepath.Join(stage, "old"))
}

// swapDir puts the folder next in final's place, and what was there in aside.
func swapDir(next, final, aside string) error {
	if filepath.Base(final) == "cloud-drives" {
		stopDrives() // a running program's folder can't be moved
	}
	had := false
	if _, err := os.Stat(final); err == nil {
		if err := os.Rename(final, aside); err != nil {
			return errors.New(i18n.T("ext.err.inUse", err))
		}
		had = true
	}
	if err := os.Rename(next, final); err != nil {
		if had {
			_ = os.Rename(aside, final)
		}
		return err
	}
	return nil
}

// downloadError is what went wrong, in the user's words.
func downloadError(err error) error {
	var code update.StatusError
	switch {
	case errors.Is(err, update.ErrChecksum):
		return errors.New(i18n.T("ext.err.verify"))
	case errors.Is(err, update.ErrSize):
		return errors.New(i18n.T("ext.err.badSize"))
	case errors.Is(err, update.ErrStalled):
		return errors.New(i18n.T("ext.err.timeout"))
	case errors.As(err, &code):
		return errors.New(i18n.T("ext.err.httpStatus", int(code)))
	}
	return errors.New(i18n.T("ext.err.download", err))
}

// extractFiles copies the named entries (matched by base name) of the zip
// into dir; every one must be there.
func extractFiles(archive, dir string, names []string) error {
	zr, err := zip.OpenReader(archive)
	if err != nil {
		return errors.New(i18n.T("ext.err.badZip"))
	}
	defer zr.Close()
	want := map[string]bool{}
	for _, n := range names {
		want[n] = true
	}
	got := map[string]bool{}
	for _, f := range zr.File {
		name := path.Base(f.Name)
		if !want[name] || got[name] || f.FileInfo().IsDir() {
			continue
		}
		if f.UncompressedSize64 > 8<<20 {
			return errors.New(i18n.T("ext.err.badZipContent"))
		}
		if err := copyZipEntry(f, filepath.Join(dir, name)); err != nil {
			return err
		}
		got[name] = true
	}
	for _, n := range names {
		if !got[n] {
			return errors.New(i18n.T("ext.err.zipMissing", n))
		}
	}
	return nil
}

// Limits of an archive unpacked whole: entries, bytes in all, bytes in one.
const (
	zipMaxEntries = 50000
	zipMaxTotal   = 2 << 30
	zipMaxFile    = 1 << 30
)

// extractAll unpacks every entry of the zip into dir, keeping its folders;
// a path that leaves dir, or sizes past the limits, fail the whole archive.
func extractAll(archive, dir string) error {
	zr, err := zip.OpenReader(archive)
	if err != nil {
		return errors.New(i18n.T("ext.err.badZip"))
	}
	defer zr.Close()
	if len(zr.File) > zipMaxEntries {
		return errors.New(i18n.T("ext.err.badZipContent"))
	}
	var total uint64
	for _, f := range zr.File {
		total += f.UncompressedSize64
		if f.UncompressedSize64 > zipMaxFile || total > zipMaxTotal {
			return errors.New(i18n.T("ext.err.badZipContent"))
		}
	}
	for _, f := range zr.File {
		name := strings.ReplaceAll(f.Name, "\\", "/")
		clean := path.Clean("/" + name)
		if name == "" || strings.Contains(name, ":") || strings.HasPrefix(name, "/") || slices.Contains(strings.Split(name, "/"), "..") || clean == "/" && !f.FileInfo().IsDir() {
			return errors.New(i18n.T("ext.err.badZipPath"))
		}
		if clean == "/" {
			continue
		}
		dst := filepath.Join(dir, filepath.FromSlash(strings.TrimPrefix(clean, "/")))
		if rel, err := filepath.Rel(dir, dst); err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
			return errors.New(i18n.T("ext.err.badZipPath"))
		}
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(dst, 0o755); err != nil {
				return err
			}
			continue
		}
		if !f.Mode().IsRegular() {
			return errors.New(i18n.T("ext.err.badZipContent"))
		}
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return err
		}
		if err := copyZipEntryMax(f, dst, zipMaxFile); err != nil {
			return err
		}
	}
	return nil
}

func copyZipEntry(f *zip.File, dst string) error { return copyZipEntryMax(f, dst, 8<<20) }

func copyZipEntryMax(f *zip.File, dst string, limit int64) error {
	rc, err := f.Open()
	if err != nil {
		return err
	}
	defer rc.Close()
	w, err := os.Create(dst)
	if err != nil {
		return err
	}
	if _, err := io.Copy(w, io.LimitReader(rc, limit)); err != nil {
		w.Close()
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	if runtime.GOOS != "windows" && f.Mode()&0o111 != 0 {
		_ = os.Chmod(dst, 0o755)
	}
	return nil
}

// removeDir deletes dir: renamed aside first, so a half-deleted folder is
// never taken for an installed one. A player may still have libraries of it
// loaded: those files go once it has closed.
func removeDir(dir string) error {
	if _, err := os.Stat(dir); errors.Is(err, os.ErrNotExist) {
		return nil
	}
	var b [4]byte
	_, _ = rand.Read(b[:])
	trash := filepath.Join(filepath.Dir(dir), "."+filepath.Base(dir)+"-del-"+hex.EncodeToString(b[:]))
	if err := os.Rename(dir, trash); err != nil {
		return err
	}
	discard(trash)
	return nil
}

// discard deletes a folder set aside, later when some of it is in use now.
func discard(dir string) {
	if os.RemoveAll(dir) == nil {
		return
	}
	go func() {
		for os.RemoveAll(dir) != nil {
			time.Sleep(3 * time.Second)
		}
	}()
}

// dropExtLeftovers deletes what downloads and removals set aside and the app
// closed on (the main process only, at launch: nothing of the kind runs yet).
func (a *AppAPI) dropExtLeftovers() {
	dirs, _ := filepath.Glob(filepath.Join(a.store.DataDir, "extensions", ".*-*"))
	for _, d := range dirs {
		_ = os.RemoveAll(d)
	}
	// Downloads broken off stay a while: the next try goes on from there.
	parts := extPartsDir(a.store.DataDir)
	es, _ := os.ReadDir(parts)
	for _, e := range es {
		if fi, err := e.Info(); err == nil && time.Since(fi.ModTime()) > extPartKeep {
			_ = os.Remove(filepath.Join(parts, e.Name()))
		}
	}
	_ = os.Remove(parts) // when empty
}

const extPartKeep = 14 * 24 * time.Hour

/* ---------- HTTP ---------- */

// extClient makes the download client (tests swap it).
var extClient = extHTTPClient

func extHTTPClient() *http.Client {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.Proxy = proxy.Public
	return &http.Client{Transport: tr}
}
