//go:build !darwin && !linux

package store

import "github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"

func defaultFallbackFont() string {
	if firstLanguage() == i18n.ZhTW {
		return "Microsoft JhengHei"
	}
	return "Microsoft YaHei"
}

func defaultHwdecMode() string { return "d3d11va" }

func normalizeFallbackFont(f string) string {
	if f == "" {
		return defaultFallbackFont()
	}
	return f
}

func normalizeHwdecMode(m string) string { return m }
