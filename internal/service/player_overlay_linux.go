//go:build linux

package service

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"sync/atomic"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// On X11 the controls over the picture are a window of their own. On Wayland
// (HDR, winx.UseWayland) the picture lies under the player's page, as on macOS.
var (
	playerPageURL      = "/?mode=player"
	playerNeedsOverlay = true
	playerNeedsCurtain = true
	playerTransparent  = false
)

// playerHidden: the player window shows once it has its frame.
const playerHidden = true

// UseWayland is called at the start when the app runs on Wayland itself.
func UseWayland() {
	winx.UseWayland()
	playerPageURL = "/?mode=player&unified=1"
	playerNeedsOverlay, playerNeedsCurtain, playerTransparent = false, false, true
}

// beforeOverlayShows: a card opens in the overlay window while the keyboard stays with
// the player page, which closes it by the same key and handles all others.
// Window managers would give it to a window that appears.
func beforeOverlayShows(w *mygo.Window) {
	mygo.RunOnMain(func() { winx.ShowWithoutFocus(w.NativeHandle()) })
}

// libraryWindowMade rounds the library window and gives its page the mouse's
// side buttons as they are let go: that goes back (lib/back.ts), or is
// recorded as a shortcut (ShortcutSettings.tsx).
func libraryWindowMade(w *mygo.Window) {
	roundWindow(w, "main", LibraryTitleBar)
	sideButtons(w, false)
}

// overlayMade gives the player's overlay the mouse's side buttons.
func overlayMade(w *mygo.Window) { sideButtons(w, true) }

// sideButtons tells a page of the mouse's side buttons, as they go down or as
// they are let go.
func sideButtons(w *mygo.Window, down bool) {
	event := map[bool]string{true: "mousedown", false: "mouseup"}[down]
	mygo.RunOnMain(func() {
		winx.OnSideButtons(w.NativeHandle(), func(button int, isDown bool) {
			if isDown != down {
				return
			}
			go func() {
				if !w.IsDestroyed() && w.Page() != nil {
					_, _ = w.Page().Eval(fmt.Sprintf("([...document.querySelectorAll(':hover')].pop() ?? document.body).dispatchEvent(new MouseEvent('%s', { button: %d, bubbles: true, cancelable: true })), 1", event, button))
				}
			}()
		})
	})
}

// LibraryTitleBar is the height of the library's bar of title buttons: down to
// the end of the page's own top bar, which begins 7 px under the window's edge.
const LibraryTitleBar = 65

// roundWindow gives a window of ours round corners and a shadow, before it
// shows.
func roundWindow(w *mygo.Window, window string, titleBarHeight int32) {
	titleButtonsOnce.Do(setWindowCSS)
	var room atomic.Value
	tell := func() {
		if js, _ := room.Load().(string); js != "" && !w.IsDestroyed() && w.Page() != nil {
			_, _ = w.Page().Eval(js)
		}
	}
	restored := hadState(WindowKey(window))
	mygo.RunOnMain(func() {
		winx.RoundWindow(w.NativeHandle(), window, restored, window != "player" || !playerTransparent)
		winx.OwnTitleButtons(w.NativeHandle(), titleBarHeight, func(start, end int32) {
			// As mygo tells the page of its own, which are none here.
			room.Store(fmt.Sprintf("for (const [k, v] of [['left', %d], ['right', %d]]) document.documentElement.style.setProperty('--mygo-titlebar-inset-' + k, v + 'px', 'important'); 1", start, end))
			go tell()
		})
	})
	w.Page().OnDOMReady(func() { go tell() })
	if window == "player" {
		sideButtons(w, true)
	}
}

// WindowKey is the StateKey of a window. On Wayland it has its own: a place is
// not known there, and the size is without the shadow.
func WindowKey(name string) string {
	if winx.OnWayland() {
		return name + "-wayland"
	}
	return name
}

var windowStates struct {
	sync.Mutex
	known map[string]bool
}

// hadState reports whether mygo had a place saved for a window
// (WindowOptions.StateKey), which it then has for the next one too.
func hadState(key string) bool {
	s := &windowStates
	s.Lock()
	defer s.Unlock()
	if s.known == nil {
		s.known = map[string]bool{}
		if dir, err := mygo.App.Path(mygo.PathUserData); err == nil {
			var saved map[string]json.RawMessage
			if b, err := os.ReadFile(filepath.Join(dir, "window-state.json")); err == nil && json.Unmarshal(b, &saved) == nil {
				for k := range saved {
					s.known[k] = true
				}
			}
		}
	}
	had := s.known[key]
	s.known[key] = true
	return had
}

// pageBounds is where a window's page is on the screen: mygo doesn't know of
// the shadow around it.
func pageBounds(w *mygo.Window) mygo.Rectangle {
	return bounds(w, winx.PageBounds, w.ContentBounds)
}

func bounds(w *mygo.Window, of func(uintptr) ([4]int32, bool), or func() mygo.Rectangle) mygo.Rectangle {
	var r [4]int32
	ok := false
	mygo.RunOnMain(func() { r, ok = of(w.NativeHandle()) })
	if !ok {
		return or()
	}
	return mygo.Rectangle{X: int(r[0]), Y: int(r[1]), Width: int(r[2]), Height: int(r[3])}
}

// fullScreenBounds is where the controls go over the full-screen player. GTK
// tells of full screen before the window has its size and lost its shadow.
func fullScreenBounds(w *mygo.Window) mygo.Rectangle {
	return bounds(w, winx.MonitorBounds, w.Bounds)
}

func setWindowCSS() { _ = mygo.Theme.SetGTKCSS(winx.TitleButtonsCSS + winx.WindowCSS) }

var titleButtonsOnce sync.Once

// windowButtonsTheme: mygo leaves the title buttons in the desktop's theme on
// Linux, and a light one's are lost on a dark bar.
func windowButtonsTheme(w *mygo.Window, t mygo.ThemeSource) {
	titleButtonsOnce.Do(setWindowCSS)
	tone := map[mygo.ThemeSource]string{mygo.ThemeDark: "dark", mygo.ThemeLight: "light"}[t]
	mygo.RunOnMain(func() { winx.TitleButtons(w.NativeHandle(), tone) })
}

// captionTheme draws the library's title buttons for the app's theme, or for a
// film's dark page.
func captionTheme(w *mygo.Window, app mygo.ThemeSource, film bool) {
	windowButtonsTheme(w, app)
	mygo.RunOnMain(func() { winx.FilmButtons(w.NativeHandle(), film) })
}
