//go:build linux

package service

import (
	"os/exec"
	"strings"
	"sync"
)

// installedFamilies are fontconfig's font families, in lower case.
var installedFamilies = sync.OnceValue(func() map[string]bool {
	out, _ := exec.Command("fc-list", ":", "family").Output()
	m := map[string]bool{}
	for _, line := range strings.Split(string(out), "\n") {
		for _, f := range strings.Split(line, ",") {
			if f = strings.ToLower(strings.TrimSpace(strings.ReplaceAll(f, `\`, ""))); f != "" {
				m[f] = true
			}
		}
	}
	return m
})

func systemSubtitleFonts(en bool) []SubtitleFont {
	have := installedFamilies()
	var out []SubtitleFont
	for _, f := range [][2]string{
		{"Noto Sans CJK SC", "Noto Sans CJK SC"},
		{"Noto Sans SC", "Noto Sans SC"},
		{"Source Han Sans SC", "思源黑体"},
		{"Source Han Sans CN", "思源黑体 CN"},
		{"Noto Serif CJK SC", "Noto Serif CJK SC"},
		{"Source Han Serif SC", "思源宋体"},
		{"Source Han Serif CN", "思源宋体 CN"},
		{"WenQuanYi Micro Hei", "文泉驿微米黑"},
		{"WenQuanYi Zen Hei", "文泉驿正黑"},
		{"LXGW WenKai", "霞鹜文楷"},
		{"AR PL UMing CN", "文鼎明体"},
		{"AR PL UKai CN", "文鼎楷体"},
		{"Microsoft YaHei", "微软雅黑"},
		{"Noto Sans CJK TC", "Noto Sans CJK TC"},
		{"Noto Sans CJK JP", "Noto Sans CJK JP"},
		{"Noto Sans", "Noto Sans"},
		{"DejaVu Sans", "DejaVu Sans"},
		{"Liberation Sans", "Liberation Sans"},
		{"Ubuntu", "Ubuntu"},
	} {
		if !have[strings.ToLower(f[0])] {
			continue
		}
		label := f[1]
		if en {
			label = f[0]
		}
		out = append(out, SubtitleFont{Family: f[0], Label: label})
	}
	return out
}
