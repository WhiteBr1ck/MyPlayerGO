package plugin

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const samplesDir = "../../docs/plugins/samples"

// The samples developers start from are plugins this build takes: packed
// both ways docs/plugins.md shows (the folder's content, or the folder).
func TestSamples(t *testing.T) {
	dirs, err := os.ReadDir(samplesDir)
	if err != nil {
		t.Fatal(err)
	}
	parts := map[string]bool{}
	for _, d := range dirs {
		var flat, folder []entry
		root := filepath.Join(samplesDir, d.Name())
		err := filepath.WalkDir(root, func(p string, e os.DirEntry, err error) error {
			if err != nil || e.IsDir() {
				return err
			}
			raw, err := os.ReadFile(p)
			rel, _ := filepath.Rel(root, p)
			rel = filepath.ToSlash(rel)
			flat = append(flat, entry{name: rel, data: string(raw)})
			folder = append(folder, entry{name: d.Name() + "/" + rel, data: string(raw)})
			return err
		})
		if err != nil {
			t.Fatal(err)
		}
		for _, es := range [][]entry{flat, folder} {
			p, err := readZip(pack(t, es...))
			if err != nil {
				t.Errorf("%s: %v", d.Name(), err)
				break
			}
			m := p.Manifest
			if m.ID != "example."+d.Name() || m.License != "MIT" || m.Name["zh-CN"] == "" || m.Name["zh-TW"] == "" || m.Name["en-US"] == "" {
				t.Errorf("%s: %+v", d.Name(), m)
			}
			parts["shaders"] = parts["shaders"] || len(m.Shaders) > 0
			parts["presets"] = parts["presets"] || len(m.HdrPresets) > 0
			parts["themes"] = parts["themes"] || len(m.Themes) > 0 && !m.Themes[0].Light.empty() && !m.Themes[0].Dark.empty()
		}
	}
	if len(dirs) != 3 || len(parts) != 3 || !parts["shaders"] || !parts["presets"] || !parts["themes"] {
		t.Errorf("the samples show %v", parts)
	}
}

// The documentation names every value there is to choose from.
func TestDocsListChoices(t *testing.T) {
	for _, f := range []string{"plugins.md", "plugins.en.md"} {
		raw, err := os.ReadFile("../../docs/" + f)
		if err != nil {
			t.Fatal(err)
		}
		for _, v := range append(append(append([]string{}, Curves...), Gamuts...), fors...) {
			if !strings.Contains(string(raw), "`"+v+"`") {
				t.Errorf("%s doesn't mention %s", f, v)
			}
		}
	}
}
