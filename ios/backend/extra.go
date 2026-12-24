package main

import (
	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// extra are calls of the iOS app that the desktop has no need of.
var extra = map[string]any{
	"HostPick":          HostPick,
	"HostSetLight":      HostSetLight,
	"HostSetProxy":      HostSetProxy,
	"HostSetTimeZone":   HostSetTimeZone,
	"HostSetDiskCache":  HostSetDiskCache,
	"HostDiskCacheSize": HostDiskCacheSize,
	"HostClearCache":    HostClearCache,
	"HostTerminate":     HostTerminate,
}

// HostPick answers the next file dialog of a service: pick the file first,
// then call the method that asks for it.
func HostPick(paths []string) { mygo.Pick(paths...) }

// HostSetLight tells the services which appearance iOS shows.
func HostSetLight(light bool) {
	if winx.Light.Swap(light) != light {
		api.NotifyThemeUpdated()
	}
}

// HostSetProxy sets the HTTP proxy ("" none).
func HostSetProxy(proxy string) { setProxy(proxy) }

// HostSetTimeZone follows a phone that travels.
func HostSetTimeZone(name string) { setTimeZone(name) }

// HostSetDiskCache sets how much of the films watched is kept (MB, 0 off).
func HostSetDiskCache(mb int64) { vfs.SetHostDiskCache(diskCacheDir(), mb<<20) }

// HostDiskCacheSize is how much is kept now, in bytes.
func HostDiskCacheSize() int64 { return vfs.HostDiskCacheSize(diskCacheDir()) }

func HostClearCache() { vfs.ClearHostDiskCache(diskCacheDir()) }

// HostTerminate runs what the desktop app does as it quits.
func HostTerminate() { mygo.App.WillTerminate() }
