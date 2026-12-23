//go:build linux

package winx

import (
	"math"
	"sync"
	"unsafe"

	"github.com/ebitengine/purego"
)

// CornerRadius is the radius of our windows' corners, in the page's pixels
// (--window-radius in the page's styles).
const CornerRadius = 12

// WindowCSS is the frame of windows given to RoundWindow. GTK draws it as it
// does for GNOME's apps: a shadow and a hairline around the page, in a margin
// that window managers leave out of the window's place and size
// (_GTK_FRAME_EXTENTS, xdg_surface's geometry). Its inner edge resizes the
// window, the rest lets the mouse through. Windows that fill the screen or a
// part of it, and those on a desktop without a compositor, have none.
const WindowCSS = `
window.mpg-round { background: none; border: none; }
window.mpg-round decoration { border-radius: 12px; border: none; background: none; margin: 10px; box-shadow: 0 0 0 1px rgba(0,0,0,.16), 0 2px 6px rgba(0,0,0,.16), 0 8px 22px rgba(0,0,0,.24); }
window.mpg-round decoration:backdrop { box-shadow: 0 0 0 1px rgba(0,0,0,.14), 0 2px 6px rgba(0,0,0,.10), 0 8px 22px rgba(0,0,0,.14); }
window.mpg-round.mpg-dark decoration { box-shadow: 0 0 0 1px rgba(255,255,255,.17), 0 2px 6px rgba(0,0,0,.24), 0 8px 22px rgba(0,0,0,.38); }
window.mpg-round.mpg-dark decoration:backdrop { box-shadow: 0 0 0 1px rgba(255,255,255,.13), 0 2px 6px rgba(0,0,0,.16), 0 8px 22px rgba(0,0,0,.24); }
window.mpg-round.tiled decoration, window.mpg-round.tiled-top decoration, window.mpg-round.tiled-left decoration, window.mpg-round.tiled-right decoration, window.mpg-round.tiled-bottom decoration,
window.mpg-round.maximized decoration, window.mpg-round.fullscreen decoration, window.mpg-round.solid-csd decoration { border-radius: 0; box-shadow: none; margin: 0; padding: 0; }
window.mpg-round.mpg-flush decoration { border-radius: 0; box-shadow: 0 0 0 1px transparent, 0 2px 6px transparent, 0 8px 22px transparent; }`

// GdkWindowState: maximised, full screen, tiled, and tiled at each edge.
const filling = 1<<2 | 1<<4 | 1<<8 | 1<<9 | 1<<11 | 1<<13 | 1<<15

var roundCalls struct {
	once                               sync.Once
	err                                error
	decorated                          func(window uintptr, on bool)
	titlebar                           func(window uintptr) uintptr
	setTitlebar                        func(window, bar uintptr)
	paintable                          func(widget uintptr, on bool)
	newBox                             func(orientation, spacing int32) uintptr
	child                              func(bin uintptr) uintptr
	alloc                              func(widget uintptr, rect *[4]int32)
	toplevel                           func(widget uintptr) uintptr
	mapped                             func(widget uintptr) bool
	defaultSize                        func(window uintptr, w, h *int32)
	setDefaultSize                     func(window uintptr, w, h int32)
	prefW, prefH                       func(widget uintptr, minimum, natural *int32)
	state                              func(gdkWindow uintptr) int32
	screen                             func(widget uintptr) uintptr
	composited                         func(screen uintptr) bool
	origin                             func(gdkWindow uintptr, x, y *int32) int32
	monitorAt                          func(display, gdkWindow uintptr) uintptr
	workarea                           func(monitor uintptr, rect *[4]int32)
	geometry                           func(monitor uintptr, rect *[4]int32)
	newPath, closePath, clip, fill     func(cr uintptr)
	color                              func(cr uintptr, r, g, b float64)
	rectangle                          func(cr uintptr, x, y, w, h float64)
	children                           func(container uintptr) uintptr
	propagate                          func(container, child, cr uintptr)
	freeList                           func(list uintptr)
	region                             func(rect *[4]int32) uintptr
	union                              func(region uintptr, rect *[4]int32) int32
	freeRegion                         func(region uintptr)
	setOpaque                          func(gdkWindow, region uintptr)
	arc                                func(cr uintptr, x, y, r, from, to float64)
	onDraw, onState, onSize, onDestroy uintptr
}

// frame is what surrounds a window's page: the shadow's margin, in GTK's
// pixels.
type frame struct {
	mu     sync.Mutex
	margin [4]int32 // left, top, right, bottom, of the window at rest
	square bool     // it fills the screen or a part of it: no margin
	flush  bool     // so it does, but only we noticed (tiled)
	opaque bool
	layout func() // called as either changes
}

var frames sync.Map // GtkWindow to *frame

func loadRound() error {
	if err := loadGDK(); err != nil {
		return err
	}
	g := &roundCalls
	g.once.Do(func() {
		for lib, fns := range map[string]map[string]any{
			"libgtk-3.so.0": {
				"gtk_window_set_decorated": &g.decorated, "gtk_window_get_titlebar": &g.titlebar, "gtk_window_set_titlebar": &g.setTitlebar,
				"gtk_widget_set_app_paintable": &g.paintable, "gtk_box_new": &g.newBox, "gtk_bin_get_child": &g.child,
				"gtk_widget_get_allocation": &g.alloc, "gtk_widget_get_toplevel": &g.toplevel, "gtk_widget_get_mapped": &g.mapped,
				"gtk_window_get_default_size": &g.defaultSize, "gtk_window_set_default_size": &g.setDefaultSize,
				"gtk_widget_get_preferred_width": &g.prefW, "gtk_widget_get_preferred_height": &g.prefH, "gtk_widget_get_screen": &g.screen,
				"gtk_container_get_children": &g.children, "gtk_container_propagate_draw": &g.propagate, "g_list_free": &g.freeList,
			},
			"libgdk-3.so.0": {"gdk_window_get_state": &g.state, "gdk_screen_is_composited": &g.composited, "gdk_window_get_origin": &g.origin, "gdk_window_set_opaque_region": &g.setOpaque,
				"gdk_display_get_monitor_at_window": &g.monitorAt, "gdk_monitor_get_workarea": &g.workarea, "gdk_monitor_get_geometry": &g.geometry},
			"libcairo.so.2": {"cairo_region_create_rectangle": &g.region, "cairo_region_union_rectangle": &g.union, "cairo_region_destroy": &g.freeRegion,
				"cairo_new_path": &g.newPath, "cairo_close_path": &g.closePath, "cairo_clip": &g.clip, "cairo_arc": &g.arc,
				"cairo_fill": &g.fill, "cairo_set_source_rgb": &g.color, "cairo_rectangle": &g.rectangle},
		} {
			h, err := purego.Dlopen(lib, purego.RTLD_NOW|purego.RTLD_GLOBAL)
			if err != nil {
				g.err = err
				return
			}
			for name, fn := range fns {
				p, err := purego.Dlsym(h, name)
				if err != nil {
					g.err = err
					return
				}
				purego.RegisterFunc(fn, p)
			}
		}
		g.onDraw = purego.NewCallback(func(page, cr, _ uintptr) uintptr { return drawPage(page, cr) })
		g.onState = purego.NewCallback(func(window, _, _ uintptr) uintptr { measureFrame(window); return 0 })
		g.onSize = purego.NewCallback(func(window, _, _ uintptr) uintptr {
			tightenBars(window) // mygo makes new ones when the desktop's layout changes
			measureFrame(window)
			return 0
		})
		g.onDestroy = purego.NewCallback(func(window, _ uintptr) uintptr { frames.Delete(window); forgetBars(window); return 0 })
	})
	return g.err
}

// RoundWindow gives a GtkWindow with a page round corners, a shadow and a
// hairline. name goes into its style class (mpg-<name>). restored: it has the size it was closed with. opaque: nothing
// under its page is to be seen. UI thread, before the window shows.
func RoundWindow(gtkWindow uintptr, name string, restored, opaque bool) {
	if gtkWindow == 0 || loadRound() != nil {
		return
	}
	g := &roundCalls
	page := g.child(gtkWindow)
	if page == 0 {
		return
	}
	g.decorated(gtkWindow, true)
	if g.titlebar(gtkWindow) == 0 {
		// A title bar that never shows has GTK draw the frame.
		g.setTitlebar(gtkWindow, g.newBox(0, 0))
	}
	g.paintable(gtkWindow, false) // on a transparent one GTK would draw no frame
	gdkCalls.addClass(gdkCalls.style(gtkWindow), "mpg-round")
	gdkCalls.addClass(gdkCalls.style(gtkWindow), "mpg-"+name)
	tightenBars(gtkWindow)
	frames.Store(gtkWindow, &frame{opaque: opaque})
	if restored && !onWayland {
		// On X11 mygo remembers the size with the shadow, and GTK takes it
		// for the page's: the window would grow each time.
		var w, h int32
		var win, in [4]int32
		g.defaultSize(gtkWindow, &w, &h)
		g.prefW(gtkWindow, &win[0], &win[1])
		g.prefH(gtkWindow, &win[2], &win[3])
		g.prefW(page, &in[0], &in[1])
		g.prefH(page, &in[2], &in[3])
		if w, h = w-(win[1]-in[1]), h-(win[3]-in[3]); w > 0 && h > 0 {
			g.setDefaultSize(gtkWindow, w, h)
		}
	}
	gdkCalls.connect(page, "draw", g.onDraw, 0, 0, 0)
	gdkCalls.connect(gtkWindow, "window-state-event", g.onState, 0, 0, 0)
	gdkCalls.connect(gtkWindow, "configure-event", g.onState, 0, 0, 1)
	gdkCalls.connect(gtkWindow, "size-allocate", g.onSize, 0, 0, 1 /* after */)
	gdkCalls.connect(gtkWindow, "destroy", g.onDestroy, 0, 0, 0)
}

// square reports a window whose corners are not round now. UI thread.
func square(gtkWindow uintptr) bool {
	g := &roundCalls
	w := gdkCalls.window(gtkWindow)
	return w == 0 || g.state(w)&filling != 0 || !g.composited(g.screen(gtkWindow))
}

// drawPage draws all there is of the page, web view and title buttons, cut to
// the round corners. The page itself stays opaque, with its text as sharp as
// ever. It is drawn from here, as GTK keeps no clip between two handlers; a
// true return says it is done.
func drawPage(page, cr uintptr) uintptr {
	g := &roundCalls
	top := g.toplevel(page)
	v, ok := frames.Load(top)
	if !ok {
		return 0
	}
	f := v.(*frame)
	round := !square(top) && !f.flush
	var a [4]int32
	g.alloc(page, &a)
	if f.opaque {
		tellOpaque(top, a, round)
	}
	if !round {
		return 0
	}
	w, h, r := float64(a[2]), float64(a[3]), float64(CornerRadius)
	g.newPath(cr)
	g.arc(cr, w-r, r, r, -math.Pi/2, 0)
	g.arc(cr, w-r, h-r, r, 0, math.Pi/2)
	g.arc(cr, r, h-r, r, math.Pi/2, math.Pi)
	g.arc(cr, r, r, r, math.Pi, 3*math.Pi/2)
	g.closePath(cr)
	g.clip(cr)
	if !f.opaque {
		// The black under the film leaves out the corners (wlhost).
		g.color(cr, 0x0b/255., 0x0b/255., 0x0d/255.)
		g.rectangle(cr, 0, 0, w, r)
		g.rectangle(cr, 0, h-r, w, r)
		g.fill(cr)
	}
	list := g.children(page)
	for l := list; l != 0; l = pointers(l)[1] {
		g.propagate(page, pointers(l)[0], cr)
	}
	g.freeList(list)
	return 1
}

// tellOpaque tells the compositor that all of the page but its corners covers
// what is under it, or it would blend the whole window, film and all. GTK takes
// it back at times, so each frame says it; GDK passes on only a change.
func tellOpaque(gtkWindow uintptr, page [4]int32, round bool) {
	g := &roundCalls
	r := int32(0)
	if round {
		r = CornerRadius
	}
	region := g.region(&[4]int32{page[0], page[1] + r, page[2], page[3] - 2*r})
	if round {
		g.union(region, &[4]int32{page[0] + r, page[1], page[2] - 2*r, page[3]})
	}
	g.setOpaque(gdkCalls.window(gtkWindow), region)
	g.freeRegion(region)
}

// pointers are the data and next of a GList.
func pointers(list uintptr) *[2]uintptr { return *(**[2]uintptr)(unsafe.Pointer(&list)) }

// measureFrame notes the margin around the page. UI thread.
func measureFrame(gtkWindow uintptr) {
	v, ok := frames.Load(gtkWindow)
	if !ok {
		return
	}
	f, g := v.(*frame), &roundCalls
	sq := square(gtkWindow)
	f.mu.Lock()
	was, wasSquare := f.margin, f.square
	f.square = sq
	if !sq {
		var win, page [4]int32
		g.alloc(gtkWindow, &win)
		g.alloc(g.child(gtkWindow), &page)
		if m := [4]int32{page[0], page[1], win[2] - page[0] - page[2], win[3] - page[1] - page[3]}; min(m[0], m[1], m[2], m[3]) > 0 {
			f.margin = m
		}
	}
	flush := !sq && !onWayland && tiled(gtkWindow, f.margin)
	if flush != f.flush {
		f.flush = flush
		if flush {
			gdkCalls.addClass(gdkCalls.style(gtkWindow), "mpg-flush")
		} else {
			gdkCalls.dropClass(gdkCalls.style(gtkWindow), "mpg-flush")
		}
	}
	layout := f.layout
	changed := f.margin != was || f.square != wasSquare
	f.mu.Unlock()
	if changed && layout != nil {
		layout()
	}
}

// tiled reports a window on X11 that fills a half or a quarter of the screen:
// KWin, Xfce and others don't tell GTK of it, as GNOME does. UI thread.
func tiled(gtkWindow uintptr, margin [4]int32) bool {
	g := &roundCalls
	w := gdkCalls.window(gtkWindow)
	m := g.monitorAt(gdkCalls.display(), w)
	if w == 0 || m == 0 || !g.mapped(gtkWindow) {
		return false
	}
	var win, area [4]int32
	g.alloc(gtkWindow, &win)
	g.origin(w, &win[0], &win[1])
	g.workarea(m, &area)
	return fillsPart([4]int32{win[0] + margin[0], win[1] + margin[1], win[2] - margin[0] - margin[2], win[3] - margin[1] - margin[3]}, area)
}

// fillsPart reports a rectangle (x, y, width, height) that touches three sides
// of the area, or two and is a quarter of it.
func fillsPart(r, area [4]int32) bool {
	near := func(a, b int32) int {
		if a-b <= 2 && b-a <= 2 {
			return 1
		}
		return 0
	}
	sides := near(r[0], area[0]) + near(r[1], area[1]) + near(r[0]+r[2], area[0]+area[2]) + near(r[1]+r[3], area[1]+area[3])
	return sides >= 3 || sides == 2 && near(2*r[2], area[2]) == 1 && near(2*r[3], area[3]) == 1
}

// MonitorBounds is the screen a window is on, in GTK's pixels. UI thread.
func MonitorBounds(gtkWindow uintptr) (r [4]int32, ok bool) {
	if gtkWindow == 0 || loadRound() != nil {
		return r, false
	}
	g := &roundCalls
	if m := g.monitorAt(gdkCalls.display(), gdkCalls.window(gtkWindow)); m != 0 {
		g.geometry(m, &r)
	}
	return r, r[2] > 0 && r[3] > 0
}

// PageBounds is where a window's page is on the screen, in GTK's pixels (X11
// only: Wayland tells no window its place). UI thread.
func PageBounds(gtkWindow uintptr) (r [4]int32, ok bool) {
	if gtkWindow == 0 || loadRound() != nil || !roundCalls.mapped(gtkWindow) {
		return r, false
	}
	g := &roundCalls
	var x, y int32
	g.origin(gdkCalls.window(gtkWindow), &x, &y)
	g.alloc(g.child(gtkWindow), &r)
	r[0], r[1] = r[0]+x, r[1]+y
	return r, true
}

// FrameMargin is the room the shadow takes around a window's page, left, top,
// right and bottom, in GTK's pixels. From any goroutine.
func FrameMargin(gtkWindow uintptr) (m [4]int32) {
	if v, ok := frames.Load(gtkWindow); ok {
		f := v.(*frame)
		f.mu.Lock()
		defer f.mu.Unlock()
		if !f.square {
			m = f.margin
		}
	}
	return m
}

// onFrameChange calls layout whenever FrameMargin changes.
func onFrameChange(gtkWindow uintptr, layout func()) {
	if v, ok := frames.Load(gtkWindow); ok {
		f := v.(*frame)
		f.mu.Lock()
		f.layout = layout
		f.mu.Unlock()
	}
}
