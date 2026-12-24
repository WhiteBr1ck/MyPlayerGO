//go:build linux

package winx

import (
	"strings"
	"sync"
	"unsafe"

	"github.com/ebitengine/purego"
)

// On Wayland, KWin and others offer to draw a window's title bar, and mygo
// leaves the title buttons to them then. A bar of theirs would sit on top of
// our own, square: our windows draw their frame themselves (RoundWindow), so
// they need the buttons that mygo makes everywhere else.

var barCalls struct {
	once       sync.Once
	err        error
	prefersSSD func(display uintptr) bool
	overlay    func() uintptr // GtkOverlay's type
	add        func(overlay, widget uintptr)
	newBar     func() uintptr
	buttons    func(bar uintptr, on bool)
	subtitle   func(bar uintptr, on bool)
	layout     func(bar uintptr, layout string)
	getLayout  func(bar uintptr) string
	barType    func() uintptr
	getInt     func(object uintptr, name string, value *int32, end uintptr)
	setInt     func(object uintptr, name string, value int32, end uintptr)
	size       func(widget uintptr, w, h int32)
	halign     func(widget uintptr, align int32)
	valign     func(widget uintptr, align int32)
	show       func(widget uintptr)
	visible    func(widget uintptr, on bool)
	settings   func() uintptr
	get        func(object uintptr, name string, value *uintptr, end uintptr)
	free       func(p uintptr)
	onSize     uintptr
	onState    uintptr
}

// ownBars are the bars with a window's buttons, at its start and end.
type ownBars struct {
	bars    [2]uintptr
	width   [2]int32
	changed func(start, end int32)
}

var barsOf = map[uintptr]*ownBars{} // by GtkWindow and by bar; UI thread

func loadBars() error {
	if err := loadRound(); err != nil {
		return err
	}
	g := &barCalls
	g.once.Do(func() {
		for lib, fns := range map[string]map[string]any{
			"libgtk-3.so.0": {
				"gtk_overlay_get_type": &g.overlay, "gtk_overlay_add_overlay": &g.add, "gtk_header_bar_new": &g.newBar,
				"gtk_header_bar_set_show_close_button": &g.buttons, "gtk_header_bar_set_has_subtitle": &g.subtitle,
				"gtk_header_bar_get_type": &g.barType, "g_object_set": &g.setInt,
				"gtk_header_bar_get_decoration_layout": &g.getLayout,
				"gtk_header_bar_set_decoration_layout": &g.layout, "gtk_widget_set_size_request": &g.size,
				"gtk_widget_set_halign": &g.halign, "gtk_widget_set_valign": &g.valign, "gtk_widget_show_all": &g.show,
				"gtk_widget_set_visible": &g.visible, "gtk_settings_get_default": &g.settings,
				"g_object_get": &g.get, "g_free": &g.free,
			},
			"libgdk-3.so.0": {"gdk_wayland_display_prefers_ssd": &g.prefersSSD},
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
				if name == "g_object_get" {
					purego.RegisterFunc(&g.getInt, p)
				}
			}
		}
		g.onSize = purego.NewCallback(func(bar, _, _ uintptr) uintptr { barSized(bar); return 0 })
		g.onState = purego.NewCallback(func(window, _, _ uintptr) uintptr { barState(window); return 0 })
	})
	return g.err
}

// OwnTitleButtons puts title buttons over the page of a window of ours where
// mygo has none, in a bar of the given height. changed hears the room they
// take at the start and the end of the title bar. UI thread, before the window
// shows.
func OwnTitleButtons(gtkWindow uintptr, height int32, changed func(start, end int32)) {
	if !onWayland || gtkWindow == 0 || loadBars() != nil {
		return
	}
	g := &barCalls
	if !g.prefersSSD(gdkCalls.display()) {
		return
	}
	overlay := barOverlay(gtkWindow)
	if overlay == 0 {
		return
	}
	o := &ownBars{changed: changed}
	barsOf[gtkWindow] = o
	for side, buttons := range desktopButtons() {
		if buttons == "" {
			continue
		}
		bar := g.newBar()
		g.buttons(bar, true)
		g.subtitle(bar, false)
		g.setInt(bar, "spacing", 0, 0)
		for _, class := range []string{"mygo-window-controls", "mygo-sized"} { // mygo's, for the same look
			gdkCalls.addClass(gdkCalls.style(bar), class)
		}
		g.size(bar, -1, height)
		g.halign(bar, int32(side+1)) // GTK_ALIGN_START, _END
		g.valign(bar, 1)
		g.add(overlay, bar)
		g.layout(bar, [2]string{buttons + ":", ":" + buttons}[side])
		gdkCalls.connect(bar, "size-allocate", g.onSize, 0, 0, 1)
		g.show(bar)
		o.bars[side], barsOf[bar] = bar, o
	}
	gdkCalls.connect(gtkWindow, "window-state-event", g.onState, 0, 0, 1)
}

// barOverlay is where mygo has the web view and the bars over it.
func barOverlay(gtkWindow uintptr) (overlay uintptr) {
	each(roundCalls.child(gtkWindow), func(w uintptr) {
		if gdkCalls.isA(w, barCalls.overlay()) {
			overlay = w
		}
	})
	return overlay
}

func each(container uintptr, f func(child uintptr)) {
	if container == 0 {
		return
	}
	list := roundCalls.children(container)
	for l := list; l != 0; l = pointers(l)[1] {
		f(pointers(l)[0])
	}
	roundCalls.freeList(list)
}

// tightenBars takes GTK's own room between title buttons away: TitleButtonsCSS
// gives it. UI thread.
func tightenBars(gtkWindow uintptr) {
	if loadBars() != nil {
		return
	}
	g := &barCalls
	each(barOverlay(gtkWindow), func(w uintptr) {
		if !gdkCalls.isA(w, g.barType()) {
			return
		}
		var px int32
		if g.getInt(w, "spacing", &px, 0); px != 0 {
			g.setInt(w, "spacing", 0, 0)
			g.layout(w, g.getLayout(w)) // makes the buttons anew, with it
		}
	})
}

// desktopButtons are the title buttons at the start and the end. GTK hears of
// KDE's choice only where KDE's settings for GTK apps are installed; its own
// default has nothing but a close button.
func desktopButtons() (sides [2]string) {
	g := &barCalls
	var p uintptr
	g.get(g.settings(), "gtk-decoration-layout", &p, 0)
	layout := cString(p)
	g.free(p)
	if !strings.Contains(layout, "minimize") && !strings.Contains(layout, "maximize") {
		layout = ":minimize,maximize,close"
	}
	start, end, _ := strings.Cut(layout, ":")
	for side, list := range [2]string{start, end} {
		var keep []string
		for b := range strings.SplitSeq(list, ",") {
			if b == "minimize" || b == "maximize" || b == "close" {
				keep = append(keep, b)
			}
		}
		sides[side] = strings.Join(keep, ",")
	}
	return sides
}

func barSized(bar uintptr) {
	o := barsOf[bar]
	if o == nil {
		return
	}
	var a [4]int32
	roundCalls.alloc(bar, &a)
	for side, b := range o.bars {
		if b == bar && o.width[side] != a[2] {
			o.width[side] = a[2]
			o.changed(o.width[0], o.width[1])
		}
	}
}

func forgetBars(gtkWindow uintptr) {
	if o := barsOf[gtkWindow]; o != nil {
		delete(barsOf, gtkWindow)
		delete(barsOf, o.bars[0])
		delete(barsOf, o.bars[1])
	}
}

// barState hides the buttons in full screen.
func barState(gtkWindow uintptr) {
	o := barsOf[gtkWindow]
	if o == nil {
		return
	}
	full := roundCalls.state(gdkCalls.window(gtkWindow))&(1<<4) != 0
	for _, b := range o.bars {
		if b != 0 {
			barCalls.visible(b, !full)
		}
	}
}

// cString reads a C string.
func cString(p uintptr) string {
	if p == 0 {
		return ""
	}
	var b []byte
	for c := *(**byte)(unsafe.Pointer(&p)); *c != 0; c = (*byte)(unsafe.Add(unsafe.Pointer(c), 1)) {
		b = append(b, *c)
	}
	return string(b)
}
