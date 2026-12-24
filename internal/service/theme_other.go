//go:build !windows && !darwin && !linux

package service

func systemLight() bool { return true }
