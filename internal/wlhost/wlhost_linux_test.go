package wlhost

import (
	"net"
	"path/filepath"
	"testing"
)

func TestWire(t *testing.T) {
	m := &message{sig: "2u?osah"}
	in := []arg{num(7), num(0), str("屏幕"), words(1, 2), {fd: 42}}
	b, fds := encode(nil, nil, 9, 3, m, in)
	if len(b)%4 != 0 || len(fds) != 1 || fds[0] != 42 || m.since != 2 {
		t.Fatalf("%d bytes, fds %v, since %d", len(b), fds, m.since)
	}
	out, err := decode(m, b[8:], func() (int, bool) { return 42, true })
	if err != nil || out[0].n != 7 || string(out[2].b) != "屏幕" || len(out[3].b) != 8 || out[4].fd != 42 {
		t.Fatalf("%+v %v", out, err)
	}
	for n := range len(b) - 8 {
		if _, err := decode(m, b[8:8+n], func() (int, bool) { return 0, true }); err == nil && n < len(b)-8 {
			t.Fatalf("a message cut to %d bytes was taken", n)
		}
	}
	null, _ := encode(nil, nil, 1, 0, &message{sig: "?s"}, []arg{{null: true}})
	if out, err := decode(&message{sig: "?s"}, null[8:], nil); err != nil || !out[0].null {
		t.Fatalf("null string: %+v %v", out, err)
	}
}

func TestProtocolTables(t *testing.T) {
	for name := range offered {
		if ifaces[name] == nil {
			t.Errorf("%s is offered but not described", name)
		}
	}
	for _, i := range protocol {
		for _, m := range append(append([]*message(nil), i.requests...), i.events...) {
			m.parse()
			if m.types != nil && len(m.types) != len(m.args) && m.name != "bind" {
				t.Errorf("%s.%s: %d types for %d arguments", i.name, m.name, len(m.types), len(m.args))
			}
		}
	}
}

func TestHDR(t *testing.T) {
	for _, c := range []struct {
		name string
		s    Screen
		want bool
	}{
		{"GNOME in HDR", Screen{Transfer: tfPQ, Primaries: primBT2020, Reference: 203}, true},
		{"KDE in HDR, 6.3", Screen{Transfer: tfPQ, Primaries: primBT2020, Peak: 1000, Reference: 203}, true},
		{"KDE in HDR, later", Screen{Transfer: 2, Primaries: primBT2020, Peak: 800, Reference: 203}, true},
		{"SDR", Screen{Transfer: 9, Primaries: 1, Reference: 80}, false},
		{"KDE, dimmed SDR", Screen{Transfer: 2, Primaries: 1, Peak: 200, Reference: 102}, false},
		{"KDE, SDR laptop with headroom", Screen{Transfer: 2, Primaries: 1, Peak: 600, Reference: 200}, false},
		{"KDE, wide gamut without HDR", Screen{Transfer: 2, Primaries: primBT2020, Peak: 200, Reference: 102}, false},
	} {
		if got := c.s.HDR(); got != c.want {
			t.Errorf("%s: %v", c.name, got)
		}
	}
}

func TestBroken(t *testing.T) {
	fixed := func(n int32) arg { return num(uint32(n * 256)) }
	for _, c := range []struct {
		iface, request string
		args           []arg
		want           bool
	}{
		{"wp_viewport", "set_destination", []arg{num(0), num(0)}, true},
		{"wp_viewport", "set_destination", []arg{num(^uint32(0)), num(^uint32(0))}, false}, // unset
		{"wp_viewport", "set_destination", []arg{num(1280), num(720)}, false},
		{"wp_viewport", "set_source", []arg{fixed(-1), fixed(-1), fixed(-1), fixed(-1)}, false},
		{"wp_viewport", "set_source", []arg{fixed(0), fixed(0), fixed(0), fixed(9)}, true},
		{"wl_surface", "set_buffer_scale", []arg{num(0)}, true},
		{"wl_surface", "commit", nil, false},
	} {
		if got := broken(c.iface, c.request, c.args); got != c.want {
			t.Errorf("%s.%s: %v", c.iface, c.request, got)
		}
	}
}

// compositor answers a prober as one with a single screen would.
func compositor(t *testing.T, globals []string, transfer, primaries uint32) {
	dir := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", dir)
	t.Setenv("WAYLAND_DISPLAY", "wayland-7")
	ln, err := net.ListenUnix("unix", &net.UnixAddr{Name: filepath.Join(dir, "wayland-7"), Net: "unix"})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	go func() {
		conn, err := ln.AcceptUnix()
		if err != nil {
			return
		}
		defer conn.Close()
		in := &inbox{conn: conn}
		objects := map[uint32]*iface{1: ifaces["wl_display"]}
		tell := func(id uint32, event string, args ...arg) {
			for op, m := range objects[id].events {
				if m.name == event {
					b, _ := encode(nil, nil, id, op, m, args)
					_ = send(conn, b, nil)
				}
			}
		}
		for {
			id, op, body, err := in.next()
			if err != nil {
				return
			}
			m := objects[id].requests[op]
			a, err := decode(m, body, in.takeFD)
			if err != nil {
				t.Error(err)
				return
			}
			switch m.name {
			case "sync":
				objects[a[0].n] = ifaces["wl_callback"]
				tell(a[0].n, "done", num(0))
			case "get_registry":
				objects[a[0].n] = ifaces["wl_registry"]
				for n, g := range globals {
					tell(a[0].n, "global", num(uint32(n)), str(g), num(ifaces[g].version))
				}
			case "bind":
				objects[a[3].n] = ifaces[string(a[1].b)]
				if string(a[1].b) == "wp_color_manager_v1" {
					tell(a[3].n, "supported_feature", num(1))
					tell(a[3].n, "supported_tf_named", num(tfPQ))
				}
			case "get_output":
				objects[a[0].n] = ifaces["wp_color_management_output_v1"]
			case "get_image_description":
				objects[a[0].n] = ifaces["wp_image_description_v1"]
				tell(a[0].n, "ready", num(1))
			case "get_information":
				objects[a[0].n] = ifaces["wp_image_description_info_v1"]
				tell(a[0].n, "tf_named", num(transfer))
				tell(a[0].n, "primaries_named", num(primaries))
				tell(a[0].n, "luminances", num(50), num(10000), num(203))
				tell(a[0].n, "target_luminance", num(50), num(1000))
				tell(a[0].n, "done")
			}
		}
	}()
}

func TestScreens(t *testing.T) {
	var all []string
	for name := range needed {
		all = append(all, name)
	}
	compositor(t, all, tfPQ, primBT2020)
	got, err := Screens()
	if want := (Screen{Transfer: tfPQ, Primaries: primBT2020, Peak: 1000, Reference: 203}); err != nil || len(got) != 1 || got[0] != want {
		t.Fatalf("%+v %v", got, err)
	}
	compositor(t, []string{"wl_compositor", "wl_output"}, 0, 0)
	if _, err := Screens(); err == nil {
		t.Fatal("a compositor without colour management was taken")
	}
	t.Setenv("WAYLAND_DISPLAY", "")
	if _, err := Screens(); err == nil {
		t.Fatal("no compositor was taken")
	}
}
