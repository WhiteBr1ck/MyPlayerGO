//go:build linux

package winx

import (
	"errors"
	"sync"

	"github.com/ebitengine/purego"
	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/wlhost"
)

// onWayland: the app runs on Wayland itself, for HDR (UseWayland).
var onWayland bool

// UseWayland has the player's picture be a Wayland surface under its page. It
// is called before any window, by whoever starts GTK on Wayland.
func UseWayland() { onWayland = true }

// OnWayland reports UseWayland.
func OnWayland() bool { return onWayland }

var waylandCalls struct {
	once      sync.Once
	err       error
	display   func(gdkDisplay uintptr) uintptr
	surface   func(gdkWindow uintptr) uintptr
	mapped    func(widget uintptr) bool
	alloc     func(widget uintptr, rect *[4]int32)
	redraw    func(widget uintptr)
	seat      func(display uintptr) uintptr
	pointer   func(seat uintptr) uintptr
	devicePos func(window, device uintptr, x, y *int32, mask *uint32) uintptr
	// The window's signals, with the host's number.
	onMap, onSize, onUnmap, onDestroy uintptr
}

func loadWayland() error {
	if err := loadGDK(); err != nil {
		return err
	}
	g := &waylandCalls
	g.once.Do(func() {
		for _, l := range []struct {
			lib string
			fns map[string]any
		}{
			{"libgtk-3.so.0", map[string]any{
				"gtk_widget_get_mapped": &g.mapped, "gtk_widget_get_allocation": &g.alloc, "gtk_widget_queue_draw": &g.redraw,
			}},
			{"libgdk-3.so.0", map[string]any{
				"gdk_wayland_display_get_wl_display": &g.display, "gdk_wayland_window_get_wl_surface": &g.surface,
				"gdk_display_get_default_seat": &g.seat, "gdk_seat_get_pointer": &g.pointer,
				"gdk_window_get_device_position": &g.devicePos,
			}},
		} {
			h, err := purego.Dlopen(l.lib, purego.RTLD_NOW|purego.RTLD_GLOBAL)
			if err != nil {
				g.err = err
				return
			}
			for name, fn := range l.fns {
				p, err := purego.Dlsym(h, name)
				if err != nil {
					g.err = err
					return
				}
				purego.RegisterFunc(fn, p)
			}
		}
		with := func(id uintptr, f func(*waylandHost)) uintptr {
			if v, ok := waylandHosts.Load(id); ok {
				f(v.(*waylandHost))
			}
			return 0
		}
		g.onMap = purego.NewCallback(func(_, id uintptr) uintptr { return with(id, (*waylandHost).layout) })
		g.onSize = purego.NewCallback(func(_, _, id uintptr) uintptr { return with(id, (*waylandHost).layout) })
		g.onUnmap = purego.NewCallback(func(_, id uintptr) uintptr { return with(id, (*waylandHost).noWindow) })
		g.onDestroy = purego.NewCallback(func(_, id uintptr) uintptr {
			return with(id, func(v *waylandHost) {
				v.mu.Lock()
				v.win = 0
				v.mu.Unlock()
				v.noWindow()
			})
		})
	})
	return g.err
}

// waylandHost is mpv's surface under the player's page (package wlhost).
type waylandHost struct {
	id   uintptr
	host *wlhost.Host

	mu            sync.Mutex
	win           uintptr // the GtkWindow, 0 once it is gone
	insets        Insets
	visible, held bool
	w, h          int32
}

// waylandHosts are the hosts by the number mpv's start gets for a window's.
var (
	waylandHosts sync.Map
	lastHost     uintptr // UI thread
)

func newWaylandHost(parent uintptr) (*waylandHost, error) {
	if parent == 0 {
		return nil, errors.New("winx: no parent window")
	}
	if err := loadWayland(); err != nil {
		return nil, err
	}
	host, err := wlhost.New(waylandCalls.display(gdkCalls.display()))
	if err != nil {
		return nil, err
	}
	lastHost++
	v := &waylandHost{id: lastHost, host: host, win: parent}
	waylandHosts.Store(lastHost, v)
	// A window that is hidden (playing in the background) loses its surface
	// and gets another one as it comes back.
	g := &waylandCalls
	for signal, fn := range map[string]uintptr{"map": g.onMap, "size-allocate": g.onSize, "unmap": g.onUnmap, "destroy": g.onDestroy} {
		gdkCalls.connect(parent, signal, fn, lastHost, 0, 1 /* after */)
	}
	onFrameChange(parent, v.layout)
	v.layout()
	return v, nil
}

// WaylandSocket is where mpv connects to draw into the surface HWND names, ""
// if that is an X11 window.
func WaylandSocket(hwnd uintptr) string {
	if v, ok := waylandHosts.Load(hwnd); ok && onWayland {
		return v.(*waylandHost).host.Socket()
	}
	return ""
}

// layout brings the surfaces to the window's size and has GTK draw, which
// puts them there. UI thread.
func (v *waylandHost) layout() {
	v.mu.Lock()
	win, in, show := v.win, v.insets, v.visible && !v.held
	v.mu.Unlock()
	g := &waylandCalls
	if win == 0 || !g.mapped(win) {
		return
	}
	surface := g.surface(gdkCalls.window(win))
	if surface == 0 {
		return
	}
	var a [4]int32
	g.alloc(win, &a)
	m := FrameMargin(win)
	a = [4]int32{a[0] + m[0], a[1] + m[1], a[2] - m[0] - m[2], a[3] - m[1] - m[3]}
	round := int32(0)
	if m != [4]int32{} {
		round = CornerRadius
	}
	x, y, w, h := surfaceRect(a[2], a[3], 1, in)
	v.mu.Lock()
	v.w, v.h = w, h
	v.mu.Unlock()
	v.host.SetWindow(surface, wlhost.Rect{X: a[0], Y: a[1], W: a[2], H: a[3]}, round)
	v.host.SetVideo(wlhost.Rect{X: x, Y: y, W: w, H: h})
	v.host.Show(show)
	g.redraw(win)
}

func (v *waylandHost) noWindow() { v.host.SetWindow(0, wlhost.Rect{}, 0) }

func (v *waylandHost) change(f func()) {
	v.mu.Lock()
	f()
	v.mu.Unlock()
	mygo.RunOnMain(v.layout)
}

func (v *waylandHost) HWND() uintptr { return v.id }

func (v *waylandHost) Size() (int32, int32) {
	v.mu.Lock()
	defer v.mu.Unlock()
	return v.w, v.h
}

func (v *waylandHost) Show()               { v.change(func() { v.visible = true }) }
func (v *waylandHost) Hide()               { v.change(func() { v.visible = false }) }
func (v *waylandHost) Hold()               { v.change(func() { v.held = true }) }
func (v *waylandHost) Release()            { v.change(func() { v.held = false }) }
func (v *waylandHost) SetInsets(in Insets) { v.change(func() { v.insets = in }) }

func (v *waylandHost) Destroy() {
	waylandHosts.Delete(v.id)
	v.host.Close()
}

// startWaylandDrag is StartWindowDrag on Wayland.
func startWaylandDrag(win uintptr) {
	if win == 0 || loadWayland() != nil {
		return
	}
	g := &waylandCalls
	pointer := g.pointer(g.seat(gdkCalls.display()))
	if pointer == 0 {
		return
	}
	var x, y int32
	var mask uint32
	g.devicePos(gdkCalls.window(win), pointer, &x, &y, &mask)
	if mask&(1<<8) != 0 { // GDK_BUTTON1_MASK
		gdkCalls.moveDrag(win, 1, x, y, 0)
	}
}
