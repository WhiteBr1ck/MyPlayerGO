package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"github.com/egoist/mygo"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

// webViewMin is the oldest WebView2 whose engine reads the pages' styles
// (cascade layers and color-mix, Chromium 111). An older one shows them bare,
// one control below the other. It updates by itself unless that was turned off.
const webViewMin = 111

const webViewPage = "https://developer.microsoft.com/microsoft-edge/webview2/"

// haveWebView reports whether the pages can be shown, and says what is
// missing when they can't: without WebView2 no window would ever open.
func haveWebView() bool {
	if !mygo.WebViewAvailable() {
		startMessage("svc.noWebView2")
		return false
	}
	v := webViewMajor()
	if v == 0 || v >= webViewMin {
		return true
	}
	lang := startLang()
	text, _ := windows.UTF16PtrFromString(i18n.TLang(lang, "svc.oldWebView2", v))
	title, _ := windows.UTF16PtrFromString("MyPlayerGO")
	if r, _ := windows.MessageBox(0, text, title, windows.MB_OKCANCEL|windows.MB_ICONINFORMATION|windows.MB_SETFOREGROUND); r == idOK {
		page, _ := windows.UTF16PtrFromString(webViewPage)
		_ = windows.ShellExecute(0, nil, page, nil, nil, windows.SW_SHOWNORMAL)
	}
	return false
}

const idOK = 1

// webViewMajor is the main version of the runtime the windows get, 0 when it
// can't be told. It looks where mygo (and WebView2Loader.dll) does: the first
// channel with a runtime, the newer of the machine's and the user's.
func webViewMajor() int {
	if dir := os.Getenv("WEBVIEW2_BROWSER_EXECUTABLE_FOLDER"); dir != "" {
		return 0
	}
	for _, channel := range []string{"{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}", "{2CD8A007-E189-409D-A2C8-9AF4EF3C72AA}", "{0D50BFEC-CD6A-4F9A-964C-C7416E3ACB10}", "{65C35B14-6C1D-4122-AC46-7148CC9D6497}"} {
		best := 0
		for _, root := range []registry.Key{registry.LOCAL_MACHINE, registry.CURRENT_USER} {
			k, err := registry.OpenKey(root, `SOFTWARE\Microsoft\EdgeUpdate\ClientState\`+channel, registry.QUERY_VALUE|registry.WOW64_32KEY)
			if err != nil {
				continue
			}
			dir, _, _ := k.GetStringValue("EBWebView")
			k.Close()
			if _, err := os.Stat(filepath.Join(dir, "msedgewebview2.exe")); dir != "" && err == nil {
				best = max(best, majorOf(dir))
			}
		}
		if best > 0 {
			return best
		}
	}
	return 0
}

// majorOf reads "…\Application\131.0.2903.70".
func majorOf(dir string) int {
	head, _, ok := strings.Cut(filepath.Base(filepath.Clean(dir)), ".")
	n, err := strconv.Atoi(head)
	if !ok || err != nil {
		return 0
	}
	return n
}
