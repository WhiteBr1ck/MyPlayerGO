package main

import (
	"os"
	"path/filepath"
	"strings"

	"github.com/egoist/mygo"
	"golang.org/x/sys/windows"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// preparePortable readies the portable package (a release build that no
// installer set up). Beside its data\ it keeps what Windows would otherwise
// have it leave in the user's profile: the pages' WebView2 profile, the
// window's place and the update notes go to cache\. It reports false, after
// saying why, when the app cannot run from where it is.
func preparePortable(l store.Layout) bool {
	if !buildinfo.IsRelease() || !l.Portable() {
		return true
	}
	// Started inside the zip, Explorer unpacks the exe alone.
	if _, err := os.Stat(filepath.Join(l.Root, "runtime")); err != nil {
		startMessage("svc.portable.unpack")
		return false
	}
	if !canWrite(l.DataDir) {
		startMessage("svc.portable.noWrite")
		return false
	}
	cache := l.CacheDir()
	if !canWrite(cache) {
		return true // the data is elsewhere: the user's profile will do
	}
	mygo.App.SetPath(mygo.PathUserData, cache)
	// WebView2 does not run from a profile on a network drive.
	if os.Getenv("WEBVIEW2_USER_DATA_FOLDER") == "" && onLocalDrive(cache) {
		os.Setenv("WEBVIEW2_USER_DATA_FOLDER", filepath.Join(cache, "WebView2"))
	}
	return true
}

// haveWebView reports whether the pages can be shown at all, and says what is
// missing when they can't: without WebView2 no window would ever open.
func haveWebView() bool {
	if mygo.WebViewAvailable() {
		return true
	}
	startMessage("svc.noWebView2")
	return false
}

func canWrite(dir string) bool {
	if os.MkdirAll(dir, 0o755) != nil {
		return false
	}
	f, err := os.CreateTemp(dir, ".mpg-write-*")
	if err != nil {
		return false
	}
	f.Close()
	_ = os.Remove(f.Name())
	return true
}

func onLocalDrive(dir string) bool {
	vol := filepath.VolumeName(dir)
	if len(vol) != 2 { // \\server\share
		return false
	}
	p, err := windows.UTF16PtrFromString(vol + `\`)
	return err == nil && windows.GetDriveType(p) != windows.DRIVE_REMOTE
}

// startMessage shows a message in Windows' language: the settings are
// not read yet.
func startMessage(key string) {
	lang := i18n.EnUS
	if l, err := windows.GetUserPreferredUILanguages(windows.MUI_LANGUAGE_NAME); err == nil && len(l) > 0 && strings.HasPrefix(strings.ToLower(l[0]), "zh") {
		lang = i18n.ZhCN
	}
	text, _ := windows.UTF16PtrFromString(i18n.TLang(lang, key))
	title, _ := windows.UTF16PtrFromString("MyPlayerGO")
	_, _ = windows.MessageBox(0, text, title, windows.MB_OK|windows.MB_ICONINFORMATION|windows.MB_SETFOREGROUND)
}
