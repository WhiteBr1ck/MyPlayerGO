package wlhost

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"net"
	"sync"

	"golang.org/x/sys/unix"
)

// iface and message describe the protocol, as in Wayland's own files
// (protocol_linux.go). A signature has a letter for each argument, with the
// version that brought the message in front and ? before what may be null.
type iface struct {
	name             string
	version          uint32
	requests, events []*message
	c                uintptr // its wl_interface (libwayland_linux.go)
}

type message struct {
	name, sig  string
	types      []string
	destructor bool

	parsed sync.Once
	since  uint32
	args   []byte
}

func (m *message) parse() {
	m.parsed.Do(func() {
		m.since = 1
		n := uint32(0)
		for i := 0; i < len(m.sig); i++ {
			switch c := m.sig[i]; {
			case c >= '0' && c <= '9':
				n = n*10 + uint32(c-'0')
			case c != '?':
				m.args = append(m.args, c)
			}
		}
		if n > 0 {
			m.since = n
		}
	})
}

var ifaces = func() map[string]*iface {
	m := make(map[string]*iface, len(protocol))
	for _, i := range protocol {
		m[i.name] = i
	}
	return m
}()

// arg is one argument of a message: a number, object id or new id in n, the
// bytes of a string (without its closing zero) or an array in b.
type arg struct {
	n    uint32
	b    []byte
	null bool // a null string
	fd   int
}

func num(n uint32) arg { return arg{n: n} }
func str(s string) arg { return arg{b: []byte(s)} }
func words(w ...uint32) arg {
	var b []byte
	for _, v := range w {
		b = binary.NativeEndian.AppendUint32(b, v)
	}
	return arg{b: b}
}

var errShort = errors.New("wlhost: broken message")

// decode reads the arguments of a message's body. File descriptors come from
// takeFD, in order.
func decode(m *message, body []byte, takeFD func() (int, bool)) ([]arg, error) {
	m.parse()
	out := make([]arg, 0, len(m.args))
	word := func() (uint32, bool) {
		if len(body) < 4 {
			return 0, false
		}
		v := binary.NativeEndian.Uint32(body)
		body = body[4:]
		return v, true
	}
	for _, t := range m.args {
		if t == 'h' {
			fd, ok := takeFD()
			if !ok {
				return out, errShort
			}
			out = append(out, arg{fd: fd})
			continue
		}
		v, ok := word()
		if !ok {
			return out, errShort
		}
		if t != 's' && t != 'a' {
			out = append(out, arg{n: v})
			continue
		}
		if v > math.MaxUint16 || int(v+3)&^3 > len(body) {
			return out, errShort
		}
		a := arg{b: body[:v:v]}
		body = body[(v+3)&^3:]
		if t == 's' {
			if a.null = v == 0; !a.null {
				a.b = a.b[:v-1]
			}
		}
		out = append(out, a)
	}
	return out, nil
}

// encode appends a message to buf, and its file descriptors to fds.
func encode(buf []byte, fds []int, id uint32, opcode int, m *message, args []arg) ([]byte, []int) {
	m.parse()
	start := len(buf)
	buf = binary.NativeEndian.AppendUint32(buf, id)
	buf = append(buf, 0, 0, 0, 0)
	for i, t := range m.args {
		a := args[i]
		switch t {
		case 'h':
			fds = append(fds, a.fd)
		case 's', 'a':
			b := a.b
			if t == 's' {
				if a.null {
					buf = append(buf, 0, 0, 0, 0)
					continue
				}
				b = append(b[:len(b):len(b)], 0)
			}
			buf = binary.NativeEndian.AppendUint32(buf, uint32(len(b)))
			buf = append(buf, b...)
			for (len(buf)-start)%4 != 0 {
				buf = append(buf, 0)
			}
		default:
			buf = binary.NativeEndian.AppendUint32(buf, a.n)
		}
	}
	binary.NativeEndian.PutUint32(buf[start+4:], uint32(len(buf)-start)<<16|uint32(opcode))
	return buf, fds
}

// inbox reads whole messages from a connection.
type inbox struct {
	conn *net.UnixConn
	buf  []byte
	fds  []int
	tmp  [16384]byte
	oob  [4096]byte
}

// next returns the next message; its body is good until the call after it.
func (r *inbox) next() (id uint32, opcode int, body []byte, err error) {
	for {
		if len(r.buf) >= 8 {
			h := binary.NativeEndian.Uint32(r.buf[4:])
			size := int(h >> 16)
			if size < 8 || size%4 != 0 {
				return 0, 0, nil, errShort
			}
			if len(r.buf) >= size {
				id, body = binary.NativeEndian.Uint32(r.buf), r.buf[8:size]
				r.buf = r.buf[size:]
				return id, int(h & 0xffff), body, nil
			}
		}
		n, oobn, _, _, err := r.conn.ReadMsgUnix(r.tmp[:], r.oob[:])
		if oobn > 0 {
			if msgs, perr := unix.ParseSocketControlMessage(r.oob[:oobn]); perr == nil {
				for i := range msgs {
					if fds, ferr := unix.ParseUnixRights(&msgs[i]); ferr == nil {
						r.fds = append(r.fds, fds...)
					}
				}
			}
		}
		if err != nil {
			return 0, 0, nil, err
		}
		if n == 0 {
			return 0, 0, nil, net.ErrClosed
		}
		r.buf = append(append([]byte(nil), r.buf...), r.tmp[:n]...)
	}
}

func (r *inbox) takeFD() (int, bool) {
	if len(r.fds) == 0 {
		return -1, false
	}
	fd := r.fds[0]
	r.fds = r.fds[1:]
	return fd, true
}

func (r *inbox) close() {
	for _, fd := range r.fds {
		_ = unix.Close(fd)
	}
	r.fds = nil
}

// send writes bytes with the file descriptors that belong to them.
func send(conn *net.UnixConn, b []byte, fds []int) error {
	for first := true; len(b) > 0 || first; first = false {
		// 28 is as many as libwayland takes at once.
		k, n := min(len(fds), 28), len(b)
		if k < len(fds) {
			n = min(n, 4)
		}
		var oob []byte
		if k > 0 {
			oob = unix.UnixRights(fds[:k]...)
		}
		w, _, err := conn.WriteMsgUnix(b[:n], oob, nil)
		if err != nil {
			return err
		}
		b, fds = b[w:], fds[k:]
		if len(b) == 0 && len(fds) > 0 {
			return fmt.Errorf("wlhost: %d descriptors left", len(fds))
		}
	}
	return nil
}
