package service

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/streamua"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// The iOS app's side of playback. The Swift player asks for a file with
// HostPlay (or a channel with IptvPlay …), is told how to open it by
// HostLoadEvent, and reports its state with HostState; everything else
// (history, progress on servers, skipping intros, live comments, subtitle
// translation, downloads making way) works as with mpv.

// HostMedia says how the player opens what is asked for.
type HostMedia struct {
	// Kind: "bytes" (read through the backend: Server and Path are what
	// opens it), "disc" (a Blu-ray folder, its files read the same way),
	// "url" (asked for directly, with Headers) or "file" (a local path).
	Kind    string            `json:"kind"`
	Server  string            `json:"server"`
	Path    string            `json:"path"`
	URL     string            `json:"url"`
	Headers map[string]string `json:"headers"`
	Name    string            `json:"name"`
	Audio   bool              `json:"audio"`
	// SubFiles are subtitles to add (the ones next to the film come
	// later, from HostSideSubtitles).
	SubFiles []string        `json:"subFiles"`
	Request  mpv.PlayRequest `json:"request"`
	// Reload: the same thing is opened again (a live channel that dropped).
	Reload bool `json:"reload"`
}

// HostCommand is an mpv command a service sent to the player.
type HostCommand struct {
	Args []json.RawMessage `json:"args"`
}

var (
	HostLoadEvent    = mygo.NewEvent[HostMedia]("mpg:load")
	HostCommandEvent = mygo.NewEvent[HostCommand]("mpg:command")
	HostStoppedEvent = mygo.NewEvent[bool]("mpg:stopped")
)

// HostInit connects the services to the Swift player.
func (a *AppAPI) HostInit() {
	a.SetMainWindow(&mygo.Window{Name: "main"})
	a.mpv.HostReady()
	if _, on := hostSubGateways.LoadOrStore(a.gateway, true); !on {
		a.gateway.HandleFunc("/host/sub/", a.serveHostSub)
	}
	a.mpv.OnEOF = nil // what follows a file is the Swift side's to decide
	var last string
	winx.OnVideoHost = func() {
		a.mpv.HostAttach(mpv.HostPlayer{
			Command: func(args []json.RawMessage) {
				var name string
				_ = json.Unmarshal(args[0], &name)
				if name != "loadfile" || len(args) < 2 {
					_ = HostCommandEvent.Broadcast(HostCommand{Args: args})
					return
				}
				var target string
				_ = json.Unmarshal(args[1], &target)
				// The controller takes over the request once this returns.
				go func() {
					hostTurnMu.Lock() // HostPlay is done with it: the same path again is another request
					hostTurnMu.Unlock()
					for i := 0; i < 200 && a.mpv.CurrentRequest().Path != target; i++ {
						time.Sleep(5 * time.Millisecond)
					}
					req := a.mpv.CurrentRequest()
					m := a.hostMedia(req)
					m.Reload = req.Live && last == req.Path
					last = req.Path
					_ = HostLoadEvent.Broadcast(m)
				}()
			},
			Stopped: func() {
				last = ""
				// Stopped with the player open: it drops its window, so that
				// what plays next connects again (closing does so by itself).
				ps := a.playerShell()
				ps.mu.Lock()
				if ps.closing == nil {
					ps.win, ps.host = nil, nil
				}
				ps.mu.Unlock()
				_ = HostStoppedEvent.Broadcast(true)
			},
		})
	}
}

// hostTurn goes up with every HostPlay and HostClose: a slower one before it is void.
var (
	hostTurn   atomic.Int64
	hostTurnMu sync.Mutex
)

// HostPlay is PlayMedia for the Swift player: discs and shares are read by
// the player through the backend itself, and the folder listing for
// subtitles doesn't hold up the start.
func (a *AppAPI) HostPlay(req mpv.PlayRequest) error {
	mine := hostTurn.Add(1)
	a.mpv.HostMoveOn()
	req.ForceDirect, req.BlurayMenu, req.NewWindow = true, false, false
	req, _ = a.localCopy(req)
	if req.DisplayPath == "" {
		req.DisplayPath = req.Path
	}
	srv, ok := a.serverByID(req.ServerID)
	disc := req.HasBlurayMenu || strings.EqualFold(filepath.Ext(req.DisplayPath), ".iso")
	if !req.LocalCopy && !disc {
		resolved, err := a.resolvePlayable(req)
		if err != nil {
			return err
		}
		if req, err = a.resolveStrm(resolved); err != nil {
			return err
		}
	} else if ok && !req.LocalCopy {
		if vfs.IsMediaServer(srv.Protocol) {
			// An image or a disc folder of a media server: its stream.
			req.HasBlurayMenu = false
			resolved, err := a.resolvePlayable(req)
			if err != nil {
				return err
			}
			req = resolved
			req.HasBlurayMenu = true
		} else if u, ok := a.fileGatewayURL(srv, req.Path); ok && !strings.EqualFold(filepath.Ext(req.DisplayPath), ".iso") {
			req.Path = u
		}
	}
	req.ForceDirect = true
	req.SubFiles = a.onlineSubFiles(req)
	if vfs.IsAudioFile(req.DisplayPath) && (req.Title == "" || req.Title == fileOf(req.DisplayPath)) {
		req.Title = vfs.AudioTitle(fileOf(req.DisplayPath))
	} else if req.Title == "" || req.Title == filepath.Base(req.DisplayPath) {
		req.Title = vfs.PrettyTitle(filepath.Base(req.DisplayPath))
	}
	hostTurnMu.Lock()
	defer hostTurnMu.Unlock()
	if hostTurn.Load() != mine {
		return nil // closed, or something else chosen meanwhile
	}
	_, host, err := a.ensurePlayerWindow(req.Title)
	if err != nil {
		return err
	}
	a.saveProgress(true)
	ps := a.playerShell()
	ps.mu.Lock()
	ps.lastSaved = time.Now()
	ps.mu.Unlock()
	if _, err := a.mpv.Launch(req, host.HWND()); err != nil {
		return err
	}
	// The film before this one leaves its place and length behind.
	_ = a.mpv.HostUpdate([]byte(`{"timePos":0,"duration":0,"playing":false,"loading":true,"eof":false}`), false)
	go a.fillServerLogo(req)
	return nil
}

// hostMedia works out how the player opens req.
func (a *AppAPI) hostMedia(req mpv.PlayRequest) HostMedia {
	m := HostMedia{Kind: "url", Request: req, URL: req.Path, Headers: map[string]string{}, SubFiles: req.SubFiles,
		Name: fileOf(req.DisplayPath), Audio: vfs.IsAudioFile(req.DisplayPath)}
	if m.SubFiles == nil {
		m.SubFiles = []string{}
	}
	switch {
	case req.LocalCopy, !strings.Contains(req.Path, "://"):
		m.Kind, m.URL, m.Path = "file", "", strings.TrimPrefix(req.Path, "file://")
		if vfs.LocalIsBDMV(m.Path) {
			m.Kind = "disc"
		}
		return m
	case req.Live:
		m.setAgent(req)
		return m
	}
	srv, ok := a.serverByID(req.ServerID)
	if !ok {
		m.setAgent(req)
		return m
	}
	m.Server = srv.ID
	if !vfs.IsMediaServer(srv.Protocol) {
		m.Kind, m.URL, m.Path = "bytes", "", req.DisplayPath
		if req.HasBlurayMenu && !strings.EqualFold(filepath.Ext(req.DisplayPath), ".iso") {
			m.Kind = "disc"
		}
		return m
	}
	// Media servers answer ranges over HTTP(S): the player asks them itself.
	// One whose certificate isn't checked goes through the backend, which
	// knows that server's rule.
	if srv.SkipTLSVerify && vfs.OnHTTPServer(srv, req.Path) {
		m.Kind, m.URL, m.Path = "bytes", "", store.StripMediaToken(req.Path)
		return m
	}
	m.setAgent(req)
	return m
}

func (m *HostMedia) setAgent(req mpv.PlayRequest) {
	ua := req.UserAgent
	if ua == "" {
		ua = streamua.For(req.Path)
	}
	if ua != "" {
		m.Headers["User-Agent"] = ua
	}
	if req.Referrer != "" {
		m.Headers["Referer"] = req.Referrer
	}
	// By which a media server, or what stands before it, knows the app.
	if name, v, ok := strings.Cut(streamua.Identity(req.Path), ": "); ok {
		m.Headers[name] = v
	}
}

// HostSideSubtitles are the subtitle files next to the film playing
// (addresses of this run's gateway).
func (a *AppAPI) HostSideSubtitles() []string {
	req := a.mpv.CurrentRequest()
	if req.LocalCopy || !strings.Contains(req.Path, "://") {
		if !a.store.Snapshot().Settings.AutoLoadExternalSub {
			return []string{}
		}
		return localSideSubs(strings.TrimPrefix(req.Path, "file://"))
	}
	if srv, ok := a.serverByID(req.ServerID); ok && vfs.IsMediaServer(srv.Protocol) {
		return a.servedSubtitles(srv, req)
	}
	out := a.sideSubtitles(req)
	if out == nil {
		out = []string{}
	}
	return out
}

// hostSubGateways have the address of subtitles already.
var hostSubGateways sync.Map

// servedSubtitles are the subtitle files a media server has beside what
// plays. The addresses are the gateway's: the server's token stays here, and
// its rule for certificates holds.
func (a *AppAPI) servedSubtitles(srv store.MountServer, req mpv.PlayRequest) []string {
	out := []string{}
	if !a.store.Snapshot().Settings.AutoLoadExternalSub || req.Live || vfs.IsAudioFile(req.DisplayPath) {
		return out
	}
	stream := req.DisplayPath
	if !strings.Contains(stream, "://") {
		stream = req.Path
	}
	l, err := vfs.HostItemSubs(srv, req.ReportItemID, stream)
	if err != nil {
		return out
	}
	for _, s := range l {
		q := url.Values{"key": {s.Key}, "path": {s.Name}, "format": {s.Format}, "order": {strconv.Itoa(s.Order)}, "lang": {s.Language}}
		if s.Forced {
			q.Set("forced", "1")
		}
		if s.Impaired {
			q.Set("sdh", "1")
		}
		out = append(out, a.gateway.BaseURL+"/host/sub/"+url.PathEscape(srv.ID)+"?"+q.Encode())
	}
	return out
}

func (a *AppAPI) serveHostSub(w http.ResponseWriter, r *http.Request) {
	srv, ok := a.serverByID(strings.TrimPrefix(r.URL.Path, "/host/sub/"))
	if !ok || !vfs.IsMediaServer(srv.Protocol) {
		http.NotFound(w, r)
		return
	}
	b, err := vfs.OpenHostSub(r.Context(), srv, r.URL.Query().Get("key"), r.URL.Query().Get("format"))
	if err != nil {
		http.Error(w, "subtitle not available", http.StatusBadGateway)
		return
	}
	defer b.Close()
	w.Header().Set("Content-Type", "application/octet-stream")
	_, _ = io.Copy(w, io.LimitReader(b, 64<<20))
}

// localSideSubs are the subtitles next to a film on this device.
func localSideSubs(film string) []string {
	out := []string{}
	dir := filepath.Dir(film)
	l, err := filepath.Glob(globEscape(dir) + "/*")
	if err != nil {
		return out
	}
	entries := make([]vfs.RemoteFile, 0, len(l))
	for _, p := range l {
		entries = append(entries, vfs.RemoteFile{Rel: filepath.Base(p), Addr: p})
	}
	for _, e := range pickSideSubs(entries, filepath.Base(film)) {
		out = append(out, e.Addr)
	}
	return out
}

var globEscaper = strings.NewReplacer(`\`, `\\`, `*`, `\*`, `?`, `\?`, `[`, `\[`)

func globEscape(s string) string { return globEscaper.Replace(s) }

// HostState takes the player's state (a JSON object with mpv.LiveSnapshot's
// names, only what changed). fast: only the clock moved.
func (a *AppAPI) HostState(patch json.RawMessage, fast bool) error {
	return a.mpv.HostUpdate(patch, fast)
}

// HostMetaBlocked are those of keys whose match the user took away.
func (a *AppAPI) HostMetaBlocked(keys []string) []string {
	out := []string{}
	for _, k := range keys {
		if a.meta().store.Blocked(k) {
			out = append(out, k)
		}
	}
	return out
}

// HostSetQueue says whether something comes before and after what plays. The
// queue is the app's own; the list here only has its places, so that skipping
// the credits knows of a next episode.
func (a *AppAPI) HostSetQueue(hasPrev, hasNext bool) {
	items, at := make([]PlaylistItem, 1, 3), 0
	if hasPrev {
		items, at = append(items, PlaylistItem{}), 1
	}
	if hasNext {
		items = append(items, PlaylistItem{})
	}
	p := playing
	p.mu.Lock()
	p.gen++
	p.audio, p.loading, p.queued, p.next = false, false, nil, nil
	p.set("", items, at)
	p.mu.Unlock()
	a.playlistChanged()
}

// HostVoid makes a HostPlay still at work give up: a channel was chosen.
func (a *AppAPI) HostVoid() {
	hostTurn.Add(1)
	a.mpv.HostMoveOn()
}

// HostNetworkChanged is called when the phone is in another network, or was
// suspended: connections from before are dead without saying so.
func (a *AppAPI) HostNetworkChanged() { vfs.DropConnections() }

// HostClose ends playback: the progress is saved and reported.
func (a *AppAPI) HostClose() {
	hostTurn.Add(1)
	a.mpv.HostMoveOn()
	hostTurnMu.Lock()
	defer hostTurnMu.Unlock()
	ps := a.playerShell()
	ps.mu.Lock()
	w := ps.win
	ps.mu.Unlock()
	if w != nil {
		a.onPlayerClosed(w)
	}
}

// HostSaveProgress saves where playback is, as the app goes to the
// background.
func (a *AppAPI) HostSaveProgress() {
	if a.mpv.IsRunning() {
		a.saveProgress(true)
	}
}

// HostRequest is what plays.
func (a *AppAPI) HostRequest() mpv.PlayRequest { return a.mpv.CurrentRequest() }

// HostForeground is called when the app comes back: iOS may have ended the
// sockets of a suspended app, the gateway's listener among them.
func (a *AppAPI) HostForeground() error { return a.gateway.Revive() }

// HostOpen opens a file of a server for the player.
func (a *AppAPI) HostOpen(serverID, path string) (*vfs.HostFile, error) {
	srv, ok := a.serverByID(serverID)
	if !ok && strings.Contains(path, "://") {
		return nil, errors.New(i18n.T("svc.err.serverNotFound"))
	}
	st := a.store.Snapshot().Settings
	f, err := vfs.OpenHostFile(srv, path, st.PrefetchThreads)
	if err != nil {
		return nil, errors.New(vfs.Humanize(err, 0).Error())
	}
	return f, nil
}

// HostDiscFiles lists a Blu-ray folder: paths relative to it, and sizes.
func (a *AppAPI) HostDiscFiles(serverID, path string) ([]vfs.HostDiscFile, error) {
	srv, _ := a.serverByID(serverID)
	l, err := vfs.HostDiscFiles(srv, path)
	if err != nil {
		return nil, errors.New(vfs.Humanize(err, 0).Error())
	}
	return l, nil
}

// HostPicture is where the app reads a picture whole: of a share, beside a
// film, or a still (an address of the gateway already).
func (a *AppAPI) HostPicture(serverID, path string) (string, error) {
	req, _ := a.localCopy(mpv.PlayRequest{Path: path, ServerID: serverID})
	req, err := a.resolvePlayable(req)
	if err != nil {
		return "", err
	}
	return req.Path, nil
}

// HostWarm reads the start and the end (where many files have their index)
// of what plays next into the cache, so that it starts at once.
func (a *AppAPI) HostWarm(serverID, path string) error {
	srv, ok := a.serverByID(serverID)
	if !ok || vfs.IsMediaServer(srv.Protocol) || !strings.Contains(path, "://") {
		return nil
	}
	f, err := vfs.OpenHostFile(srv, path, 2)
	if err != nil {
		return err
	}
	defer f.Close()
	buf := make([]byte, 1<<20)
	for _, off := range []int64{0, 1 << 20, 2 << 20, f.Size() - 1<<20} {
		if off >= 0 && off < f.Size() {
			if _, err := f.ReadAt(buf, off); err != nil && !errors.Is(err, io.EOF) {
				return err
			}
		}
	}
	return nil
}

// HostRestoreSyncServer gives the active account the server its sync folder
// is on when it has none of that ID: an app that was ended while an account
// was added from the cloud leaves it so, and it could never sync. The other
// accounts here still have the server it was found through.
func HostRestoreSyncServer(a *AppAPI) bool {
	p, ok := a.activeProfile()
	st := a.store.Snapshot()
	if !ok || !p.SyncEnabled || p.SyncServerID == "" {
		return false
	}
	if _, has := serverIn(st, p.SyncServerID); has {
		return false
	}
	for _, o := range st.Profiles {
		if o.ID == p.ID {
			continue
		}
		other, err := a.store.AccountFileOf(o.ID)
		if err != nil {
			continue
		}
		srv, has := serverIn(other, p.SyncServerID)
		if !has {
			continue
		}
		return a.store.Update(func(st *store.State) {
			st.Servers = append(st.Servers, srv)
			for i := range st.Profiles {
				if st.Profiles[i].ID == p.ID {
					st.Profiles[i].SyncError = ""
				}
			}
		}) == nil
	}
	return false
}
