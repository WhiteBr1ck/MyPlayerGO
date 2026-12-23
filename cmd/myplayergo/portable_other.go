//go:build !windows

package main

import "github.com/WhiteBr1ck/MyPlayerGO/internal/store"

func preparePortable(store.Layout) bool { return true }

func haveWebView() bool { return true }
