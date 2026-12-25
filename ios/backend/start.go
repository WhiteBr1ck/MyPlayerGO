package main

import (
	"bytes"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io/fs"
	"log"
	"net/url"
	"os"
	"path/filepath"
	"reflect"
	"runtime/debug"
	"strings"
	"sync"

	"github.com/egoist/mygo"
	"github.com/egoist/mygo/netproxy"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/fonts"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/service"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// startConfig is what the Swift side starts the backend with.
type startConfig struct {
	DataDir     string `json:"dataDir"`
	CacheDir    string `json:"cacheDir"`
	DownloadDir string `json:"downloadDir"`
	// Container is the app's container: iOS moves it with an update, and
	// the paths kept in the data move along.
	Container string `json:"container"`
	// Language is the interface's ("zh-CN", "en-US") on the first launch.
	Language string `json:"language"`
	// Device is what the phone calls itself: "iPhone", "iPad".
	Device string `json:"device"`
	// TimeZone is the phone's ("Europe/Berlin").
	TimeZone string `json:"timeZone"`
	Light    bool   `json:"light"`
	Proxy    string `json:"proxy"`
	// MemoryLimitMB is where Go's collector starts to work hard.
	MemoryLimitMB int64 `json:"memoryLimitMb"`
	DiskCacheMB   int64 `json:"diskCacheMb"`
}

var (
	api     *service.AppAPI
	conf    startConfig
	methods = map[string]reflect.Value{}
)

func start(c startConfig) error {
	if api != nil {
		return nil
	}
	conf = c
	setTimeZone(c.TimeZone) // before anything runs beside it
	for _, d := range []string{c.DataDir, c.CacheDir, c.DownloadDir} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			return err
		}
	}
	if c.MemoryLimitMB > 0 {
		debug.SetMemoryLimit(c.MemoryLimitMB << 20)
	}
	debug.SetGCPercent(60)
	log.SetFlags(log.Ltime)
	mygo.App.SetName("MyPlayerGO")
	mygo.App.SetVersion(buildinfo.Version)
	mygo.Host.Emit = func(name string, payload []byte) { send(0, 2, name, payload) }
	mygo.Host.OpenURL = func(u string) {
		b, _ := json.Marshal(u)
		send(0, 2, "mpg:open-url", b)
	}
	winx.Light.Store(c.Light)
	i18n.HostTag = c.Language // before the first settings are made
	setProxy(c.Proxy)
	if err := moveContainer(c); err != nil {
		log.Printf("moving the paths to the new container failed: %v", err)
	}
	_ = os.Setenv("MPG_DATA_DIR", c.DataDir)

	fresh := !fileExists(filepath.Join(c.DataDir, "accounts.json")) && !fileExists(filepath.Join(c.DataDir, "state.json"))
	layout := store.Layout{Root: c.DataDir, Home: c.DataDir, Default: c.DataDir, DataDir: c.DataDir}
	service.SetLayout(layout, nil)
	// A phone's folders open nowhere else, a PC's not here.
	service.SyncDeviceFiles = false
	_ = os.RemoveAll(filepath.Join(c.DataDir, "ratings")) // left by a build that was only tried
	st := store.OpenManager(c.DataDir, c.DataDir, false)
	if st.MigrateErr != nil {
		return st.MigrateErr
	}
	_ = st.Update(func(s *store.State) {
		if fresh && c.Language != "" {
			s.Settings.Language = c.Language
			if !strings.HasPrefix(c.Language, "zh") {
				s.Settings.ScrapeLanguage = c.Language // "" is Chinese
			}
		}
		s.Settings.DownloadDir = c.DownloadDir
		s.Settings.BlurayMenuEnabled = false
		s.Settings.MultiInstance = false
		s.Settings.ProxyMode = "" // the phone's own; there is no page for another
	})
	vfs.SetHostMemoryCache(96 << 20)
	vfs.SetHostDiskCache(diskCacheDir(), c.DiskCacheMB<<20)

	fi := fonts.NewIndexer(filepath.Join(c.DataDir, "font-stage"))
	go fi.RebuildAll(st.Snapshot().FontFolders)
	gw, err := vfs.StartGateway(st)
	if err != nil {
		return err
	}
	a := service.NewAppAPI(st, fi, gw, mpv.NewController(c.DataDir, st, fi), false)
	// After it: it names the device, too, but not as an iPhone or an iPad.
	vfs.SetMediaBrowserDevice(deviceName(c.Device), deviceID(c.DataDir))
	a.HostInit()
	a.ResetServerStatus()
	service.StartDownloads(a)
	api = a
	v := reflect.ValueOf(a)
	for i := range v.NumMethod() {
		methods[v.Type().Method(i).Name] = v.Method(i)
	}
	for name, fn := range extra {
		methods[name] = reflect.ValueOf(fn)
	}
	methods["AccountSwitch"] = reflect.ValueOf(func(id string) (service.BackendStatePayload, error) {
		s, err := a.AccountSwitch(id)
		if err == nil && service.HostRestoreSyncServer(a) {
			_, _ = a.AccountSyncNow()
			s = a.GetState()
		}
		return s, err
	})
	service.HostRestoreSyncServer(a)
	go func() {
		a.StartAccountSync()
		a.StartServerChecks()
	}()
	return nil
}

func fileExists(p string) bool { _, err := os.Stat(p); return err == nil }

func diskCacheDir() string { return filepath.Join(conf.CacheDir, "stream") }

func deviceName(n string) string {
	if n == "" || strings.ContainsAny(n, "\",\r\n") {
		return "iOS"
	}
	return n
}

// deviceID is this installation's own, made at its first start.
func deviceID(dataDir string) string {
	p := filepath.Join(dataDir, "media-device-id")
	if b, err := os.ReadFile(p); err == nil && len(bytes.TrimSpace(b)) > 0 {
		return string(bytes.TrimSpace(b))
	}
	id := strings.ToLower(rand.Text())
	_ = os.WriteFile(p, []byte(id+"\n"), 0o644)
	return id
}

func setProxy(p string) {
	if u, err := url.Parse(p); p != "" && err == nil && u.Host != "" {
		netproxy.Set(u)
		return
	}
	netproxy.Set(nil)
}

// moveContainer rewrites the paths of an earlier container in the data
// (downloads, folders on the device).
func moveContainer(c startConfig) error {
	if c.Container == "" {
		return nil
	}
	mark := filepath.Join(c.DataDir, "container")
	b, err := os.ReadFile(mark)
	old := strings.TrimSpace(string(b))
	if err == nil && old != "" && old != c.Container {
		from, to := jsonPath(old), jsonPath(c.Container)
		err := filepath.WalkDir(c.DataDir, func(p string, e fs.DirEntry, err error) error {
			if err != nil || e.IsDir() || filepath.Ext(p) != ".json" {
				return err
			}
			raw, err := os.ReadFile(p)
			if err != nil || !bytes.Contains(raw, from) {
				return err
			}
			if err := os.WriteFile(p+".tmp", bytes.ReplaceAll(raw, from, to), 0o644); err != nil {
				return err
			}
			return os.Rename(p+".tmp", p)
		})
		if err != nil {
			return err
		}
	}
	return os.WriteFile(mark, []byte(c.Container), 0o644)
}

func jsonPath(p string) []byte {
	b, _ := json.Marshal(p)
	return b[1 : len(b)-1]
}

/* ---------- Calls ---------- */

var (
	errType = reflect.TypeFor[error]()
)

// call calls a method by name with a JSON array of arguments.
func call(name string, args []byte) (out []byte, err error) {
	defer func() {
		if r := recover(); r != nil {
			log.Printf("%s: %v\n%s", name, r, debug.Stack())
			err = fmt.Errorf("%s: %v", name, r)
		}
	}()
	m, ok := methods[name]
	if !ok {
		return nil, fmt.Errorf("no method %s", name)
	}
	var in []json.RawMessage
	if err := json.Unmarshal(args, &in); err != nil {
		return nil, err
	}
	t := m.Type()
	if t.NumIn() != len(in) {
		return nil, fmt.Errorf("%s takes %d arguments, not %d", name, t.NumIn(), len(in))
	}
	vals := make([]reflect.Value, len(in))
	for i := range in {
		p := reflect.New(t.In(i))
		if err := json.Unmarshal(in[i], p.Interface()); err != nil {
			return nil, fmt.Errorf("%s, argument %d: %w", name, i+1, err)
		}
		vals[i] = p.Elem()
	}
	res := m.Call(vals)
	if n := len(res); n > 0 && t.Out(n-1) == errType {
		if e, _ := res[n-1].Interface().(error); e != nil {
			return nil, e
		}
		res = res[:n-1]
	}
	if len(res) == 0 {
		return []byte("null"), nil
	}
	return json.Marshal(res[0].Interface())
}

/* ---------- Read errors ---------- */

var readErrors sync.Map // handle -> string

func noteReadError(h int64, err error) { readErrors.Store(h, vfs.Humanize(err, 0).Error()) }

func readError(h int64) string {
	v, _ := readErrors.LoadAndDelete(h)
	s, _ := v.(string)
	return s
}
