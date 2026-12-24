//go:build linux

package winx

import (
	"errors"
	"math"
	"sync"

	"github.com/ebitengine/purego"
	"github.com/jezek/xgb"
	"github.com/jezek/xgb/shape"
	"github.com/jezek/xgb/xproto"
)

// VideoHost is the place of mpv's picture in the player window. On an HDR
// screen that is a Wayland surface (videohost_wayland_linux.go), everywhere else
// an X11 window.
type VideoHost struct{ surface }

type surface interface {
	// HWND names the surface for mpv's start (--wid).
	HWND() uintptr
	Size() (int32, int32)
	Show()
	Hide()
	// Hold hides the picture until Release, without changing whether it is
	// meant to be shown.
	Hold()
	Release()
	// SetInsets places the surface inside the parent, leaving the given room.
	SetInsets(in Insets)
	Destroy()
}

// NewVideoHost creates the surface inside the GtkWindow parent. UI thread.
func NewVideoHost(parent uintptr) (*VideoHost, error) {
	if onWayland {
		w, err := newWaylandHost(parent)
		if err != nil {
			return nil, err
		}
		return &VideoHost{w}, nil
	}
	x, err := newX11Host(parent)
	if err != nil {
		return nil, err
	}
	return &VideoHost{x}, nil
}

// The player window is otherwise an X11 window (main sets GDK_BACKEND=x11,
// XWayland on a Wayland desktop): only there can another process, mpv, draw
// into a window of ours, and only there do windows have positions, which the
// overlay over the picture needs.
//
// The surface is made over a connection of its own, spoken in Go. Its calls
// come from any goroutine, never wait for GTK's thread, and a window that is
// already gone gives an error, where Xlib would end the process.

// gdkCalls are the few GTK functions needed; the libraries are already in
// the process.
var gdkCalls struct {
	once        sync.Once
	err         error
	window      func(widget uintptr) uintptr
	realize     func(widget uintptr)
	xid         func(gdkWindow uintptr) uintptr
	scale       func(widget uintptr) int32
	moveDrag    func(window uintptr, button, x, y int32, time uint32)
	style       func(widget uintptr) uintptr
	connect     func(object uintptr, signal string, fn, data, destroy uintptr, flags int32) uint64
	pressNew    func(widget uintptr) uintptr
	pressButton func(gesture uintptr, button uint32)
	sideDown    uintptr
	sideUp      uintptr
	phase       func(controller uintptr, phase int32)
	focusMap    func(window uintptr, on bool)
	addClass    func(style uintptr, class string)
	dropClass   func(style uintptr, class string)
	isX11Type   func() uintptr
	display     func() uintptr
	isA         func(instance, typ uintptr) bool
}

func loadGDK() error {
	g := &gdkCalls
	g.once.Do(func() {
		gtk, err := purego.Dlopen("libgtk-3.so.0", purego.RTLD_NOW|purego.RTLD_GLOBAL)
		if err != nil {
			g.err = err
			return
		}
		gdk, err := purego.Dlopen("libgdk-3.so.0", purego.RTLD_NOW|purego.RTLD_GLOBAL)
		if err != nil {
			g.err = err
			return
		}
		for _, f := range []struct {
			lib  uintptr
			fn   any
			name string
		}{
			{gtk, &g.window, "gtk_widget_get_window"},
			{gtk, &g.realize, "gtk_widget_realize"},
			{gtk, &g.scale, "gtk_widget_get_scale_factor"},
			{gtk, &g.moveDrag, "gtk_window_begin_move_drag"},
			{gtk, &g.style, "gtk_widget_get_style_context"},
			{gtk, &g.focusMap, "gtk_window_set_focus_on_map"},
			{gtk, &g.addClass, "gtk_style_context_add_class"},
			{gtk, &g.dropClass, "gtk_style_context_remove_class"},
			{gdk, &g.xid, "gdk_x11_window_get_xid"},
			{gdk, &g.isX11Type, "gdk_x11_display_get_type"},
			{gdk, &g.display, "gdk_display_get_default"},
			{gdk, &g.connect, "g_signal_connect_data"},
			{gtk, &g.pressNew, "gtk_gesture_multi_press_new"},
			{gtk, &g.pressButton, "gtk_gesture_single_set_button"},
			{gtk, &g.phase, "gtk_event_controller_set_propagation_phase"},
			{gdk, &g.isA, "g_type_check_instance_is_a"},
		} {
			p, err := purego.Dlsym(f.lib, f.name)
			if err != nil {
				g.err = err
				return
			}
			purego.RegisterFunc(f.fn, p)
		}
	})
	return g.err
}

// xwindow is the X11 window of a GtkWindow. UI thread only.
func xwindow(gtkWindow uintptr) (xproto.Window, error) {
	if gtkWindow == 0 {
		return 0, errors.New("winx: no parent window")
	}
	if err := loadGDK(); err != nil {
		return 0, err
	}
	g := &gdkCalls
	if !g.isA(g.display(), g.isX11Type()) {
		return 0, errors.New("winx: the player needs X11 (or XWayland)")
	}
	w := g.window(gtkWindow)
	if w == 0 {
		g.realize(gtkWindow)
		w = g.window(gtkWindow)
	}
	if w == 0 {
		return 0, errors.New("winx: the player window has no X11 window")
	}
	return xproto.Window(g.xid(w)), nil
}

// TitleButtonsCSS draws the title buttons of windows marked by TitleButtons for
// a dark or a light title bar, whatever the desktop's theme.
//
// Their places are the page's: circles of 34 px in steps of 41, as its round
// buttons, the outermost as far from the top as from the side: 36 px in the
// library, on the line of its top bar, and 25 in the player. GTK's bar would
// also keep room for a title it doesn't have. (MainApp's Header, PlayerChrome.)
const TitleButtonsCSS = `
window.mpg-round headerbar.mygo-window-controls { padding: 0; }
window.mpg-round headerbar.mygo-window-controls .title { padding: 0; margin: 0; font-size: 0; }
window.mpg-round headerbar.mygo-window-controls button { min-width: 34px; min-height: 34px; padding: 0; margin: 0 4px 0 3px; border-width: 0; border-radius: 17px; }
window.mpg-main headerbar.mygo-window-controls { padding-top: 7px; }
window.mpg-main headerbar.mygo-window-controls.left { padding-left: 16px; }
window.mpg-main headerbar.mygo-window-controls.right { padding-right: 15px; }
window.mpg-player headerbar.mygo-window-controls.left { padding-left: 5px; }
window.mpg-player headerbar.mygo-window-controls.right { padding-right: 4px; }
window.mpg-light headerbar.mygo-window-controls button { color: #1c1c1e; background: none; border-color: transparent; box-shadow: none; text-shadow: none; -gtk-icon-shadow: none; }
window.mpg-light headerbar.mygo-window-controls button:hover { background: rgba(0,0,0,.08); }
window.mpg-light headerbar.mygo-window-controls button:active { background: rgba(0,0,0,.14); }
window.mpg-light headerbar.mygo-window-controls button:backdrop { color: rgba(0,0,0,.5); }
window.mpg-dark headerbar.mygo-window-controls button { color: #fff; background: none; border-color: transparent; box-shadow: none; text-shadow: none; -gtk-icon-shadow: none; }
window.mpg-dark headerbar.mygo-window-controls button:hover { background: rgba(255,255,255,.14); }
window.mpg-dark headerbar.mygo-window-controls button:active { background: rgba(255,255,255,.22); }
window.mpg-dark headerbar.mygo-window-controls button:backdrop { color: rgba(255,255,255,.6); }
window.mpg-film headerbar.mygo-window-controls.right button { color: #fff; background: none; border-color: transparent; box-shadow: none; text-shadow: none; -gtk-icon-shadow: none; }
window.mpg-film headerbar.mygo-window-controls.right button:hover { background: rgba(255,255,255,.14); }
window.mpg-film headerbar.mygo-window-controls.right button:active { background: rgba(255,255,255,.22); }
window.mpg-film headerbar.mygo-window-controls.right button:backdrop { color: rgba(255,255,255,.6); }`

// TitleButtons marks a GtkWindow for TitleButtonsCSS: tone is "dark", "light",
// or "" for the desktop's own look. UI thread only.
func TitleButtons(gtkWindow uintptr, tone string) {
	if gtkWindow == 0 || loadGDK() != nil {
		return
	}
	s := gdkCalls.style(gtkWindow)
	for _, t := range []string{"dark", "light"} {
		if t == tone {
			gdkCalls.addClass(s, "mpg-"+t)
		} else {
			gdkCalls.dropClass(s, "mpg-"+t)
		}
	}
}

// FilmButtons draws the title buttons over the library's canvas for a film's
// dark page. Those on the left lie on the sidebar, which stays as it is. UI
// thread only.
func FilmButtons(gtkWindow uintptr, on bool) {
	if gtkWindow == 0 || loadGDK() != nil {
		return
	}
	set := gdkCalls.dropClass
	if on {
		set = gdkCalls.addClass
	}
	set(gdkCalls.style(gtkWindow), "mpg-film")
}

// ShowWithoutFocus keeps window managers from giving a GtkWindow the keyboard
// the next time it appears. GTK only says so to them as the setting changes,
// and takes it back when the window is given the focus. UI thread only.
func ShowWithoutFocus(gtkWindow uintptr) {
	if gtkWindow != 0 && loadGDK() == nil {
		gdkCalls.focusMap(gtkWindow, true)
		gdkCalls.focusMap(gtkWindow, false)
	}
}

// sideButtons are the gestures of OnSideButtons, by GtkGesture. UI thread only.
var sideButtons = map[uintptr]func(down bool){}

// OnSideButtons calls back as the mouse's back (3) or forward (4) button, as
// pages count them, goes down and up over a GtkWindow: WebKitGTK keeps those
// from its pages. UI thread only.
func OnSideButtons(gtkWindow uintptr, on func(button int, down bool)) {
	if gtkWindow == 0 || loadGDK() != nil {
		return
	}
	g := &gdkCalls
	if g.sideDown == 0 {
		call := func(down bool) uintptr {
			return purego.NewCallback(func(gesture, sequence, data uintptr) uintptr {
				if f := sideButtons[gesture]; f != nil {
					f(down)
				}
				return 0
			})
		}
		g.sideDown, g.sideUp = call(true), call(false)
	}
	for _, button := range []int{3, 4} {
		press := g.pressNew(gtkWindow)
		g.pressButton(press, uint32(button+5)) // X's 8 and 9
		g.phase(press, 1)                      // GTK_PHASE_CAPTURE: before the web view
		sideButtons[press] = func(down bool) { on(button, down) }
		g.connect(press, "begin", g.sideDown, 0, 0, 0)
		g.connect(press, "end", g.sideUp, 0, 0, 0)
	}
}

// StartWindowDrag hands a pressed left button to the window manager's move,
// so dragging the picture moves the windowed player. UI thread only. A button
// released meanwhile (the request comes from the page) starts nothing.
func StartWindowDrag(hwnd uintptr) {
	if onWayland {
		startWaylandDrag(hwnd)
		return
	}
	xid, err := xwindow(hwnd)
	if err != nil {
		return
	}
	c, err := DialX()
	if err != nil {
		return
	}
	defer c.Close()
	p, err := xproto.QueryPointer(c, xid).Reply()
	if err != nil || p.Mask&xproto.ButtonMask1 == 0 {
		return
	}
	scale := max(gdkCalls.scale(hwnd), 1)
	gdkCalls.moveDrag(hwnd, 1, int32(p.RootX)/scale, int32(p.RootY)/scale, 0)
}

// x11Host is a black child window of the player window that mpv draws into
// (--wid). Its input shape is empty, so the mouse goes to the player page
// under it, as with the disabled child window on Windows.
type x11Host struct {
	mu     sync.Mutex
	conn   *xgb.Conn
	gtk    uintptr
	win    xproto.Window
	parent xproto.Window
	// scale is the window's whole-number scale factor: insets are in the
	// page's pixels, X11 in the screen's.
	scale   float64
	insets  Insets
	visible bool
	// held hides the surface for a moment whatever visible says.
	held   bool
	mapped bool
	w, h   int32
}

func newX11Host(parent uintptr) (*x11Host, error) {
	pw, err := xwindow(parent)
	if err != nil {
		return nil, err
	}
	conn, err := DialX()
	if err != nil {
		return nil, err
	}
	ok := false
	defer func() {
		if !ok {
			conn.Close()
		}
	}()
	if err := shape.Init(conn); err != nil {
		return nil, err
	}
	id, err := xproto.NewWindowId(conn)
	if err != nil {
		return nil, err
	}
	// The screen's own visual, whatever the parent's (a transparent one):
	// its colour map and border must then be given.
	scr := xproto.Setup(conn).DefaultScreen(conn)
	err = xproto.CreateWindowChecked(conn, scr.RootDepth, id, pw, 0, 0, 1, 1, 0,
		xproto.WindowClassInputOutput, scr.RootVisual,
		xproto.CwBackPixel|xproto.CwBorderPixel|xproto.CwColormap,
		[]uint32{scr.BlackPixel, 0, uint32(scr.DefaultColormap)}).Check()
	if err != nil {
		return nil, err
	}
	if err := shape.RectanglesChecked(conn, shape.SoSet, shape.SkInput, xproto.ClipOrderingUnsorted, id, 0, 0, nil).Check(); err != nil {
		return nil, err
	}
	ok = true
	// Read what the server sends (errors of a window that is gone), or its
	// queue would fill up and hold every later reply. Ends with the connection.
	go func() {
		for {
			if ev, err := conn.WaitForEvent(); ev == nil && err == nil {
				return
			}
		}
	}()
	v := &x11Host{conn: conn, gtk: parent, win: id, parent: pw, scale: float64(max(gdkCalls.scale(parent), 1))}
	onFrameChange(parent, func() {
		v.mu.Lock()
		defer v.mu.Unlock()
		v.layout()
	})
	return v, nil
}

// Size is the surface's size in pixels.
func (v *x11Host) Size() (int32, int32) {
	v.mu.Lock()
	defer v.mu.Unlock()
	return v.w, v.h
}

// HWND is the X11 window mpv receives as --wid.
func (v *x11Host) HWND() uintptr {
	v.mu.Lock()
	defer v.mu.Unlock()
	return uintptr(v.win)
}

// Hold hides the picture until Release, without changing whether it is meant
// to be shown.
func (v *x11Host) Hold() {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.held = true
	v.apply()
}

// Release ends a Hold.
func (v *x11Host) Release() {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.held = false
	v.layout()
	v.apply()
}

// Show reveals the surface; Hide hides it.
func (v *x11Host) Show() {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.visible = true
	v.layout()
	v.apply()
}

// Hide hides the surface.
func (v *x11Host) Hide() {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.visible = false
	v.apply()
}

// apply maps or unmaps the surface. Called with mu held.
func (v *x11Host) apply() {
	if v.win == 0 {
		return
	}
	if want := v.visible && !v.held; want != v.mapped {
		v.mapped = want
		if want {
			xproto.MapWindow(v.conn, v.win)
		} else {
			xproto.UnmapWindow(v.conn, v.win)
		}
	}
}

// SetInsets places the surface inside the parent, leaving the given room.
func (v *x11Host) SetInsets(in Insets) {
	v.mu.Lock()
	defer v.mu.Unlock()
	v.insets = in
	v.layout()
}

func (v *x11Host) layout() {
	if v.win == 0 {
		return
	}
	g, err := xproto.GetGeometry(v.conn, xproto.Drawable(v.parent)).Reply()
	if err != nil {
		return
	}
	in, m := v.insets, FrameMargin(v.gtk)
	in.Left, in.Top, in.Right, in.Bottom = in.Left+float64(m[0]), in.Top+float64(m[1]), in.Right+float64(m[2]), in.Bottom+float64(m[3])
	x, y, w, h := surfaceRect(int32(g.Width), int32(g.Height), v.scale, in)
	if w == v.w && h == v.h {
		xproto.ConfigureWindow(v.conn, v.win, xproto.ConfigWindowX|xproto.ConfigWindowY|xproto.ConfigWindowStackMode,
			[]uint32{uint32(x), uint32(y), xproto.StackModeAbove})
		return
	}
	v.w, v.h = w, h
	xproto.ConfigureWindow(v.conn, v.win,
		xproto.ConfigWindowX|xproto.ConfigWindowY|xproto.ConfigWindowWidth|xproto.ConfigWindowHeight|xproto.ConfigWindowStackMode,
		[]uint32{uint32(x), uint32(y), uint32(w), uint32(h), xproto.StackModeAbove})
	// mpv's window inside follows on its own once it hears of this; sizing it
	// here too saves the frames in between.
	if t, err := xproto.QueryTree(v.conn, v.win).Reply(); err == nil {
		for _, c := range t.Children {
			xproto.ConfigureWindow(v.conn, c, xproto.ConfigWindowWidth|xproto.ConfigWindowHeight, []uint32{uint32(w), uint32(h)})
		}
	}
}

// surfaceRect is where the surface goes, in pixels, in a parent of pw by ph
// pixels.
func surfaceRect(pw, ph int32, scale float64, in Insets) (x, y, w, h int32) {
	px := func(f float64) int32 { return int32(math.Floor(f*scale + 0.5)) }
	x, y = px(in.Left), px(in.Top)
	return x, y, max(pw-px(in.Right)-x, 1), max(ph-px(in.Bottom)-y, 1)
}

// Destroy removes the surface.
func (v *x11Host) Destroy() {
	v.mu.Lock()
	defer v.mu.Unlock()
	if v.win == 0 {
		return
	}
	_ = xproto.DestroyWindowChecked(v.conn, v.win).Check() // gone with its parent already, as a rule
	v.win = 0
	v.conn.Close()
}

// ObserveFullScreen is a no-op: GTK reports full screen by itself.
func ObserveFullScreen(parent uintptr, cb func(phase string)) func() { return func() {} }
