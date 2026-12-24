//go:build linux

package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/ebitengine/purego"
	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/service"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/wlhost"
)

// prepareSystem runs before anything of GTK. It reports false when the
// system lacks something the app can't start without, having said so.
func prepareSystem() bool {
	// scripts/build-linux.sh asks a finished program what it is.
	if len(os.Args) == 2 && os.Args[1] == "--version" {
		key := "without a TMDB key"
		if scrape.BuiltinTMDBKey != "" {
			key = "with a TMDB key"
		}
		fmt.Printf("MyPlayerGO %s, %s\n", buildinfo.Version, key)
		os.Exit(0)
	}
	// Only X11 lets mpv draw into our window (internal/winx/videohost_linux.go):
	// on a Wayland desktop the app runs in XWayland. That has no HDR, so on an
	// HDR screen the app runs on Wayland itself (internal/wlhost).
	if hdrDesktop() {
		os.Setenv("GDK_BACKEND", "wayland")
		service.UseWayland()
	} else if os.Getenv("DISPLAY") != "" {
		os.Setenv("GDK_BACKEND", "x11")
	} else if os.Getenv("WAYLAND_DISPLAY") != "" {
		tellMissing(i18n.TLang(systemLang(), "linux.needX11"))
		return false
	}
	var webkit uintptr
	for _, lib := range []string{"libgtk-3.so.0", "libwebkit2gtk-4.1.so.0"} {
		h, err := purego.Dlopen(lib, purego.RTLD_NOW|purego.RTLD_GLOBAL)
		if err != nil {
			fmt.Fprintln(os.Stderr, "MyPlayerGO:", err)
			tellMissing(i18n.TLang(systemLang(), "linux.needWebKit"))
			return false
		}
		webkit = h
	}
	choosePageRenderer(webkit)
	mygo.App.WhenReady(service.SetWindowIcon)
	return true
}

// hdrDesktop reports a Wayland desktop with a screen in HDR mode and all it
// takes to show HDR there. MYPLAYERGO_HDR=0 or 1 decides instead of the screen.
func hdrDesktop() bool {
	force := os.Getenv("MYPLAYERGO_HDR")
	if force == "0" || os.Getenv("WAYLAND_DISPLAY") == "" {
		return false
	}
	screens, err := wlhost.Screens()
	if err == nil {
		err = wlhost.Usable()
	}
	if err != nil {
		if force != "" {
			fmt.Fprintln(os.Stderr, "MyPlayerGO: no HDR:", err)
		}
		return false
	}
	// Without X11 at all, better the way HDR takes than none.
	return force == "1" || os.Getenv("DISPLAY") == "" || slices.ContainsFunc(screens, wlhost.Screen.HDR)
}

// plainPages: pages are drawn on the processor alone, where nothing behind a
// frosted panel gets blurred.
var plainPages bool

// pageOptions goes with the library window's address (lib/blurPref.ts,
// noHdrOutput in lib/bridge.ts).
func pageOptions() (opts string) {
	if plainPages {
		opts = "&glass=0"
	}
	if winx.OnWayland() {
		opts += "&hdr=1"
	}
	return opts
}

// choosePageRenderer turns on WebKitGTK's accelerated renderer, which mygo
// turns off because the GPU buffers it passes on show blank windows on NVIDIA:
// passed on in memory, they don't. Without it frosted panels don't blur, and
// before 2.52 (Ubuntu 22.04, Debian 12) a transparent page is painted over what
// was there and never cleared: the player's controls stayed half visible over
// the picture. On a machine without a graphics device it is slow, so there it
// is only on for those versions.
func choosePageRenderer(webkit uintptr) {
	if v := os.Getenv("WEBKIT_DISABLE_DMABUF_RENDERER"); v != "" { // the user's choice
		plainPages = v != "0"
		return
	}
	var major, minor func() uint32
	for name, fn := range map[string]any{"webkit_get_major_version": &major, "webkit_get_minor_version": &minor} {
		p, err := purego.Dlsym(webkit, name)
		if err != nil {
			plainPages = true
			return
		}
		purego.RegisterFunc(fn, p)
	}
	gpu, _ := filepath.Glob("/dev/dri/renderD*")
	if _, err := os.Stat("/dev/dxg"); len(gpu) == 0 && err != nil && (major() > 2 || minor() >= 52) {
		plainPages = true
		return
	}
	os.Setenv("WEBKIT_DISABLE_DMABUF_RENDERER", "0")
	if os.Getenv("WEBKIT_DMABUF_RENDERER_FORCE_SHM") == "" {
		os.Setenv("WEBKIT_DMABUF_RENDERER_FORCE_SHM", "1")
	}
}

// repaintPage lays a sheet nobody sees over the page for a moment.
const repaintPage = `(() => { const d = document.createElement('div'); d.style.cssText = 'position:fixed;inset:0;z-index:99999;pointer-events:none;background:#888;opacity:.004'; document.documentElement.append(d); setTimeout(() => d.remove(), 120); })(), 1`

// repaintShown has the library's page paint again after its window appears. A
// frame drawn while the window was hidden could get lost on the way to it, and
// a page at rest draws no other. (Seen once, perhaps: a blank window right after
// an installation.)
func repaintShown(win *mygo.Window) {
	win.OnShow(func() {
		for _, after := range []time.Duration{100, 600, 2000} {
			time.AfterFunc(after*time.Millisecond, func() {
				if !win.IsDestroyed() && win.Page() != nil {
					_, _ = win.Page().Eval(repaintPage)
				}
			})
		}
	})
}

// systemLang is the language to use before the settings are read.
func systemLang() string {
	for _, k := range []string{"LC_ALL", "LC_MESSAGES", "LANG"} {
		if v := os.Getenv(k); v != "" {
			if strings.HasPrefix(v, "zh") {
				return i18n.ZhCN
			}
			return i18n.EnUS
		}
	}
	return i18n.EnUS
}

// tellMissing shows text in a window, by GTK itself or whatever dialog
// program the desktop has, and on the terminal.
func tellMissing(text string) {
	fmt.Fprintln(os.Stderr, "MyPlayerGO: "+text)
	if gtkMessage(text) {
		return
	}
	for _, c := range [][]string{
		{"zenity", "--error", "--no-markup", "--title=MyPlayerGO", "--text=" + text},
		{"kdialog", "--title", "MyPlayerGO", "--error", text},
		{"xmessage", "-center", text},
		{"notify-send", "MyPlayerGO", text},
	} {
		if p, err := exec.LookPath(c[0]); err == nil && exec.Command(p, c[1:]...).Run() == nil {
			return
		}
	}
}

func gtkMessage(text string) bool {
	gtk, err := purego.Dlopen("libgtk-3.so.0", purego.RTLD_NOW|purego.RTLD_GLOBAL)
	if err != nil {
		return false
	}
	var (
		initCheck func(argc, argv uintptr) bool
		newDialog func(parent uintptr, flags, kind, buttons int32, format string) uintptr
		setTitle  func(window uintptr, title string)
		run       func(dialog uintptr) int32
	)
	for name, fn := range map[string]any{
		"gtk_init_check": &initCheck, "gtk_message_dialog_new": &newDialog,
		"gtk_window_set_title": &setTitle, "gtk_dialog_run": &run,
	} {
		p, err := purego.Dlsym(gtk, name)
		if err != nil {
			return false
		}
		purego.RegisterFunc(fn, p)
	}
	if !initCheck(0, 0) {
		return false
	}
	d := newDialog(0, 0, 3 /* error */, 2 /* close */, strings.ReplaceAll(text, "%", "%%"))
	setTitle(d, "MyPlayerGO")
	run(d)
	return true
}
