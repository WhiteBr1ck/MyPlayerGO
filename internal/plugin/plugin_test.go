package plugin

import (
	"archive/zip"
	"bytes"
	"encoding/binary"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

const (
	hook = "//!HOOK MAIN\n//!BIND HOOKED\nvec4 hook() { return HOOKED_tex(HOOKED_pos); }\n"
	good = `{
  "schema": 1, "id": "tester.pack", "version": "1.0",
  "name": {"zh-CN": "测试", "en-US": "Test"},
  "shaders": [{"id": "grain", "name": "Grain", "files": ["shaders/grain.glsl"]}],
  "hdrPresets": [{"id": "dark", "name": "Dark", "curve": "bt.2390", "contrastRecovery": 0.3, "targetPeak": 1000}],
  "themes": [{"id": "moss", "name": "Moss", "light": {"accent": "#2E7D4F", "window": "#e9efe9"}, "dark": {"window": "#101411"}}]
}`
)

type entry struct {
	name, data string
	edit       func(h *zip.FileHeader)
}

func pack(t testing.TB, es ...entry) []byte {
	t.Helper()
	var buf bytes.Buffer
	w := zip.NewWriter(&buf)
	for _, e := range es {
		h := &zip.FileHeader{Name: e.name, Method: zip.Deflate}
		if e.edit != nil {
			e.edit(h)
		}
		f, err := w.CreateHeader(h)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.Write([]byte(e.data)); err != nil && e.data != "" {
			t.Fatal(err)
		}
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func goodPack(more ...entry) []entry {
	return append([]entry{{name: "plugin.json", data: good}, {name: "shaders/grain.glsl", data: hook}}, more...)
}

func keyOf(err error) string {
	var e *Error
	if errors.As(err, &e) {
		return strings.TrimPrefix(e.Key, "plugin.err.")
	}
	return fmt.Sprintf("(%v)", err)
}

func TestGood(t *testing.T) {
	for name, es := range map[string][]entry{
		"root": goodPack(entry{name: "README.md"}, entry{name: "LICENSE", data: "MIT"}, entry{name: "说明.txt"}),
		"one folder": {
			{name: "pack/"}, {name: "pack/plugin.json", data: "\uFEFF" + good}, {name: "pack/shaders/"}, {name: "pack/shaders/grain.glsl", data: hook},
		},
		"backslashes": {{name: `pack\plugin.json`, data: good}, {name: `pack\shaders\grain.glsl`, data: hook}},
	} {
		p, err := readZip(pack(t, es...))
		if err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		m := p.Manifest
		if m.Shaders[0].For != "all" || m.HdrPresets[0].Gamut != "perceptual" || !*m.HdrPresets[0].ComputePeak || m.Themes[0].Light.Accent != "#2e7d4f" {
			t.Errorf("%s: defaults not filled in: %+v", name, m)
		}
		for _, f := range p.files {
			if strings.HasPrefix(f.name, "pack") {
				t.Errorf("%s: %s keeps the folder", name, f.name)
			}
		}
	}
}

func TestText(t *testing.T) {
	x := Text{"zh-TW": "繁", "en-US": "en", "fr": "fr"}
	for lang, want := range map[string]string{"zh-CN": "繁", "zh-TW": "繁", "en-US": "en"} {
		if got := x.In(lang); got != want {
			t.Errorf("%s: %q", lang, got)
		}
	}
	if (Text{"ja": "b", "fr": "a"}).In("zh-CN") != "a" || (Text{"": "x"}).In("en-US") != "x" || (Text{}).In("zh-CN") != "" {
		t.Error("fallback")
	}
}

// What a manifest is refused for: each case changes one thing of a good one.
func TestManifestRefusals(t *testing.T) {
	long := strings.Repeat("长", 41)
	for _, c := range []struct{ old, new, key, field string }{
		{`"schema": 1,`, ``, "missing", "schema"},
		{`"schema": 1`, `"schema": 2`, "schema", "1"},
		{`"schema": 1`, `"schema": "1"`, "schema", "1"},
		{`"tester.pack"`, `""`, "missing", "id"},
		{`"tester.pack"`, `"pack"`, "id", ""},
		{`"tester.pack"`, `"Tester.pack"`, "id", ""},
		{`"tester.pack"`, `"../x.y"`, "id", ""},
		{`"tester.pack"`, `"a.b.c"`, "id", ""},
		{`"tester.pack"`, `"con.pack"`, "id", ""},
		{`"tester.pack"`, `"a.` + strings.Repeat("b", 64) + `"`, "id", ""},
		{`"version": "1.0"`, `"version": ""`, "missing", "version"},
		{`"version": "1.0"`, `"version": "1 0"`, "version", ""},
		{`"version": "1.0"`, `"version": 1`, "type", "version"},
		{`"version": "1.0"`, `"version": "1.0", "minApp": "new"`, "minApp", ""},
		{`"version": "1.0"`, `"version": "1.0", "minApp": "1.2"`, "minApp", ""},
		{`"name": {"zh-CN": "测试", "en-US": "Test"},`, ``, "missing", "name"},
		{`"name": {"zh-CN": "测试", "en-US": "Test"},`, `"name": 5,`, "textType", ""},
		{`"测试"`, `"` + long + `"`, "long", "name.zh-CN"},
		{`"测试"`, `"a\u202eb"`, "chars", "name.zh-CN"},
		{`"测试"`, `"a\nb"`, "chars", "name.zh-CN"},
		{`"version": "1.0"`, `"version": "1.0", "homepage": "http://a.b"`, "homepage", ""},
		{`"version": "1.0"`, `"version": "1.0", "homepage": "javascript:x"`, "homepage", ""},
		{`"version": "1.0"`, `"version": "1.0", "homepage": "https://a@b"`, "homepage", ""},
		{`"version": "1.0"`, `"version": "1.0", "author": "` + long + `"`, "long", "author"},
		{`"id": "grain"`, `"id": "Grain"`, "itemId", "shaders[0].id"},
		{`"id": "grain", "name": "Grain"`, `"id": "grain"`, "missing", "shaders[0].name"},
		{`["shaders/grain.glsl"]`, `[]`, "missing", "shaders[0].files"},
		{`["shaders/grain.glsl"]`, `["shaders/grain.glsl"], "for": "dv"`, "choice", "shaders[0].for"},
		{`["shaders/grain.glsl"]}`, `["shaders/grain.glsl"]}, {"id": "grain", "name": "x", "files": ["a"]}`, "twice", "shaders[1].id"},
		{`"bt.2390"`, `"bt.9999"`, "choice", "hdrPresets[0].curve"},
		{`"curve": "bt.2390",`, ``, "missing", "hdrPresets[0].curve"},
		{`"targetPeak": 1000`, `"targetPeak": 1000, "gamut": "auto"`, "choice", "hdrPresets[0].gamut"},
		{`"targetPeak": 1000`, `"targetPeak": 20000`, "range", "hdrPresets[0].targetPeak"},
		{`"targetPeak": 1000`, `"targetPeak": -1`, "range", "hdrPresets[0].targetPeak"},
		{`0.3`, `1.5`, "range", "hdrPresets[0].contrastRecovery"},
		{`"#e9efe9"`, `"#e9e"`, "color", "themes[0].light.window"},
		{`"#e9efe9"`, `"red;x"`, "color", "themes[0].light.window"},
		{`"#e9efe9"`, `"#808080"`, "contrast", "themes[0].light.window"},
		{`"#101411"`, `"#404040"`, "contrast", "themes[0].dark.window"},
		{`, "light": {"accent": "#2E7D4F", "window": "#e9efe9"}, "dark": {"window": "#101411"}`, ``, "missing", "themes[0].light / dark"},
		{`"themes"`, `"themes": [], "x"`, "", ""}, // fields it doesn't know
		{`"id": "tester.pack"`, `"id": "tester.pack",,`, "json", "2"},
	} {
		s := strings.Replace(good, c.old, c.new, 1)
		if s == good {
			t.Fatalf("%q isn't in the good one", c.old)
		}
		_, err := Parse([]byte(s))
		if c.key == "" {
			if err != nil {
				t.Errorf("%s: %v", c.new, err)
			}
			continue
		}
		if keyOf(err) != c.key {
			t.Errorf("%s → %s: got %s", c.old, c.new, keyOf(err))
			continue
		}
		for _, lang := range []string{i18n.ZhCN, i18n.ZhTW, i18n.EnUS} {
			i18n.SetLang(lang)
			if msg := err.Error(); !strings.Contains(msg, c.field) || strings.Contains(msg, "%!") || strings.Contains(msg, "plugin.err") {
				t.Errorf("%s, %s: %q doesn't name %s", c.key, lang, msg, c.field)
			}
		}
		i18n.SetLang(i18n.ZhCN)
	}
	if _, err := Parse([]byte(`{"schema": 1, "id": "a.b", "version": "1", "name": "x"}`)); keyOf(err) != "empty" {
		t.Errorf("nothing in it: %v", err)
	}
	if _, err := Parse([]byte(`[]`)); err == nil {
		t.Error("a list passed")
	}
}

func TestZipRefusals(t *testing.T) {
	big := strings.Repeat("a", maxFile+1)
	many := goodPack()
	for i := range maxEntries {
		many = append(many, entry{name: fmt.Sprintf("n/%d.txt", i)})
	}
	total := goodPack()
	for i := range 9 {
		total = append(total, entry{name: fmt.Sprintf("n/%d.txt", i), data: big[:maxFile]})
	}
	link := func(h *zip.FileHeader) { h.SetMode(fs.ModeSymlink | 0o777) }
	for _, c := range []struct {
		name string
		es   []entry
		key  string
	}{
		{"exe", goodPack(entry{name: "a.exe"}), "fileType"},
		{"js", goodPack(entry{name: "a.js"}), "fileType"},
		{"another json", goodPack(entry{name: "b.json"}), "fileType"},
		{"no extension", goodPack(entry{name: "README"}), "fileType"},
		{"hidden", goodPack(entry{name: ".DS_Store"}), "path"},
		{"up", goodPack(entry{name: "../a.txt"}), "path"},
		{"up inside", goodPack(entry{name: "a/../../b.txt"}), "path"},
		{"up, backslash", goodPack(entry{name: `..\a.txt`}), "path"},
		{"absolute", goodPack(entry{name: "/a.txt"}), "path"},
		{"drive", goodPack(entry{name: "C:/a.txt"}), "path"},
		{"stream", goodPack(entry{name: "a.txt:b.txt"}), "path"},
		{"device", goodPack(entry{name: "nul.txt"}), "path"},
		{"device folder", goodPack(entry{name: "Com1/a.txt"}), "path"},
		{"dot at the end", goodPack(entry{name: "a./b.txt"}), "path"},
		{"space at the end", goodPack(entry{name: "a /b.txt"}), "path"},
		{"twisted", goodPack(entry{name: "a\u202etxt.md"}), "path"},
		{"long path", goodPack(entry{name: strings.Repeat("a/", 120) + "b.txt"}), "path"},
		{"link", goodPack(entry{name: "a.txt", data: "/etc/passwd", edit: link}), "link"},
		{"same but case", goodPack(entry{name: "a.txt"}, entry{name: "A.txt"}), "sameName"},
		{"twice", goodPack(entry{name: "a.txt"}, entry{name: "a.txt"}), "sameName"},
		{"folders but case", goodPack(entry{name: "Shaders/b.glsl"}), "sameName"},
		{"file and folder", goodPack(entry{name: "a.txt"}, entry{name: "a.txt/b.txt"}), "sameName"},
		{"composed", goodPack(entry{name: "\u00e9.txt"}, entry{name: "e\u0301.txt"}), "sameName"},
		{"one big file", goodPack(entry{name: "a.txt", data: big}), "fileBig"},
		{"all of it", total, "totalBig"},
		{"many", many, "tooMany"},
		{"password", goodPack(entry{name: "a.txt", data: "x", edit: func(h *zip.FileHeader) { h.Flags |= 1 }}), "unreadable"},
		{"not a picture", goodPack(entry{name: "a.png", data: "MZ"}), "image"},
		{"no description", []entry{{name: "a.txt"}}, "noManifest"},
		{"two folders", []entry{{name: "a/plugin.json", data: good}, {name: "b/x.txt"}}, "noManifest"},
		{"shader missing", []entry{{name: "plugin.json", data: good}}, "noFile"},
		{"shader but case", []entry{{name: "plugin.json", data: good}, {name: "shaders/Grain.glsl", data: hook}}, "noFile"},
		{"no hook", []entry{{name: "plugin.json", data: good}, {name: "shaders/grain.glsl", data: "not a shader"}}, "shaderHook"},
		{"NUL", []entry{{name: "plugin.json", data: good}, {name: "shaders/grain.glsl", data: hook + "\x00"}}, "shaderText"},
		{"GBK", []entry{{name: "plugin.json", data: good}, {name: "shaders/grain.glsl", data: hook + "// \xd6\xd0"}}, "shaderText"},
		{"a text as shader", []entry{{name: "plugin.json", data: strings.Replace(good, "grain.glsl", "grain.txt", 1)}, {name: "shaders/grain.txt", data: hook}}, "shaderExt"},
		{"leaves the folder", []entry{{name: "plugin.json", data: strings.Replace(good, "shaders/grain.glsl", "../../x.glsl", 1)}}, "noFile"},
	} {
		_, err := readZip(pack(t, c.es...))
		if keyOf(err) != c.key {
			t.Errorf("%s: got %s (%v), want %s", c.name, keyOf(err), err, c.key)
		}
	}
	if _, err := readZip([]byte("PK nothing")); keyOf(err) != "notZip" {
		t.Errorf("not a zip: %v", err)
	}
}

// A header that says a file is small doesn't get more of it in.
func TestHeaderLies(t *testing.T) {
	raw := pack(t, goodPack(entry{name: "z.txt", data: strings.Repeat("a", 2*maxFile)})...)
	// The sizes in the central directory: z.txt's is the last entry's.
	i := bytes.LastIndex(raw, []byte("PK\x01\x02"))
	binary.LittleEndian.PutUint32(raw[i+24:], 10)
	if _, err := readZip(raw); err == nil {
		t.Fatal("a file larger than its header passed")
	}
}

func TestZipTooBig(t *testing.T) {
	f := filepath.Join(t.TempDir(), "big.zip")
	if err := os.WriteFile(f, make([]byte, maxZip+1), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := ReadZip(f); keyOf(err) != "zipBig" {
		t.Fatal(err)
	}
}

func version(t *testing.T, v string) *Package {
	t.Helper()
	p, err := readZip(pack(t, entry{name: "plugin.json", data: strings.Replace(good, `"1.0"`, `"`+v+`"`, 1)}, entry{name: "shaders/grain.glsl", data: hook}, entry{name: "v" + v + ".txt"}))
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func only(t *testing.T, root string) Installed {
	t.Helper()
	l := List(root)
	if len(l) != 1 {
		t.Fatalf("installed: %+v", l)
	}
	return l[0]
}

func leftovers(t *testing.T, root string) []string {
	t.Helper()
	l, _ := filepath.Glob(filepath.Join(Dir(root), ".*"))
	return l
}

func TestInstallReplaceUninstall(t *testing.T) {
	root := t.TempDir()
	if len(List(root)) != 0 {
		t.Fatal("something installed in an empty folder")
	}
	for _, v := range []string{"1.0", "2.0", "2.0"} {
		if err := version(t, v).Install(root); err != nil {
			t.Fatal(err)
		}
		in := only(t, root)
		if in.Err != nil || in.Manifest.Version != v {
			t.Fatalf("%+v", in)
		}
		if _, err := os.Stat(filepath.Join(in.Dir, "v"+v+".txt")); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := os.Stat(filepath.Join(PathOf(root, "tester.pack"), "v1.0.txt")); err == nil {
		t.Error("a file of the old version stayed")
	}
	if l := leftovers(t, root); len(l) > 0 {
		t.Errorf("left: %v", l)
	}
	if err := Uninstall(root, "tester.pack"); err != nil {
		t.Fatal(err)
	}
	if len(List(root)) != 0 || len(leftovers(t, root)) > 0 {
		t.Error("not gone")
	}
	if err := Uninstall(root, "tester.pack"); err != nil {
		t.Errorf("again: %v", err)
	}
	if err := Uninstall(root, "../x"); err == nil {
		t.Error("a path as an id passed")
	}
}

// A crash between the two renames: the old version comes back.
func TestCrashWhileReplacing(t *testing.T) {
	root := t.TempDir()
	if err := version(t, "1.0").Install(root); err != nil {
		t.Fatal(err)
	}
	// What the crash leaves: the old one set aside, the new one not in place.
	parent := Dir(root)
	stage := filepath.Join(parent, ".tester.pack-123")
	if err := version(t, "2.0").write(filepath.Join(stage, "new")); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(PathOf(root, "tester.pack"), filepath.Join(stage, oldName)); err != nil {
		t.Fatal(err)
	}
	Recover(root)
	if in := only(t, root); in.Err != nil || in.Manifest.Version != "1.0" {
		t.Fatalf("%+v", in)
	}
	if l := leftovers(t, root); len(l) > 0 {
		t.Errorf("left: %v", l)
	}

	// Before the first rename, and after the second: what is there stays.
	for _, dir := range []string{"new", oldName} {
		if err := version(t, "3.0").write(filepath.Join(parent, ".tester.pack-9", dir)); err != nil {
			t.Fatal(err)
		}
		Recover(root)
		if in := only(t, root); in.Err != nil || in.Manifest.Version != "1.0" || len(leftovers(t, root)) > 0 {
			t.Fatalf("%s: %+v", dir, in)
		}
	}
}

func TestBrokenFolders(t *testing.T) {
	break1 := func(name string, f func(dir string) error, key string) {
		root := t.TempDir()
		if err := version(t, "1.0").Install(root); err != nil {
			t.Fatal(err)
		}
		if err := f(PathOf(root, "tester.pack")); err != nil {
			t.Fatal(err)
		}
		in := only(t, root)
		if in.Manifest != nil || keyOf(in.Err) != key {
			t.Errorf("%s: %+v", name, in)
		}
	}
	write := func(name, data string) func(string) error {
		return func(dir string) error { return os.WriteFile(filepath.Join(dir, name), []byte(data), 0o644) }
	}
	remove := func(name string) func(string) error {
		return func(dir string) error { return os.Remove(filepath.Join(dir, name)) }
	}
	seen := t.TempDir()
	if err := errors.Join(version(t, "1.0").Install(seen), write(".DS_Store", "x")(PathOf(seen, "tester.pack"))); err != nil {
		t.Fatal(err)
	}
	if in := only(t, seen); in.Err != nil {
		t.Errorf("looked into by the Finder: %v", in.Err)
	}
	break1("no description", remove("plugin.json"), "noManifest")
	break1("no shader", remove("shaders/grain.glsl"), "noFile")
	break1("empty shader", write("shaders/grain.glsl", ""), "shaderHook")
	break1("a program beside it", write("run.exe", "MZ"), "fileType")
	break1("another plugin", write("plugin.json", strings.Replace(good, "tester.pack", "other.pack", 1)), "otherId")
	if runtime.GOOS != "windows" { // needs a privilege there
		break1("a link", func(dir string) error { return os.Symlink("/etc/passwd", filepath.Join(dir, "a.txt")) }, "link")
	}
}

// The contrast is measured against the text colours the pages really have.
func TestInksMatchTokens(t *testing.T) {
	raw, err := os.ReadFile("../../frontend/src/styles/tokens.css")
	if err != nil {
		t.Fatal(err)
	}
	css := string(raw)
	at := strings.Index(css, `[data-theme="dark"] {`)
	for name, c := range map[string]struct {
		css string
		ink [2]string
	}{"light": {css[:at], lightInk}, "dark": {css[at:], darkInk}} {
		for i, want := range c.ink {
			m := regexp.MustCompile(fmt.Sprintf(`--ink-%d: (#[0-9a-f]{6});`, i+1)).FindStringSubmatch(c.css)
			if m == nil || m[1] != want {
				t.Errorf("%s --ink-%d: %v, want %s", name, i+1, m, want)
			}
		}
	}
}

func FuzzParse(f *testing.F) {
	f.Add([]byte(good))
	f.Add([]byte(`{"schema":1,"id":"a.b","version":"1","name":"x","themes":[{"id":"a","name":{"fr":"x"},"dark":{"accent":"#ffffff"}}]}`))
	f.Fuzz(func(t *testing.T, raw []byte) {
		m, err := Parse(raw)
		if err != nil {
			if err.Error() == "" {
				t.Fatal("no reason")
			}
			return
		}
		if !ValidID(m.ID) || m.Name.In("zh-CN") == "" || len(m.Shaders)+len(m.HdrPresets)+len(m.Themes) == 0 {
			t.Fatalf("passed: %+v", m)
		}
		for _, th := range m.Themes {
			for _, c := range []*Colors{th.Light, th.Dark} {
				if c != nil && c.Window != "" && !colorRe.MatchString(c.Window) {
					t.Fatalf("colour %q", c.Window)
				}
			}
		}
	})
}

func FuzzZip(f *testing.F) {
	f.Add(pack(f, goodPack()...))
	f.Add(pack(f, goodPack(entry{name: "../a.txt"})...))
	f.Fuzz(func(t *testing.T, raw []byte) {
		p, err := readZip(raw)
		if err != nil {
			return
		}
		root := t.TempDir()
		if err := p.Install(root); err != nil {
			t.Fatal(err)
		}
		// What passed as a zip passes as the folder it was unpacked to.
		if in := only(t, root); in.Err != nil {
			t.Fatal(in.Err)
		}
	})
}
