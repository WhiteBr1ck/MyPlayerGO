package service

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestMetaLanguage(t *testing.T) {
	for _, c := range []struct{ ui, chosen, want string }{
		{"zh-TW", "", "zh-TW"}, {"zh-CN", "", "zh-CN"}, {"en-US", "", "zh-CN"}, {"zh-TW", "ja-JP", "ja-JP"}, {"zh-CN", "zh-HK", "zh-HK"},
	} {
		if got := metaLanguage(store.SoftwareSettings{Language: c.ui, ScrapeLanguage: c.chosen}); got != c.want {
			t.Errorf("%+v: %s", c, got)
		}
	}
}
