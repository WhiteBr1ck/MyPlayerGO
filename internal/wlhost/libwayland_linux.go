package wlhost

import (
	"errors"
	"sync"
	"unsafe"

	"github.com/ebitengine/purego"
	"golang.org/x/sys/unix"
)

// lib are the functions of libwayland-client, which GTK has loaded.
var lib struct {
	once    sync.Once
	err     error
	flush   func(display uintptr) int32
	fd      func(display uintptr) int32
	error   func(display uintptr) int32
	queue   func(display uintptr) uintptr
	prepare func(display, queue uintptr) int32
	read    func(display uintptr) int32
	cancel  func(display uintptr)
	pending func(display, queue uintptr) int32
	round   func(display, queue uintptr) int32
	wrap    func(proxy uintptr) uintptr
	unwrap  func(wrapper uintptr)
	setQ    func(proxy, queue uintptr)
	destroy func(proxy uintptr)
	listen  func(proxy, dispatcher, impl, data uintptr) int32
	marshal func(proxy uintptr, opcode uint32, iface uintptr, version, flags uint32, args unsafe.Pointer) uintptr
	// dispatcher is the C function all our objects' events go to.
	dispatcher uintptr
}

// Usable reports whether the system has a libwayland-client New can work with.
func Usable() error { return loadLib() }

func loadLib() error {
	l := &lib
	l.once.Do(func() {
		h, err := purego.Dlopen("libwayland-client.so.0", purego.RTLD_NOW|purego.RTLD_GLOBAL)
		if err != nil {
			l.err = err
			return
		}
		for name, fn := range map[string]any{
			"wl_display_flush": &l.flush, "wl_display_get_fd": &l.fd, "wl_display_get_error": &l.error,
			"wl_display_create_queue": &l.queue, "wl_display_prepare_read_queue": &l.prepare,
			"wl_display_read_events": &l.read, "wl_display_cancel_read": &l.cancel,
			"wl_display_dispatch_queue_pending": &l.pending, "wl_display_roundtrip_queue": &l.round,
			"wl_proxy_create_wrapper": &l.wrap, "wl_proxy_wrapper_destroy": &l.unwrap,
			"wl_proxy_set_queue": &l.setQ, "wl_proxy_destroy": &l.destroy, "wl_proxy_add_dispatcher": &l.listen,
			"wl_proxy_marshal_array_flags": &l.marshal, // 1.20
		} {
			p, err := purego.Dlsym(h, name)
			if err != nil {
				l.err = err
				return
			}
			purego.RegisterFunc(fn, p)
		}
		if l.err = layInterfaces(); l.err != nil {
			return
		}
		l.dispatcher = purego.NewCallback(onEvent)
	})
	return l.err
}

// layInterfaces writes the protocol's wl_interface and wl_message structures
// into memory of its own, which stays.
func layInterfaces() error {
	const room = 256 << 10
	mem, err := unix.Mmap(-1, 0, room, unix.PROT_READ|unix.PROT_WRITE, unix.MAP_PRIVATE|unix.MAP_ANON)
	if err != nil {
		return err
	}
	used := 0
	take := func(n int) []byte {
		used = (used + 7) &^ 7
		b := mem[used : used+n : used+n]
		used += n
		return b
	}
	addr := func(b []byte) uintptr { return uintptr(unsafe.Pointer(unsafe.SliceData(b))) }
	cstr := func(s string) uintptr { b := take(len(s) + 1); copy(b, s); return addr(b) }
	put := func(b []byte, off int, v uintptr) { *(*uintptr)(unsafe.Pointer(&b[off])) = v }
	put32 := func(b []byte, off, v int) { *(*int32)(unsafe.Pointer(&b[off])) = int32(v) }

	structs := map[string][]byte{}
	for _, i := range protocol {
		structs[i.name] = take(40)
		i.c = addr(structs[i.name])
	}
	messages := func(list []*message) uintptr {
		if len(list) == 0 {
			return 0
		}
		all := take(24 * len(list))
		for k, m := range list {
			m.parse()
			types := take(8 * max(len(m.args), 1))
			for a, t := range m.types {
				if i := ifaces[t]; i != nil {
					put(types, 8*a, i.c)
				}
			}
			put(all, 24*k, cstr(m.name))
			put(all, 24*k+8, cstr(m.sig))
			put(all, 24*k+16, addr(types))
		}
		return addr(all)
	}
	for _, i := range protocol {
		b := structs[i.name]
		put(b, 0, cstr(i.name))
		put32(b, 8, int(i.version))
		put32(b, 12, len(i.requests))
		put(b, 16, messages(i.requests))
		put32(b, 24, len(i.events))
		put(b, 32, messages(i.events))
	}
	return nil
}

// at makes a pointer of an address outside Go's memory.
func at(p uintptr) unsafe.Pointer { return *(*unsafe.Pointer)(unsafe.Pointer(&p)) }

// wlArray is struct wl_array.
type wlArray struct {
	size, alloc uintptr
	data        unsafe.Pointer
}

const flagDestroy = 1 // WL_MARSHAL_FLAG_DESTROY

// call sends a request over the real connection. Object arguments are proxies
// here, in objs by their place. It returns the new object of a request that
// makes one.
func call(proxy uintptr, version uint32, opcode int, m *message, args []arg, objs []uintptr) (uintptr, error) {
	m.parse()
	raw := make([]uint64, max(len(m.args), 1))
	keep := make([]any, 0, 2)
	made := uintptr(0)
	for i, t := range m.args {
		a := args[i]
		switch t {
		case 'o':
			raw[i] = uint64(objs[i])
		case 'n':
			made = ifaces[m.types[i]].c
		case 's':
			if !a.null {
				b := append(append([]byte(nil), a.b...), 0)
				keep = append(keep, b)
				raw[i] = uint64(uintptr(unsafe.Pointer(&b[0])))
			}
		case 'a':
			arr := &wlArray{size: uintptr(len(a.b)), alloc: uintptr(len(a.b)), data: unsafe.Pointer(unsafe.SliceData(a.b))}
			keep = append(keep, arr)
			raw[i] = uint64(uintptr(unsafe.Pointer(arr)))
		case 'h':
			raw[i] = uint64(uint32(a.fd))
		default:
			raw[i] = uint64(a.n)
		}
	}
	flags := uint32(0)
	if m.destructor {
		flags = flagDestroy
	}
	p := lib.marshal(proxy, uint32(opcode), made, version, flags, unsafe.Pointer(&raw[0]))
	keepAlive(keep)
	if made != 0 && p == 0 {
		return 0, errors.New("wlhost: " + m.name + " failed")
	}
	return p, nil
}

//go:noinline
func keepAlive([]any) {}

// bindGlobal is wl_registry.bind.
func bindGlobal(registry uintptr, name uint32, i *iface, version uint32) uintptr {
	raw := []uint64{uint64(name), uint64(*(*uintptr)(at(i.c))), uint64(version), 0}
	return lib.marshal(registry, 0, i.c, version, 0, unsafe.Pointer(&raw[0]))
}

// readEvent takes an event's arguments from libwayland. For objects, and new
// ones, objs has their proxies.
func readEvent(m *message, args uintptr) ([]arg, []uintptr) {
	m.parse()
	out, objs := make([]arg, len(m.args)), make([]uintptr, len(m.args))
	if len(m.args) == 0 {
		return out, objs
	}
	raw := unsafe.Slice((*uint64)(at(args)), len(m.args))
	for i, t := range m.args {
		switch t {
		case 'o', 'n':
			objs[i] = uintptr(raw[i])
		case 's':
			if out[i].null = raw[i] == 0; !out[i].null {
				p := (*byte)(at(uintptr(raw[i])))
				n := 0
				for *(*byte)(unsafe.Add(unsafe.Pointer(p), n)) != 0 {
					n++
				}
				out[i].b = append([]byte(nil), unsafe.Slice(p, n)...)
			}
		case 'a':
			if raw[i] != 0 {
				if a := (*wlArray)(at(uintptr(raw[i]))); a.size > 0 {
					out[i].b = append([]byte(nil), unsafe.Slice((*byte)(a.data), a.size)...)
				}
			}
		case 'h':
			out[i].fd = int(int32(raw[i]))
		default:
			out[i].n = uint32(raw[i])
		}
	}
	return out, objs
}
