//go:build !linux

package main

import "github.com/egoist/mygo"

func prepareSystem() bool { return true }

func pageOptions() string { return "" }

func repaintShown(*mygo.Window) {}
