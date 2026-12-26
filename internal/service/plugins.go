package service

import (
	"errors"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/plugin"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

/*
 * 插件 (Settings › 扩展插件): third-party packs of shaders, HDR mapping
 * presets and theme colours (package plugin reads and checks them).
 *
 * Installing takes two calls. PluginPickFile has the user pick a zip, checks
 * it and answers what is in it, with a token; the checked files stay in this
 * process. PluginInstall installs the token's: what was shown, whatever
 * happened to the zip since.
 *
 * The switches are in the store by plugin id; what is installed is read from
 * the disk at launch and after a change, and kept (a.plugins). applyPlugins
 * hands mpv what is on and tells the pages. A shader mpv refuses is switched
 * off (pluginShadersFailed) and stays off until the user turns it on again.
 *
 * An extra player reads the same folders; its switches go through the main
 * process, which saves them and tells the other players ("plugins").
 */

// PluginInfo is a plugin as the pages show it.
type PluginInfo struct {
	ID          string             `json:"id"`
	Version     string             `json:"version"`
	Name        plugin.Text        `json:"name"`
	Description plugin.Text        `json:"description"`
	Author      string             `json:"author"`
	Homepage    string             `json:"homepage"`
	License     string             `json:"license"`
	Shaders     []PluginShaderInfo `json:"shaders"`
	HdrPresets  []PluginItem       `json:"hdrPresets"`
	Themes      []PluginTheme      `json:"themes"`
	Enabled     bool               `json:"enabled"`
	// Broken says why the installed files can't be used ("" when they can).
	Broken string `json:"broken"`
}

// PluginItem is a named part; its ID is "author.name/part".
type PluginItem struct {
	ID   string      `json:"id"`
	Name plugin.Text `json:"name"`
}

type PluginShaderInfo struct {
	ID          string      `json:"id"` // within the plugin
	Name        plugin.Text `json:"name"`
	Description plugin.Text `json:"description"`
	For         string      `json:"for"`
	On          bool        `json:"on"`
	Failed      bool        `json:"failed"`
}

type PluginTheme struct {
	ID    string        `json:"id"` // "author.name/theme"
	Name  plugin.Text   `json:"name"`
	Light plugin.Colors `json:"light"`
	Dark  plugin.Colors `json:"dark"`
}

// PluginOffer is a checked plugin waiting for the user's yes.
type PluginOffer struct {
	Token  string     `json:"token"`
	Plugin PluginInfo `json:"plugin"`
	// Replaces is the installed version ("" when there is none, "?" when it
	// can't be read).
	Replaces string `json:"replaces"`
}

// PluginPick is what became of the picked file: an extension of ours,
// installed at once, or a plugin's offer (neither: nothing was picked).
type PluginPick struct {
	Extension string       `json:"extension"`
	Offer     *PluginOffer `json:"offer"`
	// Refused is why a plugin was turned down: for its author to act on, so
	// not a passing message like the other errors.
	Refused string `json:"refused"`
}

var PluginsEvent = mygo.NewEvent[[]PluginInfo]("myplayergo:plugins")

type pluginSet struct {
	work sync.Mutex // installing, removing and reading the folders
	hand sync.Mutex // giving mpv what is on, one after the other
	mu   sync.Mutex // the fields below
	list []plugin.Installed
	// presets as mpv has them.
	presets []mpv.HdrPreset
	token   string
	offer   *plugin.Package
}

func (p *pluginSet) installed() []plugin.Installed {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.list
}

func (p *pluginSet) set(list []plugin.Installed) {
	p.mu.Lock()
	p.list = list
	p.mu.Unlock()
}

/* ---------- RPCs ---------- */

// PluginList is the installed plugins.
func (a *AppAPI) PluginList() []PluginInfo {
	st := a.store.Snapshot().Plugins
	out := []PluginInfo{}
	for _, in := range a.plugins.installed() {
		out = append(out, pluginInfo(in, st[in.ID]))
	}
	return out
}

// PluginPickFile has the user pick a zip for 从文件安装: an extension's
// (known by its SHA-256) is installed at once, a plugin is checked and
// offered.
func (a *AppAPI) PluginPickFile() (PluginPick, error) {
	a.mu.Lock()
	mw := a.mainWin
	a.mu.Unlock()
	paths, err := mygo.Dialog.Open(mygo.OpenDialogOptions{
		Parent:  mw,
		Title:   i18n.T("dialog.openExt.title"),
		Filters: []mygo.FileFilter{{Name: i18n.T("dialog.openExt.filter"), Extensions: []string{"zip"}}},
	})
	if err != nil || len(paths) == 0 {
		return PluginPick{}, nil
	}
	return a.takeFile(paths[0])
}

func (a *AppAPI) takeFile(file string) (PluginPick, error) {
	if !plugin.HasManifest(file) {
		id, err := a.installExtFile(file)
		if errors.Is(err, errExtUnknown) {
			err = errors.New(i18n.T("plugin.err.unknownFile"))
		}
		return PluginPick{Extension: id}, err
	}
	p, err := plugin.ReadZip(file)
	if err == nil {
		err = pluginFits(p.Manifest)
	}
	if err != nil {
		return PluginPick{Refused: err.Error()}, nil
	}
	of := &PluginOffer{Token: randomHex(16), Plugin: pluginInfo(plugin.Installed{ID: p.Manifest.ID, Manifest: p.Manifest}, store.PluginState{})}
	for _, in := range a.plugins.installed() {
		if in.ID == p.Manifest.ID {
			if of.Replaces = "?"; in.Manifest != nil {
				of.Replaces = in.Manifest.Version
			}
		}
	}
	a.plugins.mu.Lock()
	a.plugins.token, a.plugins.offer = of.Token, p
	a.plugins.mu.Unlock()
	return PluginPick{Offer: of}, nil
}

// PluginDrop forgets an offer (the user said no).
func (a *AppAPI) PluginDrop(token string) { a.plugins.take(token) }

// take is the offer behind the token, once.
func (p *pluginSet) take(token string) *plugin.Package {
	p.mu.Lock()
	defer p.mu.Unlock()
	if token == "" || token != p.token {
		return nil
	}
	of := p.offer
	p.token, p.offer = "", nil
	return of
}

// PluginInstall installs the plugin offered under the token, in place of an
// older version; its switches stay.
func (a *AppAPI) PluginInstall(token string) ([]PluginInfo, error) {
	p := a.plugins.take(token)
	if p == nil {
		return nil, errors.New(i18n.T("plugin.err.expired"))
	}
	a.plugins.work.Lock()
	defer a.plugins.work.Unlock()
	err := p.Install(a.store.DataDir)
	a.readPlugins()
	if err == nil {
		err = a.store.Update(func(st *store.State) {
			s, ok := st.Plugins[p.Manifest.ID]
			if !ok {
				return
			}
			// A shader may be gone, and one that failed may be mended.
			s.Shaders = slices.DeleteFunc(slices.Clone(s.Shaders), func(id string) bool {
				return !slices.ContainsFunc(p.Manifest.Shaders, func(x plugin.Shader) bool { return x.ID == id })
			})
			s.Failed = nil
			st.SetPlugin(p.Manifest.ID, &s)
		})
	}
	a.applyPlugins("")
	return a.PluginList(), err
}

// PluginUninstall removes a plugin and its switches.
func (a *AppAPI) PluginUninstall(id string) ([]PluginInfo, error) {
	a.plugins.work.Lock()
	defer a.plugins.work.Unlock()
	// mpv and the pages let go of it first.
	a.plugins.set(slices.DeleteFunc(slices.Clone(a.plugins.installed()), func(in plugin.Installed) bool { return in.ID == id }))
	a.applyPlugins("")
	if err := plugin.Uninstall(a.store.DataDir, id); err != nil {
		a.readPlugins()
		a.applyPlugins("")
		return a.PluginList(), errors.New(i18n.T("plugin.err.remove", err))
	}
	err := a.store.Update(func(st *store.State) { st.SetPlugin(id, nil) })
	return a.PluginList(), err
}

// PluginSetEnabled switches a plugin on or off.
func (a *AppAPI) PluginSetEnabled(id string, on bool) ([]PluginInfo, error) {
	if !slices.ContainsFunc(a.plugins.installed(), func(in plugin.Installed) bool { return in.ID == id }) {
		return a.PluginList(), errors.New(i18n.T("plugin.err.gone"))
	}
	err := a.store.Update(func(st *store.State) {
		s := st.Plugins[id]
		s.Off = !on
		st.SetPlugin(id, &s)
	})
	a.applyPlugins("")
	return a.PluginList(), err
}

// PluginSetShader switches one of a plugin's shaders on or off.
func (a *AppAPI) PluginSetShader(id, shader string, on bool) ([]PluginInfo, error) {
	err := a.switchPluginShaders("", []pluginSwitch{{Plugin: id, Shader: shader, On: on}})
	return a.PluginList(), err
}

/* ---------- Switches ---------- */

// pluginSwitch is a change of a shader's switch; Failed: mpv refused it.
type pluginSwitch struct {
	Plugin string `json:"plugin"`
	Shader string `json:"shader"`
	On     bool   `json:"on"`
	Failed bool   `json:"failed"`
}

// switchPluginShaders takes changes made here or (origin) in an extra
// player: all of them, then mpv is told once (one of several broken shaders
// would go in again otherwise).
func (a *AppAPI) switchPluginShaders(origin string, ws []pluginSwitch) error {
	list := a.plugins.installed()
	for _, w := range ws {
		if !slices.ContainsFunc(list, func(in plugin.Installed) bool {
			return in.ID == w.Plugin && in.Manifest != nil && slices.ContainsFunc(in.Manifest.Shaders, func(s plugin.Shader) bool { return s.ID == w.Shader })
		}) {
			return errors.New(i18n.T("plugin.err.gone"))
		}
	}
	err := a.store.Update(func(st *store.State) {
		for _, w := range ws {
			s := st.Plugins[w.Plugin]
			drop := func(l []string) []string {
				return slices.DeleteFunc(slices.Clone(l), func(id string) bool { return id == w.Shader })
			}
			s.Shaders, s.Failed = drop(s.Shaders), drop(s.Failed)
			if w.Failed {
				s.Failed = append(s.Failed, w.Shader)
			} else if w.On {
				s.Shaders = append(s.Shaders, w.Shader)
			}
			st.SetPlugin(w.Plugin, &s)
		}
	})
	if a.isInstance() {
		if l := childLink.Load(); l != nil {
			_ = l.post("/instance/plugin-shaders", map[string]any{"id": l.info.ID, "switches": ws})
		}
	}
	a.applyPlugins(origin)
	return err
}

// pluginShadersFailed switches off what mpv refused and says so in the
// player.
func (a *AppAPI) pluginShadersFailed(list []mpv.PluginShader) {
	lang := i18n.Lang()
	var names []string
	var ws []pluginSwitch
	for _, f := range list {
		for _, in := range a.plugins.installed() {
			if in.ID != f.Plugin || in.Manifest == nil {
				continue
			}
			for _, s := range in.Manifest.Shaders {
				if s.ID == f.ID {
					ws = append(ws, pluginSwitch{Plugin: f.Plugin, Shader: f.ID, Failed: true})
					names = append(names, i18n.T("plugin.shaderOf", s.Name.In(lang), in.Manifest.Name.In(lang)))
				}
			}
		}
	}
	if len(names) > 0 {
		a.mpv.Notify(i18n.T("plugin.shaderFailed", strings.Join(names, i18n.T("plugin.listSep"))))
	}
	_ = a.switchPluginShaders("", ws)
}

/* ---------- Reading and applying ---------- */

// startPlugins reads what is installed. The main process first ends what a
// crash broke off.
func (a *AppAPI) startPlugins(main bool) {
	a.plugins.work.Lock()
	defer a.plugins.work.Unlock()
	if main {
		plugin.Recover(a.store.DataDir)
		go mpv.DropShaderCopies()
	}
	a.mpv.OnShadersFailed = a.pluginShadersFailed
	a.readPlugins()
	a.handPlugins()
}

// readPlugins reads the folders again (work is locked).
func (a *AppAPI) readPlugins() {
	list := plugin.List(a.store.DataDir)
	for i, in := range list {
		if in.Manifest != nil {
			if err := pluginFits(in.Manifest); err != nil {
				list[i].Manifest, list[i].Err = nil, err
			}
		}
	}
	a.plugins.set(list)
}

// pluginsReload follows what the main process changed (an extra player).
func (a *AppAPI) pluginsReload() {
	a.store.Reload()
	a.plugins.work.Lock()
	defer a.plugins.work.Unlock()
	a.readPlugins()
	a.applyPlugins("")
}

func pluginFits(m *plugin.Manifest) error {
	if !appSatisfies(m.MinApp) {
		return errors.New(i18n.T("plugin.err.needApp", "v"+m.MinApp))
	}
	return nil
}

// applyPlugins hands mpv what is on, and tells the windows and the other
// players (all but origin).
func (a *AppAPI) applyPlugins(origin string) {
	a.handPlugins()
	list := a.PluginList()
	for _, w := range a.extWindows() {
		_ = PluginsEvent.Emit(w, list)
	}
	if !a.isInstance() {
		if h := theHubLoaded(); h != nil {
			h.broadcast("plugins", origin)
		}
	}
}

// handPlugins gives mpv the shaders and presets of the plugins that are on.
func (a *AppAPI) handPlugins() {
	a.plugins.hand.Lock()
	defer a.plugins.hand.Unlock()
	st := a.store.Snapshot().Plugins
	presets := []mpv.HdrPreset{}
	var shaders []mpv.PluginShader
	for _, in := range a.plugins.installed() {
		s := st[in.ID]
		if in.Manifest == nil || s.Off {
			continue
		}
		for _, p := range in.Manifest.HdrPresets {
			presets = append(presets, hdrPresetOf(in.ID, p))
		}
		for _, x := range in.Manifest.Shaders {
			if !slices.Contains(s.Shaders, x.ID) {
				continue
			}
			ps := mpv.PluginShader{Plugin: in.ID, ID: x.ID, For: x.For}
			for _, f := range x.Files {
				ps.Files = append(ps.Files, filepath.Join(in.Dir, filepath.FromSlash(f)))
			}
			shaders = append(shaders, ps)
		}
	}
	a.plugins.mu.Lock()
	changed := !reflect.DeepEqual(presets, a.plugins.presets) && len(presets)+len(a.plugins.presets) > 0
	a.plugins.presets = presets
	a.plugins.mu.Unlock()
	if changed {
		mpv.SetPluginPresets(presets)
	}
	if a.mpv == nil { // tests
		return
	}
	a.mpv.SetPluginShaders(shaders)
	if changed && a.mpv.IsRunning() {
		a.mpv.RefreshHdr()
	}
}

func hdrPresetOf(id string, p plugin.HdrPreset) mpv.HdrPreset {
	full := id + "/" + p.ID
	return mpv.HdrPreset{ID: full, Name: p.Name.In(i18n.ZhCN), Names: p.Name, Hdr: store.HdrToneMappingSettings{
		Algorithm: p.Curve, ContrastRecovery: p.ContrastRecovery, TargetPeak: p.TargetPeak, ComputePeak: p.ComputePeak == nil || *p.ComputePeak,
		GamutMode: p.Gamut, ToneMode: "standard", SplitPosition: 50, Preset: full,
	}}
}

func pluginInfo(in plugin.Installed, st store.PluginState) PluginInfo {
	out := PluginInfo{ID: in.ID, Name: plugin.Text{"": in.ID}, Description: plugin.Text{}, Enabled: !st.Off,
		Shaders: []PluginShaderInfo{}, HdrPresets: []PluginItem{}, Themes: []PluginTheme{}}
	if in.Err != nil {
		out.Broken = in.Err.Error()
	}
	m := in.Manifest
	if m == nil {
		return out
	}
	text := func(t plugin.Text) plugin.Text {
		if t == nil {
			return plugin.Text{}
		}
		return t
	}
	colors := func(c *plugin.Colors) plugin.Colors {
		if c == nil {
			return plugin.Colors{}
		}
		return *c
	}
	out.Version, out.Name, out.Description, out.Author, out.Homepage, out.License = m.Version, m.Name, text(m.Description), m.Author, m.Homepage, m.License
	for _, s := range m.Shaders {
		out.Shaders = append(out.Shaders, PluginShaderInfo{ID: s.ID, Name: s.Name, Description: text(s.Description), For: s.For,
			On: slices.Contains(st.Shaders, s.ID), Failed: slices.Contains(st.Failed, s.ID)})
	}
	for _, p := range m.HdrPresets {
		out.HdrPresets = append(out.HdrPresets, PluginItem{ID: in.ID + "/" + p.ID, Name: p.Name})
	}
	for _, t := range m.Themes {
		out.Themes = append(out.Themes, PluginTheme{ID: in.ID + "/" + t.ID, Name: t.Name, Light: colors(t.Light), Dark: colors(t.Dark)})
	}
	return out
}

/* ---------- The window's first colours ---------- */

// BootColors is what the library window opens with in a theme: its own
// background, and (for index.html) the backgrounds of the plugin's theme in
// use, "" without one. (A function, not a method: it isn't for the pages.)
func BootColors(a *AppAPI, theme string) (window, query string) {
	window = WindowBackground(theme)
	id := a.store.Snapshot().Settings.ThemePack
	if id == "" {
		return window, ""
	}
	for _, p := range a.PluginList() {
		for _, t := range p.Themes {
			if t.ID != id || !p.Enabled {
				continue
			}
			c := t.Light
			if theme == "dark" {
				c = t.Dark
			}
			if c.Window != "" {
				window = c.Window
			}
			hex := func(s string) string { return strings.TrimPrefix(s, "#") }
			return window, "&look=" + strings.Join([]string{hex(c.Window), hex(c.Canvas), hex(c.Raised), hex(c.Sunken)}, ".")
		}
	}
	return window, ""
}
