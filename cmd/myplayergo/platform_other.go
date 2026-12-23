//go:build !linux

package main

func prepareSystem() bool { return true }

func pageOptions() string { return "" }
