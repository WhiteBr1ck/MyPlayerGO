package service

import (
	"archive/zip"
	"bytes"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/extcat"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/plugin"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

const testPlugin = `{
  "schema": 1, "id": "t.pack", "version": "1.0", "name": {"zh-CN": "包", "en-US": "Pack"},
  "shaders": [
    {"id": "a", "name": "A", "files": ["a.glsl"]},
    {"id": "b", "name": "B", "files": ["b.glsl"], "for": "hdr"}
  ],
  "hdrPresets": [{"id": "dark", "name": {"zh-CN": "暗", "en-US": "Dark"}, "curve": "hable", "targetPeak": 600, "computePeak": false}],
  "themes": [{"id": "moss", "name": "Moss", "light": {"window": "#e3eae1", "canvas": "#f3f7f1"}}]
}`

func pluginZip(t *testing.T, manifest string) string {
	t.Helper()
	var buf bytes.Buffer
	w := zip.NewWriter(&buf)
	const hook = "//!HOOK MAIN\n//!BIND HOOKED\nvec4 hook() { return HOOKED_tex(HOOKED_pos); }\n"
	for name, text := range map[string]string{"plugin.json": manifest, "a.glsl": hook + "// a\n", "b.glsl": hook + "// b\n"} {
		f, err := w.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		_, _ = f.Write([]byte(text))
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return saveZip(t, buf.Bytes())
}

func pluginAPI(t *testing.T) *AppAPI {
	t.Helper()
	noCatalog(t)
	a := newTestAPI(t)
	a.mpv = mpv.NewController(a.store.DataDir, a.store, nil)
	t.Cleanup(func() { mpv.SetPluginPresets(nil) })
	a.startPlugins(true)
	return a
}

func offer(t *testing.T, a *AppAPI, file string) *PluginOffer {
	t.Helper()
	p, err := a.takeFile(file)
	if err != nil || p.Offer == nil || p.Extension != "" {
		t.Fatalf("%+v %v", p, err)
	}
	return p.Offer
}

func TestPluginInstallAndSwitches(t *testing.T) {
	a := pluginAPI(t)
	file := pluginZip(t, testPlugin)
	of := offer(t, a, file)
	if of.Plugin.ID != "t.pack" || of.Replaces != "" || len(of.Plugin.Shaders) != 2 || len(of.Plugin.HdrPresets) != 1 || len(of.Plugin.Themes) != 1 {
		t.Fatalf("%+v", of)
	}
	if len(a.PluginList()) != 0 {
		t.Fatal("installed before the user said yes")
	}
	// What was shown is what is installed, whatever is at the path now.
	if err := os.WriteFile(file, []byte("something else"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := a.PluginInstall("another token"); err == nil {
		t.Fatal("a token of no offer passed")
	}
	l, err := a.PluginInstall(of.Token)
	if err != nil || len(l) != 1 || !l[0].Enabled || l[0].Broken != "" || l[0].Shaders[0].On {
		t.Fatalf("%+v %v", l, err)
	}
	if _, err := a.PluginInstall(of.Token); err == nil {
		t.Fatal("a token works twice")
	}
	ps := a.HdrPresets()
	if len(ps) != 1 || ps[0].ID != "t.pack/dark" || ps[0].Hdr.Preset != "t.pack/dark" || ps[0].Hdr.Algorithm != "hable" || ps[0].Hdr.ComputePeak || ps[0].Names["en-US"] != "Dark" {
		t.Fatalf("%+v", ps)
	}

	// The switches.
	if l, err = a.PluginSetShader("t.pack", "a", true); err != nil || !l[0].Shaders[0].On || l[0].Shaders[1].On {
		t.Fatalf("%+v %v", l, err)
	}
	if _, err := a.PluginSetShader("t.pack", "zzz", true); err == nil {
		t.Error("a shader it doesn't have")
	}
	if _, err := a.PluginSetEnabled("t.none", true); err == nil {
		t.Error("a plugin that isn't there")
	}
	if l, err = a.PluginSetEnabled("t.pack", false); err != nil || l[0].Enabled || len(a.HdrPresets()) != 0 {
		t.Fatalf("off: %+v %v", l, err)
	}

	// An update keeps them, but not a shader that is gone.
	next := strings.Replace(strings.Replace(testPlugin, `"1.0"`, `"1.1"`, 1), `{"id": "b", "name": "B"`, `{"id": "c", "name": "C"`, 1)
	if _, err := a.PluginSetShader("t.pack", "b", true); err != nil {
		t.Fatal(err)
	}
	of = offer(t, a, pluginZip(t, next))
	if of.Replaces != "1.0" {
		t.Fatalf("%+v", of)
	}
	if l, err = a.PluginInstall(of.Token); err != nil || l[0].Version != "1.1" || l[0].Enabled {
		t.Fatalf("%+v %v", l, err)
	}
	if s := a.store.Snapshot().Plugins["t.pack"]; !s.Off || !slices.Equal(s.Shaders, []string{"a"}) {
		t.Fatalf("%+v", s)
	}

	// Gone, with its switches.
	if l, err = a.PluginUninstall("t.pack"); err != nil || len(l) != 0 || len(a.store.Snapshot().Plugins) != 0 {
		t.Fatalf("%+v %v", l, err)
	}
	if _, err := os.Stat(plugin.PathOf(a.store.DataDir, "t.pack")); err == nil {
		t.Error("its folder stayed")
	}
}

func TestPluginDrop(t *testing.T) {
	a := pluginAPI(t)
	of := offer(t, a, pluginZip(t, testPlugin))
	a.PluginDrop(of.Token)
	if _, err := a.PluginInstall(of.Token); err == nil || err.Error() != i18n.T("plugin.err.expired") {
		t.Fatal(err)
	}
}

// A shader mpv refused is off, says so, and stays off until it is switched
// on again.
func TestPluginShaderFailed(t *testing.T) {
	a := pluginAPI(t)
	if _, err := a.PluginInstall(offer(t, a, pluginZip(t, testPlugin)).Token); err != nil {
		t.Fatal(err)
	}
	for _, s := range []string{"a", "b"} {
		if _, err := a.PluginSetShader("t.pack", s, true); err != nil {
			t.Fatal(err)
		}
	}
	a.pluginShadersFailed([]mpv.PluginShader{{Plugin: "t.pack", ID: "b"}})
	s := a.PluginList()[0].Shaders
	if !s[0].On || s[0].Failed || s[1].On || !s[1].Failed {
		t.Fatalf("%+v", s)
	}
	if n := a.mpv.Snapshot().Notice; n == nil || !strings.Contains(n.Text, "B（包）") {
		t.Errorf("notice %+v", n)
	}
	l, _ := a.PluginSetShader("t.pack", "b", true)
	if !l[0].Shaders[1].On || l[0].Shaders[1].Failed {
		t.Errorf("%+v", l[0].Shaders)
	}
}

func TestPluginRefusals(t *testing.T) {
	a := pluginAPI(t)
	ver := buildinfo.Version
	buildinfo.Version = "0.2.2"
	t.Cleanup(func() { buildinfo.Version = ver })
	if p, err := a.takeFile(pluginZip(t, strings.Replace(testPlugin, `"id": "t.pack"`, `"minApp": "9.0.0", "id": "t.pack"`, 1))); err != nil || p.Offer != nil || p.Refused != i18n.T("plugin.err.needApp", "v9.0.0") {
		t.Errorf("a later app's: %+v %v", p, err)
	}
	if p, err := a.takeFile(pluginZip(t, `{"schema": 9}`)); err != nil || p.Offer != nil || p.Refused != i18n.T("plugin.err.schema", 1) {
		t.Errorf("a later schema: %+v %v", p, err)
	}
	neither, _ := zipOf(t, map[string]string{"x.txt": "whatever"})
	if _, err := a.takeFile(saveZip(t, neither)); err == nil || err.Error() != i18n.T("plugin.err.unknownFile") {
		t.Errorf("neither: %v", err)
	}
	if len(a.PluginList()) != 0 {
		t.Error("something was installed")
	}
}

// Our own extensions' zips are taken as before.
func TestPluginPickTakesExtensions(t *testing.T) {
	a := pluginAPI(t)
	z, sum := bdjZip(t)
	useBuiltin(t, &extcat.Manifest{Schema: 1, Extensions: []extcat.Entry{bdjEntry(z, sum, "b.zip")}})
	if p, err := a.takeFile(saveZip(t, z)); err != nil || p.Extension != extBDJ || p.Offer != nil {
		t.Fatalf("%+v %v", p, err)
	}
	if !a.extInstalled(extBDJ) || len(a.PluginList()) != 0 {
		t.Error("not installed as an extension")
	}
}

// A folder that was tampered with is shown, never used.
func TestPluginBroken(t *testing.T) {
	a := pluginAPI(t)
	if _, err := a.PluginInstall(offer(t, a, pluginZip(t, testPlugin)).Token); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(plugin.PathOf(a.store.DataDir, "t.pack"), "a.glsl"), nil, 0o644); err != nil {
		t.Fatal(err)
	}
	a.startPlugins(true)
	l := a.PluginList()
	if len(l) != 1 || l[0].Broken == "" || len(l[0].Shaders) != 0 || len(a.HdrPresets()) != 0 {
		t.Fatalf("%+v", l)
	}
	if of := offer(t, a, pluginZip(t, testPlugin)); of.Replaces != "?" {
		t.Errorf("%+v", of)
	}
	if l, err := a.PluginUninstall("t.pack"); err != nil || len(l) != 0 {
		t.Errorf("%+v %v", l, err)
	}
}

func TestBootColors(t *testing.T) {
	a := pluginAPI(t)
	if _, err := a.PluginInstall(offer(t, a, pluginZip(t, testPlugin)).Token); err != nil {
		t.Fatal(err)
	}
	check := func(theme, window, look string) {
		t.Helper()
		if w, l := BootColors(a, theme); w != window || l != look {
			t.Errorf("%s: %s %s", theme, w, l)
		}
	}
	check("light", "#ececee", "")
	_ = a.store.Update(func(st *store.State) { st.Settings.ThemePack = "t.pack/moss" })
	check("light", "#e3eae1", "&look=e3eae1.f3f7f1..")
	check("dark", "#111214", "&look=...")
	_, _ = a.PluginSetEnabled("t.pack", false)
	check("light", "#ececee", "")
}

// An extra player's switch goes to the main process, which tells the others.
func TestPluginSwitchFromInstance(t *testing.T) {
	h, _, _ := newTestHub(t)
	var got []pluginSwitch
	h.onPluginShaders = func(origin string, ws []pluginSwitch) error {
		got = ws
		h.broadcast("plugins", origin)
		return nil
	}
	maker, other := testLink(h, "a"), testLink(h, "b")
	for _, l := range []*instanceLink{maker, other} {
		if err := l.flush(InstancePlayer{Running: true}); err != nil {
			t.Fatal(err)
		}
	}
	want := []pluginSwitch{{Plugin: "t.pack", Shader: "b", Failed: true}, {Plugin: "t.pack", Shader: "a", On: true}}
	if err := maker.post("/instance/plugin-shaders", map[string]any{"id": "a", "switches": want}); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(got, want) || <-h.commands("b") != "plugins" {
		t.Fatalf("%+v", got)
	}
}
