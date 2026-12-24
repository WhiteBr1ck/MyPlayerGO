// Package wlhost shows mpv's picture inside a window of ours on Wayland.
//
// A Wayland surface can only be part of another one of the same connection,
// and mpv is a process of its own. So mpv connects to us instead of the
// compositor: its requests are passed on over GTK's connection, one for one,
// and the events back. Its window becomes a subsurface under our page. The
// picture itself is never touched: mpv's and the driver's buffers go on as
// file descriptors, and with them what mpv says about their colours
// (color-management-v1), which is what brings HDR to the screen.
//
// mpv gets no input here, and what it asks of its window (title, size, full
// screen) is ours to decide.
package wlhost

import (
	"errors"
	"net"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"sync/atomic"

	"golang.org/x/sys/unix"
)

// offered are the interfaces mpv may use, if the compositor has them, besides
// a window (xdg_wm_base), which we make.
var offered = map[string]bool{
	"wl_compositor": true, "wl_subcompositor": true, "wl_shm": true, "wl_output": true,
	"wp_viewporter": true, "zwp_linux_dmabuf_v1": true, "wp_presentation": true,
	"wp_color_manager_v1": true, "wp_color_representation_manager_v1": true,
	"wp_fractional_scale_manager_v1": true, "wp_fifo_manager_v1": true, "wp_commit_timing_manager_v1": true,
	"wp_linux_drm_syncobj_manager_v1": true, "wp_single_pixel_buffer_manager_v1": true,
	"wp_content_type_manager_v1": true, "wp_tearing_control_manager_v1": true, "zwp_idle_inhibit_manager_v1": true,
}

const (
	wmBaseName    = 0xfff00000 // the registry name of our xdg_wm_base
	wmBaseVersion = 5
	firstServerID = 0xff000000
)

type global struct {
	name    uint32
	iface   *iface
	version uint32
}

// Host is the server mpv connects to, and the place of its picture.
type Host struct {
	path string
	ln   *net.UnixListener
	wake int // an eventfd: Close

	// mu guards all below, and is never held while waiting for mpv or the
	// compositor.
	mu       sync.Mutex
	closed   bool
	display  uintptr
	wrapper  uintptr
	queue    uintptr
	registry uintptr
	globals  []global
	byProxy  map[uintptr]*object
	clients  map[*client]bool
	own      map[string]uintptr // our own objects, by interface

	// The window.
	parent uintptr // its wl_surface
	page   Rect    // the page in it
	round  int32   // the radius of its corners
	video  Rect    // the picture in the page
	shown  bool
	back   backdrop
	dot    uintptr // its wl_buffer
	limbo  uintptr // what mpv's surface is part of without a window
	sub    uintptr // mpv's subsurface
	top    *object // mpv's xdg_toplevel
}

// Rect is a rectangle in the window's own units.
type Rect struct{ X, Y, W, H int32 }

// backdrop is a surface of one colour under the picture: the page has holes
// where the picture is, and before its first frame, or while the window grows,
// the desktop would be seen.
type backdrop struct{ surface, sub, port uintptr }

type client struct {
	h       *Host
	conn    *net.UnixConn
	objects map[uint32]*object
	order   []*object
	nextID  uint32 // of objects the compositor makes

	outMu  sync.Mutex
	outC   *sync.Cond
	out    []byte
	outFDs []int
	gone   bool
}

type object struct {
	c       *client
	id      uint32
	iface   *iface
	version uint32
	proxy   uintptr // 0: ours alone
	// surface is the wl_surface of an xdg_surface and its toplevel;
	// xdg the toplevel's xdg_surface; configured whether it had its size.
	surface    *object
	xdg        *object
	configured bool
	// attached and mapped: a wl_surface has a buffer, and showed it. Until
	// then screens are the ones it entered.
	attached, mapped bool
	screens          []uint32
	// bright is what a wp_image_description_info_v1 said of an SDR screen's
	// brightness, for complete.
	bright struct {
		min, max uint32
		hdr, own bool
	}
}

var (
	// dispatching is the host whose queue is being worked off, with its mu
	// held: libwayland's events tell only the object.
	dispatching atomic.Pointer[Host]
	dispatchMu  sync.Mutex
	serial      atomic.Uint32
)

// New starts a host on GTK's connection (a wl_display).
func New(display uintptr) (*Host, error) {
	if display == 0 {
		return nil, errors.New("wlhost: no Wayland display")
	}
	if err := loadLib(); err != nil {
		return nil, err
	}
	sweep()
	dir, err := os.MkdirTemp(os.Getenv("XDG_RUNTIME_DIR"), folder)
	if err != nil {
		return nil, err
	}
	h := &Host{path: filepath.Join(dir, "wayland"), display: display, byProxy: map[uintptr]*object{}, clients: map[*client]bool{}, own: map[string]uintptr{}, wake: -1}
	fail := func(err error) (*Host, error) {
		if h.ln != nil {
			h.ln.Close()
		}
		_ = os.RemoveAll(dir)
		return nil, err
	}
	if h.ln, err = net.ListenUnix("unix", &net.UnixAddr{Name: h.path, Net: "unix"}); err != nil {
		return fail(err)
	}
	if h.wake, err = unix.Eventfd(0, unix.EFD_CLOEXEC|unix.EFD_NONBLOCK); err != nil {
		return fail(err)
	}
	h.queue = lib.queue(display)
	h.wrapper = lib.wrap(display)
	lib.setQ(h.wrapper, h.queue)
	h.mu.Lock()
	h.registry, err = h.make(h.wrapper, 1, "wl_display", "get_registry", nil)
	h.mu.Unlock()
	if err == nil {
		h.dispatch(func() { lib.round(display, h.queue) })
		h.mu.Lock()
		for _, n := range []string{"wl_compositor", "wl_subcompositor", "wp_viewporter", "wl_shm"} {
			if h.own[n] = h.bind(n); h.own[n] == 0 {
				err = errors.New("wlhost: the compositor lacks " + n)
			}
		}
		if err == nil {
			h.limbo, err = h.make(h.own["wl_compositor"], 4, "wl_compositor", "create_surface")
		}
		h.mu.Unlock()
	}
	if err != nil {
		unix.Close(h.wake)
		return fail(err)
	}
	go h.accept()
	go h.events()
	return h, nil
}

// folder starts the name of a host's own folder, which has its socket.
const folder = "myplayergo-"

// sweep removes the folders of an app that was killed: nobody listens there.
func sweep() {
	old, _ := filepath.Glob(filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), folder+"*", "wayland"))
	for _, s := range old {
		if c, err := net.DialUnix("unix", nil, &net.UnixAddr{Name: s, Net: "unix"}); err == nil {
			c.Close()
		} else if errors.Is(err, unix.ECONNREFUSED) {
			_ = os.Remove(s)
			_ = os.Remove(filepath.Dir(s))
		}
	}
}

// Socket is what mpv gets as WAYLAND_DISPLAY.
func (h *Host) Socket() string { return h.path }

// find gives a request of an interface.
func find(name, request string) (*iface, int, *message) {
	i := ifaces[name]
	k := slices.IndexFunc(i.requests, func(m *message) bool { return m.name == request })
	return i, k, i.requests[k]
}

// make sends a request of our own. args are numbers or proxies, by the
// request's signature; the place of a new object is left out.
func (h *Host) make(proxy uintptr, version uint32, name, request string, vals ...any) (uintptr, error) {
	_, op, m := find(name, request)
	m.parse()
	args, objs := make([]arg, len(m.args)), make([]uintptr, len(m.args))
	k := 0
	for i, t := range m.args {
		if t == 'n' {
			continue
		}
		if k < len(vals) {
			switch v := vals[k].(type) {
			case uintptr:
				objs[i] = v
			case int32:
				args[i].n = uint32(v)
			case uint32:
				args[i].n = v
			case int:
				args[i].fd = v
			}
		}
		k++
	}
	p, err := call(proxy, version, op, m, args, objs)
	if p != 0 && err == nil {
		lib.listen(p, lib.dispatcher, 0, 0)
	}
	return p, err
}

// do is make without a result.
func (h *Host) do(proxy uintptr, name, request string, vals ...any) {
	_, _ = h.make(proxy, 1, name, request, vals...)
}

func (h *Host) bind(name string) uintptr {
	for _, g := range h.globals {
		if g.iface.name == name {
			p := bindGlobal(h.registry, g.name, g.iface, min(g.version, g.iface.version, 4))
			if p != 0 {
				lib.listen(p, lib.dispatcher, 0, 0)
			}
			return p
		}
	}
	return 0
}

// dispatch runs a function of libwayland that calls onEvent.
func (h *Host) dispatch(f func()) {
	dispatchMu.Lock()
	defer dispatchMu.Unlock()
	h.mu.Lock()
	defer h.mu.Unlock()
	dispatching.Store(h)
	f()
	dispatching.Store(nil)
}

// events reads what the compositor sends for our objects, beside GTK, which
// reads the same connection for its own.
func (h *Host) events() {
	fd := lib.fd(h.display)
	for {
		h.mu.Lock()
		closed := h.closed
		h.mu.Unlock()
		if closed || lib.error(h.display) != 0 {
			return
		}
		if lib.prepare(h.display, h.queue) != 0 {
			h.dispatch(func() { lib.pending(h.display, h.queue) })
			continue
		}
		lib.flush(h.display)
		p := []unix.PollFd{{Fd: fd, Events: unix.POLLIN}, {Fd: int32(h.wake), Events: unix.POLLIN}}
		_, err := unix.Poll(p, -1)
		if err != nil || p[0].Revents == 0 {
			lib.cancel(h.display)
			continue
		}
		if lib.read(h.display) < 0 {
			return
		}
		h.dispatch(func() { lib.pending(h.display, h.queue) })
	}
}

// onEvent gets every event of our objects, from libwayland, in dispatch.
func onEvent(_, target, opcode, _, args uintptr) uintptr {
	h := dispatching.Load()
	if h == nil {
		return 0
	}
	if target == h.registry {
		h.onRegistry(int(uint32(opcode)), args)
		return 0
	}
	o := h.byProxy[target]
	if o == nil || int(uint32(opcode)) >= len(o.iface.events) {
		return 0 // an object of our own: nothing to know
	}
	m := o.iface.events[uint32(opcode)]
	vals, objs := readEvent(m, args)
	for i, t := range m.args {
		switch {
		case objs[i] == 0:
		case t == 'o':
			x := h.byProxy[objs[i]]
			if x == nil || x.c != o.c {
				return 0 // about a screen as GTK knows it: one of mpv's own follows
			}
			vals[i].n = x.id
		case t == 'n': // a buffer of zwp_linux_buffer_params_v1.create
			lib.listen(objs[i], lib.dispatcher, 0, 0)
			vals[i].n = o.c.nextID
			o.c.nextID++
			o.c.add(vals[i].n, ifaces[m.types[i]], o.version, objs[i])
		}
	}
	if o.iface.name == "wl_surface" && !o.mapped {
		// As part of a window that is there already, the surface is on the
		// screen before its first frame; mpv knows it only the other way round,
		// and would work with a scale it has not got.
		switch m.name {
		case "enter":
			o.screens = append(o.screens, vals[0].n)
			return 0
		case "leave":
			o.screens = slices.DeleteFunc(o.screens, func(id uint32) bool { return id == vals[0].n })
			return 0
		}
	}
	if o.iface.name == "wp_image_description_info_v1" {
		o.complete(m.name, vals)
	}
	o.c.event(o, int(uint32(opcode)), vals)
	switch o.iface.name + "." + m.name {
	case "wp_fractional_scale_v1.preferred_scale", "wl_surface.preferred_buffer_scale", "wl_surface.enter", "wl_output.done":
		// Another scale (a screen beside this one): a window hears its size
		// again with it, and mpv counts on that.
		if h.top != nil && h.top.c == o.c {
			h.configure()
		}
	}
	if m.destructor {
		lib.destroy(o.proxy)
		o.c.drop(o)
	}
	return 0
}

// complete adds the brightness an SDR screen can show to its description where
// the compositor left it out, as Mutter 48 does: mpv takes a screen without
// for an HDR one, and sends PQ. It is that of the transfer function.
func (o *object) complete(event string, vals []arg) {
	b := &o.bright
	switch event {
	case "luminances":
		b.min, b.max = vals[0].n, vals[1].n
	case "tf_named":
		b.hdr = vals[0].n == tfPQ || vals[0].n == tfHLG
	case "target_luminance":
		b.own = true
	case "done":
		if !b.own && !b.hdr && b.max > 0 {
			k := slices.IndexFunc(o.iface.events, func(m *message) bool { return m.name == "target_luminance" })
			o.c.event(o, k, []arg{num(b.min), num(b.max)})
		}
	}
}

func (h *Host) onRegistry(opcode int, args uintptr) {
	vals, _ := readEvent(ifaces["wl_registry"].events[opcode], args)
	if opcode == 0 {
		i := ifaces[string(vals[1].b)]
		if i == nil || !offered[i.name] {
			return
		}
		h.globals = append(h.globals, global{vals[0].n, i, vals[2].n})
	} else {
		k := slices.IndexFunc(h.globals, func(g global) bool { return g.name == vals[0].n })
		if k < 0 {
			return
		}
		h.globals = slices.Delete(h.globals, k, k+1)
	}
	for c := range h.clients {
		for _, o := range c.objects {
			if o.iface.name == "wl_registry" {
				if opcode == 0 {
					vals[2].n = min(vals[2].n, ifaces[string(vals[1].b)].version)
				}
				c.event(o, opcode, vals)
			}
		}
	}
}

func (h *Host) accept() {
	for {
		conn, err := h.ln.AcceptUnix()
		if err != nil {
			return
		}
		c := &client{h: h, conn: conn, objects: map[uint32]*object{}, nextID: firstServerID}
		c.outC = sync.NewCond(&c.outMu)
		h.mu.Lock()
		if h.closed {
			h.mu.Unlock()
			conn.Close()
			return
		}
		h.clients[c] = true
		c.add(1, ifaces["wl_display"], 1, h.wrapper)
		h.mu.Unlock()
		go c.write()
		go c.read()
	}
}

// add and drop keep a client's objects. Called with h.mu held.
func (c *client) add(id uint32, i *iface, version uint32, proxy uintptr) *object {
	o := &object{c: c, id: id, iface: i, version: version, proxy: proxy}
	c.objects[id] = o
	c.order = append(c.order, o)
	if proxy != 0 && i.name != "wl_display" {
		c.h.byProxy[proxy] = o
	}
	return o
}

func (c *client) drop(o *object) {
	delete(c.objects, o.id)
	delete(c.h.byProxy, o.proxy)
	if k := slices.Index(c.order, o); k >= 0 {
		c.order = slices.Delete(c.order, k, k+1)
	}
	if o.id < firstServerID {
		c.event(c.objects[1], 1, []arg{num(o.id)}) // wl_display.delete_id
	}
	if c.h.top == o {
		c.h.unplace()
	}
}

// event queues an event for mpv.
func (c *client) event(o *object, opcode int, args []arg) {
	c.outMu.Lock()
	c.out, c.outFDs = encode(c.out, c.outFDs, o.id, opcode, o.iface.events[opcode], args)
	c.outMu.Unlock()
	c.outC.Signal()
}

func (c *client) write() {
	for {
		c.outMu.Lock()
		for len(c.out) == 0 && !c.gone {
			c.outC.Wait()
		}
		b, fds, gone := c.out, c.outFDs, c.gone
		c.out, c.outFDs = nil, nil
		c.outMu.Unlock()
		if !gone {
			_ = send(c.conn, b, fds) // an error ends read as well
		}
		for _, fd := range fds {
			_ = unix.Close(fd)
		}
		if gone {
			return
		}
	}
}

func (c *client) read() {
	in := &inbox{conn: c.conn}
	for {
		id, opcode, body, err := in.next()
		if err == nil {
			c.h.mu.Lock()
			if c.h.closed {
				err = net.ErrClosed
			} else {
				err = c.request(id, opcode, body, in.takeFD)
			}
			c.h.mu.Unlock()
		}
		if err != nil {
			break
		}
		if len(in.buf) < 8 {
			lib.flush(c.h.display)
		}
	}
	in.close()
	c.h.mu.Lock()
	c.end()
	c.h.mu.Unlock()
	lib.flush(c.h.display)
}

// end takes back everything mpv made, the newest first. Called with h.mu held.
func (c *client) end() {
	h := c.h
	if !h.clients[c] {
		return
	}
	delete(h.clients, c)
	c.conn.Close()
	if h.top != nil && h.top.c == c {
		h.unplace()
	}
	for _, o := range slices.Backward(c.order) {
		if o.proxy == 0 || o.iface.name == "wl_display" {
			continue
		}
		delete(h.byProxy, o.proxy)
		h.destroy(o.proxy, o.version, o.iface)
	}
	c.outMu.Lock()
	c.gone = true
	c.outMu.Unlock()
	c.outC.Signal()
}

// destroy ends an object with its destructor, if it has one.
func (h *Host) destroy(proxy uintptr, version uint32, i *iface) {
	for op, m := range i.requests {
		m.parse()
		if m.destructor && len(m.args) == 0 && m.since <= version {
			_, _ = call(proxy, version, op, m, nil, nil)
			return
		}
	}
	lib.destroy(proxy)
}

// request handles one request of mpv. Called with h.mu held.
func (c *client) request(id uint32, opcode int, body []byte, takeFD func() (int, bool)) error {
	o := c.objects[id]
	if o == nil || opcode >= len(o.iface.requests) {
		return errShort
	}
	m := o.iface.requests[opcode]
	args, err := decode(m, body, takeFD)
	for i, t := range m.args {
		if t == 'h' && i < len(args) {
			defer unix.Close(args[i].fd)
		}
	}
	if err != nil {
		return err
	}
	if o.proxy == 0 {
		return c.local(o, m, args)
	}
	h := c.h
	if o.iface.name == "wl_display" && m.name == "get_registry" {
		r := c.add(args[0].n, ifaces["wl_registry"], 1, 0)
		for _, g := range h.globals {
			c.event(r, 0, []arg{num(g.name), str(g.iface.name), num(min(g.version, g.iface.version))})
		}
		c.event(r, 0, []arg{num(wmBaseName), str("xdg_wm_base"), num(wmBaseVersion)})
		return nil
	}
	if o.iface.name == "wl_surface" && m.name == "set_input_region" {
		return nil // none ever, see below
	}
	if broken(o.iface.name, m.name, args) {
		return nil
	}
	objs := make([]uintptr, len(args))
	newID, newIface := uint32(0), (*iface)(nil)
	for i, t := range m.args {
		switch {
		case t == 'o' && args[i].n != 0:
			x := c.objects[args[i].n]
			if x == nil {
				return errShort
			}
			objs[i] = x.proxy
			if o.iface.name == "zwp_idle_inhibit_manager_v1" && h.parent != 0 {
				objs[i] = h.parent // compositors ask the window's own surface
			}
		case t == 'n':
			newID, newIface = args[i].n, ifaces[m.types[i]]
		}
	}
	p, err := call(o.proxy, o.version, opcode, m, args, objs)
	if err != nil {
		return err
	}
	if newIface != nil {
		lib.listen(p, lib.dispatcher, 0, 0)
		c.add(newID, newIface, o.version, p)
		if newIface.name == "wl_surface" {
			// The mouse is the page's, wherever the picture may reach.
			if r, err := h.make(h.own["wl_compositor"], 1, "wl_compositor", "create_region"); err == nil {
				h.do(p, "wl_surface", "set_input_region", r)
				h.do(r, "wl_region", "destroy")
			}
		}
	}
	switch {
	case m.destructor:
		c.drop(o)
	case o.iface.name != "wl_surface":
	case m.name == "attach":
		o.attached = args[0].n != 0
	case m.name == "commit":
		if h.top != nil && h.top.surface == o && !h.top.configured {
			h.top.configured = true
			h.configure()
		}
		if o.attached && !o.mapped {
			o.mapped = true
			for _, id := range o.screens {
				if c.objects[id] != nil {
					c.event(o, 0, []arg{num(id)}) // wl_surface.enter
				}
			}
		}
	}
	return nil
}

// broken reports sizes the compositor would answer with an error. An error
// ends the whole connection, and that is the app's too.
func broken(iface, request string, args []arg) bool {
	n := func(i int) int32 { return int32(args[i].n) }
	switch iface + "." + request {
	case "wp_viewport.set_destination":
		return (n(0) <= 0 || n(1) <= 0) && (n(0) != -1 || n(1) != -1)
	case "wp_viewport.set_source":
		unset := n(0) == -256 && n(1) == -256 && n(2) == -256 && n(3) == -256
		return (n(0) < 0 || n(1) < 0 || n(2) <= 0 || n(3) <= 0) && !unset
	case "wl_surface.set_buffer_scale":
		return n(0) <= 0
	}
	return false
}

// local answers for what is ours: the registry and mpv's window.
func (c *client) local(o *object, m *message, args []arg) error {
	switch o.iface.name + "." + m.name {
	case "wl_registry.bind":
		name, i, version, id := args[0].n, ifaces[string(args[1].b)], args[2].n, args[3].n
		if i == nil {
			return errShort
		}
		if name == wmBaseName {
			c.add(id, i, version, 0)
			return nil
		}
		if !slices.ContainsFunc(c.h.globals, func(g global) bool { return g.name == name && g.iface == i }) {
			// Just taken away (a screen unplugged): the compositor knows it a
			// while longer.
			if !offered[i.name] {
				return errShort
			}
		}
		version = min(version, i.version)
		p := bindGlobal(c.h.registry, name, i, version)
		if p == 0 {
			return errShort
		}
		lib.listen(p, lib.dispatcher, 0, 0)
		c.add(id, i, version, p)
	case "xdg_wm_base.get_xdg_surface":
		s := c.objects[args[1].n]
		if s == nil || s.iface.name != "wl_surface" {
			return errShort
		}
		c.add(args[0].n, ifaces["xdg_surface"], o.version, 0).surface = s
	case "xdg_surface.get_toplevel":
		t := c.add(args[0].n, ifaces["xdg_toplevel"], o.version, 0)
		t.surface, t.xdg = o.surface, o
		c.h.unplace()
		c.h.top = t
		c.h.place()
	case "xdg_surface.get_popup", "xdg_wm_base.create_positioner":
		return errShort
	}
	if m.destructor {
		c.drop(o)
	}
	return nil
}

// configure tells mpv the size of its window. Tiled: exactly this size, not
// one of the film's shape.
func (h *Host) configure() {
	if t := h.top; t != nil && t.configured {
		t.c.event(t, 0, []arg{num(uint32(h.video.W)), num(uint32(h.video.H)), words(4, 5, 6, 7, 8)}) // activated, tiled left, right, top, bottom
		t.c.event(t.xdg, 0, []arg{num(serial.Add(1))})
	}
}
