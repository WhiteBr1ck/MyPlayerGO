//go:build linux

package service

import (
	_ "embed"
	"sync"

	"github.com/ebitengine/purego"
	"github.com/egoist/mygo"

	"github.com/jezek/xgb/xproto"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

// trayPNG is the logo at the tray's size.
//
//go:embed assets/tray.png
var trayPNG []byte

// windowIconPNG is what windows show in the task bar where no desktop entry is
// installed (an AppImage).
//
//go:embed assets/icon_linux.png
var windowIconPNG []byte

// SetWindowIcon gives every window the app's icon. Once the app is ready.
func SetWindowIcon() { _ = mygo.App.Dock.SetIcon(windowIconPNG) }

const (
	trayIconIsTemplate     = false
	trayLeftClickOpensMenu = false
	trayHasMenu            = true
)

// trayShown reports whether the desktop shows tray icons at all: GNOME
// doesn't without its AppIndicator extension, and a window hidden "to the
// tray" would then be gone.
func trayShown() bool { return statusNotifierHost() || xembedTray() }

// statusNotifierHost asks the session bus for the service that shows
// StatusNotifierItem icons (KDE, Xfce, Cinnamon, GNOME's extension).
func statusNotifierHost() bool {
	gio := busCalls()
	if gio == nil {
		return false
	}
	conn := gio.busGet(2 /* session */, 0, 0)
	if conn == 0 {
		return false
	}
	defer gio.unref(conn)
	args := gio.parse(0, "('org.kde.StatusNotifierWatcher',)", 0, 0, 0)
	res := gio.call(conn, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner", args, 0, 0, 1000, 0, 0)
	if res == 0 {
		return false
	}
	defer gio.variantUnref(res)
	v := gio.child(res, 0)
	defer gio.variantUnref(v)
	return gio.boolean(v)
}

type busAPI struct {
	busGet       func(kind int32, cancellable, err uintptr) uintptr
	call         func(conn uintptr, name, path, iface, method string, args, replyType uintptr, flags, timeout int32, cancellable, err uintptr) uintptr
	parse        func(typ uintptr, text string, limit, end, err uintptr) uintptr
	child        func(v uintptr, i uintptr) uintptr
	boolean      func(v uintptr) bool
	variantUnref func(v uintptr)
	unref        func(o uintptr)
}

var busCalls = sync.OnceValue(func() *busAPI {
	lib, err := purego.Dlopen("libgio-2.0.so.0", purego.RTLD_NOW|purego.RTLD_GLOBAL)
	if err != nil {
		return nil
	}
	b := &busAPI{}
	for name, fn := range map[string]any{
		"g_bus_get_sync": &b.busGet, "g_dbus_connection_call_sync": &b.call, "g_variant_parse": &b.parse,
		"g_variant_get_child_value": &b.child, "g_variant_get_boolean": &b.boolean,
		"g_variant_unref": &b.variantUnref, "g_object_unref": &b.unref,
	} {
		p, err := purego.Dlsym(lib, name)
		if err != nil {
			return nil
		}
		purego.RegisterFunc(fn, p)
	}
	return b
})

// xembedTray looks for an older panel's tray.
func xembedTray() bool {
	c, err := winx.DialX()
	if err != nil {
		return false
	}
	defer c.Close()
	const name = "_NET_SYSTEM_TRAY_S0"
	atom, err := xproto.InternAtom(c, true, uint16(len(name)), name).Reply()
	if err != nil || atom.Atom == 0 {
		return false
	}
	owner, err := xproto.GetSelectionOwner(c, atom.Atom).Reply()
	return err == nil && owner.Owner != 0
}
