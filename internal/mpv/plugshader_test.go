package mpv

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/shaders"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestPluginShaderFits(t *testing.T) {
	for _, c := range []struct {
		want     string
		transfer string
		dovi     int
		fits     bool
	}{
		{"all", "", 0, true}, {"all", "PQ", 0, true},
		{"sdr", "", 0, false}, {"sdr", "BT.1886", 0, true}, {"sdr", "PQ", 0, false}, {"sdr", "BT.1886", 5, false},
		{"hdr", "", 0, false}, {"hdr", "BT.1886", 0, false}, {"hdr", "HLG", 0, true}, {"hdr", "BT.1886", 5, true},
	} {
		if got := (PluginShader{For: c.want}).fits(c.transfer, c.dovi); got != c.fits {
			t.Errorf("%+v: %v", c, got)
		}
	}
}

func TestShaderFailure(t *testing.T) {
	const pl = "vo/gpu-next/libplacebo"
	for text, want := range map[string]bool{
		"Failed executing hook, disabling\n":         true,
		"Failed to parse user shader:\n":             true,
		"shaderc output:\n":                          false,
		"[ 80] // Failed\n":                          false,
		"Failed creating render pass for dispatch\n": false,
		"Shader appears to contain no headers?\n":    false,
	} {
		if shaderFailure(pl, text) != want || shaderFailure("ffmpeg", text) {
			t.Errorf("%q", text)
		}
	}
}

// A text mpv read or refused before goes in as another file.
func TestPluginShaderCopies(t *testing.T) {
	var p plugShaders
	p.forget()
	defer func() { p.forget() }()
	f := filepath.Join(t.TempDir(), "a.glsl")
	one, two := []byte("one"), []byte("two")
	if p.give(f, one) != f || p.give(f, one) != f {
		t.Fatal("the first text should go in as it is")
	}
	at := p.give(f, two)
	if at == f || p.give(f, two) != at || p.give(f, one) != f {
		t.Fatal("another text at the same path needs a file of its own, and keeps it")
	}
	p.bad[textKey(one)] = true
	delete(p.path, f+"|"+textKey(one))
	again := p.give(f, one)
	raw, _ := os.ReadFile(again)
	if again == f || !strings.HasPrefix(string(raw), "one") || string(raw) == "one" {
		t.Fatalf("a refused text went in unchanged: %s %q", again, raw)
	}
	dir := p.dir
	p.forget()
	if _, err := os.Stat(dir); err == nil {
		t.Error("the copies stayed")
	}
}

func TestPluginPresets(t *testing.T) {
	defer SetPluginPresets(nil)
	SetPluginPresets([]HdrPreset{{ID: "a.b/dark", Hdr: store.HdrToneMappingSettings{Algorithm: "hable", Preset: "a.b/dark"}}})
	root := t.TempDir()
	if !hdrPresetInstalled(root, "a.b/dark") || hdrPresetInstalled(root, "a.b/other") {
		t.Fatal("presets of plugins")
	}
	h := store.HdrToneMappingSettings{Algorithm: "hable", Preset: "a.b/dark", ToneMode: "standard"}
	if a := strings.Join(hdrArgs(h, hdrPresetInstalled(root, h.Preset)), " "); !strings.Contains(a, "--tone-mapping=hable") {
		t.Error(a)
	}
	SetPluginPresets(nil)
	if a := strings.Join(hdrArgs(h, hdrPresetInstalled(root, h.Preset)), " "); !strings.Contains(a, "--tone-mapping=bt.2390") {
		t.Error("gone, the look's own curve should be back: " + a)
	}
}

// TestPluginShadersIPC puts working and broken shaders into a real mpv
// (opt-in, as TestEnhanceIPC).
func TestPluginShadersIPC(t *testing.T) {
	if os.Getenv("MPG_MPV_IT") != "1" {
		t.Skip("set MPG_MPV_IT=1 to run against a real mpv")
	}
	exe := os.Getenv("MPG_MPV_EXE")
	if exe == "" {
		exe = filepath.Join("..", "..", "dist", "MyPlayerGO-Portable", "runtime", "mpv", "mpv.com")
	}
	root := t.TempDir()
	sp, err := shaders.EnsureRuntimeAssets(root)
	if err != nil {
		t.Fatal(err)
	}
	const head = "//!HOOK MAIN\n//!BIND HOOKED\n"
	shader := func(id, text, films string) PluginShader {
		f := filepath.Join(root, id+".glsl")
		if err := os.WriteFile(f, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
		return PluginShader{Plugin: "t.t", ID: id, Files: []string{f}, For: films}
	}
	ok := shader("ok", head+"vec4 hook() { return HOOKED_tex(HOOKED_pos) * 0.9; }\n", "all")
	ok2 := shader("ok2", head+"vec4 hook() { return HOOKED_tex(HOOKED_pos).bgra; }\n", "sdr")
	hdr := shader("hdr", head+"vec4 hook() { return HOOKED_tex(HOOKED_pos) * 0.5; }\n", "hdr")
	bad := shader("bad", head+"vec4 hook() { return HOOKED_tex(HOOKED_pos) + nonsense; }\n", "all")
	width := shader("width", "//!HOOK MAIN\n//!BIND HOOKED\n//!WIDTH wrong words here +\nvec4 hook() { return HOOKED_tex(HOOKED_pos); }\n", "all")

	pipe, cleanup := ipcAddress("plugin-test", 0)
	defer cleanup()
	args := append([]string{"--no-config", "--vo=gpu-next", "--idle=yes", "--force-window=yes", "--geometry=640x360+40+40", "--focus-on=never", "--loop-file=inf",
		"--input-ipc-server=" + pipe, "--glsl-shaders-append=" + sp.ToneAdjust, "--glsl-shaders-append=" + sp.IslandBlur}, gpuAPIArgs()...)
	cmd := exec.Command(exe, append(args, "av://lavfi:testsrc2=size=640x360:rate=24")...)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	f, err := dialIPC(pipe, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	cc := newCmdConn(f)
	defer func() {
		_, _ = cc.call(time.Second, "quit")
		cc.close()
		done := make(chan struct{})
		go func() { _ = cmd.Wait(); close(done) }()
		select {
		case <-done:
		case <-time.After(3 * time.Second):
			_ = cmd.Process.Kill() // our own process only
		}
	}()

	failed := make(chan string, 8)
	c := &Controller{portableRoot: root, shaderPaths: sp, cmdc: cc, pipe: pipe}
	c.OnShadersFailed = func(l []PluginShader) {
		for _, s := range l {
			failed <- s.ID
		}
	}
	defer func() {
		c.mu.Lock()
		c.plug.forget()
		c.mu.Unlock()
	}()
	own := []string{sp.ToneAdjust, sp.IslandBlur}
	c.shaderList = strings.Join(own, "|")
	wait := func(what string, want ...string) {
		t.Helper()
		var got []string
		for range want {
			select {
			case id := <-failed:
				got = append(got, id)
			case <-time.After(8 * time.Second):
				t.Fatalf("%s: blamed %v, want %v", what, got, want)
			}
		}
		select {
		case id := <-failed:
			got = append(got, id)
		case <-time.After(1500 * time.Millisecond):
		}
		if !slices.Equal(got, want) {
			t.Fatalf("%s: blamed %v, want %v", what, got, want)
		}
	}
	list := func(what string, want ...PluginShader) {
		t.Helper()
		raw, err := cc.call(time.Second, "get_property", "glsl-shaders")
		if err != nil {
			t.Fatal(err)
		}
		var l []string
		_ = json.Unmarshal(raw, &l)
		if len(l) != len(want)+2 || !slices.Equal(l[len(want):], own) {
			t.Fatalf("%s: %v", what, l)
		}
		for i, s := range want {
			if a, b := filepath.Base(l[i]), filepath.Base(s.Files[0]); a != b && !strings.HasSuffix(a, "-"+b) {
				t.Fatalf("%s: %v", what, l)
			}
		}
	}

	// Before the first frame: only what goes with any film.
	c.SetPluginShaders([]PluginShader{ok, ok2, hdr})
	list("film not known", ok)
	c.mu.Lock()
	c.snap.Transfer = "BT.1886"
	c.mu.Unlock()
	c.syncPluginShaders()
	list("SDR film", ok, ok2)
	wait("good ones")

	c.SetPluginShaders([]PluginShader{bad})
	wait("one", "bad")
	list("one", []PluginShader{}...)

	c.SetPluginShaders([]PluginShader{ok, bad, ok2, width})
	wait("among others", "bad", "width")
	list("among others", ok, ok2)

	// Switched on again: mpv would leave it out in silence.
	c.SetPluginShaders([]PluginShader{bad})
	wait("again", "bad")

	// Mended by an update at the same path, which mpv has read already.
	if err := os.WriteFile(bad.Files[0], []byte(head+"vec4 hook() { return HOOKED_tex(HOOKED_pos); }\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	c.SetPluginShaders([]PluginShader{bad})
	wait("mended")
	list("mended", bad)

	// A broken one that is not a plugin's.
	foreign := shader("foreign", head+"vec4 hook() { return elsewhere; }\n", "all")
	if _, err := cc.call(time.Second, "set_property", "glsl-shaders", append([]string{bad.Files[0], foreign.Files[0]}, own...)); err != nil {
		t.Fatal(err)
	}
	wait("someone else's")
	list("someone else's", bad)

	// Paused, and broken by an update.
	_, _ = cc.call(time.Second, "set_property", "pause", true)
	if err := os.WriteFile(ok.Files[0], []byte(head+"vec4 hook() { oops }\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	c.SetPluginShaders([]PluginShader{ok2, ok})
	wait("paused", "ok")
	list("paused", ok2)

	// A picture has none.
	c.mu.Lock()
	c.source.Path = `C:\a.jpg`
	c.mu.Unlock()
	c.syncPluginShaders()
	list("a picture", []PluginShader{}...)
}
