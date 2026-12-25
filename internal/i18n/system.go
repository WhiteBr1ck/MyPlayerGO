package i18n

import (
	"slices"
	"strings"
	"sync"
)

// SystemLang is the language closest to the system's: one of the two
// Chinese ones, English for any other or when it can't be told.
var SystemLang = sync.OnceValue(func() string { return langOf(systemTag()) })

// langOf reads a system's language tag: "zh-Hant-TW", "zh_HK.UTF-8", "en-US".
func langOf(tag string) string {
	tag, _, _ = strings.Cut(strings.ToLower(strings.ReplaceAll(tag, "_", "-")), ".")
	tag, _, _ = strings.Cut(tag, "@")
	parts := strings.Split(tag, "-")
	has := func(w ...string) bool {
		return slices.ContainsFunc(parts[1:], func(p string) bool { return slices.Contains(w, p) })
	}
	switch {
	case parts[0] != "zh":
		return EnUS
	case has("hans"):
		return ZhCN
	case has("hant", "tw", "hk", "mo"):
		return ZhTW
	}
	return ZhCN
}
