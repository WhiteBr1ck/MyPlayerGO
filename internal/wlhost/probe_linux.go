package wlhost

import (
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"time"

	"golang.org/x/sys/unix"
)

// needed is what the picture's surface takes, with the version.
var needed = map[string]uint32{
	"wl_compositor": 4, "wl_subcompositor": 1, "wl_output": 2, "wp_viewporter": 1,
	"wp_presentation": 1, "wl_shm": 1, "wp_color_manager_v1": 1,
}

// Of color-management-v1's transfer_function and primaries.
const (
	tfPQ       = 11
	tfHLG      = 13
	primBT2020 = 6
)

// Screen is what a compositor says about the colours of a screen.
type Screen struct {
	Transfer  uint32 // tfPQ, …
	Primaries uint32 // primBT2020, …
	Peak      uint32 // cd/m²
	Reference uint32 // the white of ordinary windows, cd/m²
}

// HDR: a screen that is in its HDR mode, not one that only could be. KWin
// describes the space it blends in, gamma 2.2 in later versions: such a
// screen shows by its BT.2020 and a peak above any it gives an SDR one.
func (s Screen) HDR() bool {
	return s.Transfer == tfPQ || s.Transfer == tfHLG || (s.Primaries == primBT2020 && s.Peak >= 300 && s.Peak > s.Reference)
}

// Screens asks the compositor of this session about its screens, over a
// connection of its own. An error means it lacks what HDR takes.
func Screens() ([]Screen, error) {
	sock := os.Getenv("WAYLAND_DISPLAY")
	if sock == "" {
		return nil, errors.New("not on Wayland")
	}
	if !filepath.IsAbs(sock) {
		sock = filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), sock)
	}
	conn, err := net.DialUnix("unix", nil, &net.UnixAddr{Name: sock, Net: "unix"})
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(2 * time.Second))
	p := &prober{in: inbox{conn: conn}, objects: map[uint32]*iface{1: ifaces["wl_display"]}, last: 1, infos: map[uint32]*Screen{}, descs: map[uint32]bool{}, features: map[uint32]bool{}, transfers: map[uint32]bool{}}
	defer p.in.close()
	return p.run()
}

type prober struct {
	in        inbox
	objects   map[uint32]*iface
	last      uint32
	globals   []global
	descs     map[uint32]bool
	infos     map[uint32]*Screen
	features  map[uint32]bool
	transfers map[uint32]bool
	open      int // answers still to come
	screens   []Screen
}

// ask sends a request; a new object gets the next id, which is returned.
func (p *prober) ask(id uint32, request string, args ...arg) (uint32, error) {
	_, op, m := find(p.objects[id].name, request)
	m.parse()
	made := uint32(0)
	for i, t := range m.args {
		if t == 'n' {
			p.last++
			made = p.last
			args = append(args[:i:i], append([]arg{num(made)}, args[i:]...)...)
			if m.types != nil && m.types[i] != "" {
				p.objects[made] = ifaces[m.types[i]]
			}
		}
	}
	b, _ := encode(nil, nil, id, op, m, args)
	return made, send(p.in.conn, b, nil)
}

func (p *prober) bind(registry uint32, g global) (uint32, error) {
	id, err := p.ask(registry, "bind", num(g.name), str(g.iface.name), num(min(g.version, g.iface.version)))
	p.objects[id] = g.iface
	return id, err
}

// sync has the events of everything asked so far read.
func (p *prober) sync() error {
	cb, err := p.ask(1, "sync")
	for err == nil {
		var id uint32
		if id, err = p.event(); id == cb {
			return err
		}
	}
	return err
}

func (p *prober) run() ([]Screen, error) {
	registry, err := p.ask(1, "get_registry")
	if err != nil {
		return nil, err
	}
	if err := p.sync(); err != nil {
		return nil, err
	}
	have := map[string]global{}
	for _, g := range p.globals {
		have[g.iface.name] = g
	}
	for name, version := range needed {
		if g, ok := have[name]; !ok || g.version < version {
			return nil, fmt.Errorf("the compositor lacks %s", name)
		}
	}
	manager, err := p.bind(registry, have["wp_color_manager_v1"])
	if err != nil {
		return nil, err
	}
	for _, g := range p.globals {
		if g.iface.name != "wl_output" {
			continue
		}
		out, err := p.bind(registry, g)
		if err != nil {
			return nil, err
		}
		cm, err := p.ask(manager, "get_output", num(out))
		if err != nil {
			return nil, err
		}
		if _, err = p.ask(cm, "get_image_description"); err != nil {
			return nil, err
		}
		p.open++
	}
	if err := p.sync(); err != nil {
		return nil, err
	}
	if !p.features[1] || !p.transfers[tfPQ] {
		return nil, errors.New("the compositor takes no PQ picture")
	}
	for p.open > 0 {
		if _, err := p.event(); err != nil {
			return nil, err
		}
	}
	return p.screens, nil
}

// event reads one event and returns whose it was.
func (p *prober) event() (uint32, error) {
	id, op, body, err := p.in.next()
	if err != nil {
		return 0, err
	}
	i := p.objects[id]
	if i == nil || op >= len(i.events) {
		return 0, errShort
	}
	m := i.events[op]
	a, err := decode(m, body, p.in.takeFD)
	if err != nil {
		return 0, err
	}
	switch i.name + "." + m.name {
	case "wl_display.error":
		return 0, fmt.Errorf("the compositor: %s", a[2].b)
	case "wl_registry.global":
		if g := ifaces[string(a[1].b)]; g != nil {
			p.globals = append(p.globals, global{a[0].n, g, a[2].n})
		}
	case "wp_color_manager_v1.supported_feature":
		p.features[a[0].n] = true
	case "wp_color_manager_v1.supported_tf_named":
		p.transfers[a[0].n] = true
	case "wp_image_description_v1.failed":
		p.open--
	case "wp_image_description_v1.ready", "wp_image_description_v1.ready2":
		info, err := p.ask(id, "get_information")
		if err != nil {
			return 0, err
		}
		p.infos[info] = &Screen{}
	case "wp_image_description_info_v1.primaries_named":
		p.infos[id].Primaries = a[0].n
	case "wp_image_description_info_v1.tf_named":
		p.infos[id].Transfer = a[0].n
	case "wp_image_description_info_v1.luminances":
		p.infos[id].Reference = a[2].n
	case "wp_image_description_info_v1.target_luminance":
		p.infos[id].Peak = a[1].n
	case "wp_image_description_info_v1.icc_file":
		_ = unix.Close(a[0].fd)
	case "wp_image_description_info_v1.done":
		p.screens = append(p.screens, *p.infos[id])
		p.open--
	}
	return id, nil
}
