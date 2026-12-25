//go:build linux

package store

import "github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"

func defaultFallbackFont() string {
	if firstLanguage() == i18n.ZhTW {
		return "Noto Sans CJK TC"
	}
	return "Noto Sans CJK SC"
}

func defaultHwdecMode() string { return "auto" }

// normalizeFallbackFont: the default of Windows and of macOS (data that
// came from there) is not on Linux; fontconfig would pick any font.
func normalizeFallbackFont(f string) string {
	switch f {
	case "", "Microsoft YaHei", "PingFang SC":
		return defaultFallbackFont()
	case "Microsoft JhengHei", "PingFang TC":
		return "Noto Sans CJK TC"
	}
	return f
}

func normalizeHwdecMode(m string) string {
	switch m {
	case "", "d3d11va", "videotoolbox":
		return defaultHwdecMode()
	}
	return m
}
