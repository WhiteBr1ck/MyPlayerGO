//go:build !windows && !darwin && !linux

package service

func freeBytes(dir string) (int64, bool) { return 0, false }

func appsUseLightTheme() bool { return true }
