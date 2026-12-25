package i18n

import (
	"errors"
	"regexp"
	"slices"
	"testing"
)

func TestCatalogParity(t *testing.T) {
	for lang, cat := range catalogs {
		for k := range zhCN {
			if _, ok := cat[k]; !ok {
				t.Errorf("catalog %q missing key %q", lang, k)
			}
		}
		for k := range cat {
			if _, ok := zhCN[k]; !ok {
				t.Errorf("catalog %q has extra unknown key %q", lang, k)
			}
		}
	}
}

var verb = regexp.MustCompile(`%[-+# 0-9.]*[a-zA-Z%]`)

func TestCatalogVerbs(t *testing.T) {
	for lang, cat := range catalogs {
		for k, text := range cat {
			if got, want := verb.FindAllString(text, -1), verb.FindAllString(zhCN[k], -1); !slices.Equal(got, want) {
				t.Errorf("%s %s: verbs %v, want %v", lang, k, got, want)
			}
		}
	}
}

func TestSystemLang(t *testing.T) {
	for tag, want := range map[string]string{
		"zh-TW": ZhTW, "zh-HK": ZhTW, "zh-MO": ZhTW, "zh-Hant": ZhTW, "zh-Hant-TW": ZhTW, "zh_TW.UTF-8": ZhTW, "zh_HK.utf8@x": ZhTW,
		"zh-CN": ZhCN, "zh": ZhCN, "zh-SG": ZhCN, "zh-Hans-HK": ZhCN, "zh_CN.UTF-8": ZhCN,
		"en-US": EnUS, "ja-JP": EnUS, "C": EnUS, "": EnUS,
	} {
		if got := langOf(tag); got != want {
			t.Errorf("%q: %s, want %s", tag, got, want)
		}
	}
	t.Logf("this computer: %q, %s", systemTag(), SystemLang())
}

func TestTranslateAndSwitch(t *testing.T) {
	defer SetLang(ZhCN)

	SetLang(ZhCN)
	if got := T("tray.quit"); got != "退出" {
		t.Fatalf("zh-CN tray.quit = %q", got)
	}
	SetLang(ZhTW)
	if got := T("tray.quit"); got != "結束" {
		t.Fatalf("zh-TW tray.quit = %q", got)
	}
	SetLang(EnUS)
	if got := T("tray.quit"); got != "Quit" {
		t.Fatalf("en-US tray.quit = %q", got)
	}
	if got := T("mi.unit.hrMin", 2, 35); got != "2 hr 35 min" {
		t.Fatalf("en-US hrMin = %q", got)
	}
	if got := TLang(ZhCN, "mi.unit.hrMin", 2, 35); got != "2 小时 35 分钟" {
		t.Fatalf("zh-CN hrMin = %q", got)
	}

	// Sentinel error reflects active language while preserving errors.Is.
	const sentinel = Error("scrape.err.noKey")
	if !errors.Is(sentinel, Error("scrape.err.noKey")) {
		t.Fatal("errors.Is failed for i18n.Error")
	}
	if sentinel.Error() != "Add your TMDB API Key in Settings first" {
		t.Fatalf("en-US sentinel = %q", sentinel.Error())
	}
	SetLang(ZhCN)
	if sentinel.Error() != "请先在设置里填写 TMDB API Key" {
		t.Fatalf("zh-CN sentinel = %q", sentinel.Error())
	}
}
