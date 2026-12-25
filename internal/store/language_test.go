package store

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

func TestFirstLanguage(t *testing.T) {
	defer func(f func() string) { systemLang = f }(systemLang)
	for sys, want := range map[string]string{i18n.ZhTW: "zh-TW", i18n.ZhCN: "zh-CN", i18n.EnUS: "zh-CN"} {
		systemLang = func() string { return sys }
		if got := DefaultState().Settings.Language; got != want {
			t.Errorf("system %s: %s, want %s", sys, got, want)
		}
		if first := DefaultState().Settings.SubLangs[0]; (first == "zh-Hant") != (want == "zh-TW") {
			t.Errorf("system %s: %s subtitles first", sys, first)
		}
	}

	// A stored language stays, and a file from before there was one is
	// Simplified Chinese as it was.
	systemLang = func() string { return i18n.ZhTW }
	for raw, want := range map[string]string{
		`{"settings":{"language":"zh-CN"}}`: "zh-CN",
		`{"settings":{"language":"en-US"}}`: "en-US",
		`{"settings":{}}`:                   "zh-CN",
	} {
		p := filepath.Join(t.TempDir(), "state.json")
		if err := os.WriteFile(p, []byte(raw), 0o600); err != nil {
			t.Fatal(err)
		}
		m := &Manager{StatePath: p, state: DefaultState(), ReadOnly: true}
		m.loadLegacy()
		if got := m.state.Settings.Language; got != want {
			t.Errorf("%s: %s, want %s", raw, got, want)
		}
	}
}
