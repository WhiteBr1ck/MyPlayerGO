//go:build !windows && !darwin && !linux

package service

func systemSubtitleFonts(bool) []SubtitleFont { return nil }
