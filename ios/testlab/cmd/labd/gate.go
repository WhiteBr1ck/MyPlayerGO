package main

import (
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"sort"
	"sync"
	"time"
)

// A gate stands between a server and its clients: it is the net.Listener
// the server accepts from, and makes the server vanish, hang or go slow
// while it runs.
//
//	ok    as fast as it goes
//	slow  what the server sends is held to kbps (kilobits per second,
//	      all connections together)
//	hang  connections stay open and accepted, nothing moves
//	drop  connections are closed, new ones refused
//	cut   connections are closed once, new ones welcome (mode stays ok)
type gate struct {
	name, addr string
	accepted   chan net.Conn

	mu    sync.Mutex
	cond  *sync.Cond
	mode  string
	kbps  int
	next  time.Time // when the next byte may go (slow)
	ln    net.Listener
	conns map[*gateConn]bool
	total int
	sent  int64
}

var gates = struct {
	sync.Mutex
	m map[string]*gate
}{m: map[string]*gate{}}

func newGate(name, addr string) (*gate, error) {
	g := &gate{name: name, addr: addr, mode: "ok", accepted: make(chan net.Conn), conns: map[*gateConn]bool{}}
	g.cond = sync.NewCond(&g.mu)
	if err := g.open(); err != nil {
		return nil, fmt.Errorf("%s: %w", name, err)
	}
	gates.Lock()
	gates.m[name] = g
	gates.Unlock()
	return g, nil
}

func gateNames() []string {
	gates.Lock()
	defer gates.Unlock()
	var l []string
	for n := range gates.m {
		l = append(l, n)
	}
	sort.Strings(l)
	return l
}

func gateOf(name string) *gate {
	gates.Lock()
	defer gates.Unlock()
	return gates.m[name]
}

// listenLoopback is the only way labd listens: an address that other
// machines could reach is refused.
func listenLoopback(addr string) (net.Listener, error) {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return nil, err
	}
	if ip := net.ParseIP(host); ip == nil || !ip.IsLoopback() {
		return nil, fmt.Errorf("%q is not a loopback address: the lab never listens on the network", addr)
	}
	return net.Listen("tcp", addr)
}

// open listens; mu not held.
func (g *gate) open() error {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.ln != nil {
		return nil
	}
	ln, err := listenLoopback(g.addr)
	if err != nil {
		return err
	}
	g.ln = ln
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				if errors.Is(err, net.ErrClosed) {
					return
				}
				time.Sleep(50 * time.Millisecond)
				continue
			}
			g.accepted <- g.wrap(c)
		}
	}()
	return nil
}

func (g *gate) set(mode string, kbps int) error {
	switch mode {
	case "ok", "hang", "cut":
	case "slow":
		if kbps <= 0 {
			return errors.New("slow needs kbps")
		}
	case "drop":
	default:
		return errors.New("mode is ok, slow, hang, drop or cut")
	}
	g.mu.Lock()
	var closing []*gateConn
	if mode == "drop" || mode == "cut" {
		for c := range g.conns {
			closing = append(closing, c)
		}
	}
	if mode == "drop" && g.ln != nil {
		_ = g.ln.Close()
		g.ln = nil
	}
	g.mode, g.kbps, g.next = mode, kbps, time.Time{}
	if mode == "cut" {
		g.mode = "ok"
	}
	g.cond.Broadcast()
	g.mu.Unlock()
	for _, c := range closing {
		_ = c.Close()
	}
	log.Printf("gate %s: %s %d", g.name, mode, kbps)
	if mode != "drop" {
		return g.open()
	}
	return nil
}

// The net.Listener side. Close is never called while the lab runs.
func (g *gate) Accept() (net.Conn, error) { return <-g.accepted, nil }
func (g *gate) Close() error              { return nil }
func (g *gate) Addr() net.Addr            { return gateAddr(g.addr) }

type gateAddr string

func (gateAddr) Network() string  { return "tcp" }
func (a gateAddr) String() string { return string(a) }

// wrap puts a connection of the server (an FTP data connection too) under
// the gate.
func (g *gate) wrap(c net.Conn) net.Conn {
	gc := &gateConn{Conn: c, g: g}
	g.mu.Lock()
	refuse := g.mode == "drop"
	g.conns[gc] = true
	g.total++
	g.mu.Unlock()
	if refuse {
		_ = gc.Close()
	}
	return gc
}

type gateConn struct {
	net.Conn
	g      *gate
	closed bool // g.mu
}

func (c *gateConn) Close() error {
	c.g.mu.Lock()
	c.closed = true
	delete(c.g.conns, c)
	c.g.cond.Broadcast()
	c.g.mu.Unlock()
	return c.Conn.Close()
}

// pass waits until n bytes may go; n 0 waits out a hang only.
func (c *gateConn) pass(n int) error {
	g := c.g
	g.mu.Lock()
	for g.mode == "hang" && !c.closed {
		g.cond.Wait()
	}
	if c.closed {
		g.mu.Unlock()
		return net.ErrClosed
	}
	var wait time.Duration
	if g.mode == "slow" && n > 0 {
		now := time.Now()
		if g.next.Before(now) {
			g.next = now
		}
		g.next = g.next.Add(time.Duration(float64(n*8) / float64(g.kbps) * float64(time.Millisecond)))
		wait = g.next.Sub(now)
	}
	g.sent += int64(n)
	g.mu.Unlock()
	if wait > 0 {
		time.Sleep(wait)
	}
	return nil
}

func (c *gateConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if perr := c.pass(0); perr != nil && err == nil {
		return 0, perr
	}
	return n, err
}

func (c *gateConn) Write(p []byte) (int, error) {
	done := 0
	for {
		c.g.mu.Lock()
		slow := c.g.mode == "slow"
		c.g.mu.Unlock()
		part := p[done:]
		if limit := 8 << 10; slow && len(part) > limit {
			part = part[:limit]
		} else if limit := 256 << 10; len(part) > limit {
			part = part[:limit]
		}
		if err := c.pass(len(part)); err != nil {
			return done, err
		}
		n, err := c.Conn.Write(part)
		done += n
		if err != nil || done >= len(p) {
			return done, err
		}
	}
}

// proxy puts a server of another process behind a gate.
func proxy(name, addr, upstream string) error {
	g, err := newGate(name, addr)
	if err != nil {
		return err
	}
	go func() {
		for {
			c, _ := g.Accept()
			go func() {
				defer c.Close()
				u, err := net.DialTimeout("tcp", upstream, 5*time.Second)
				if err != nil {
					return
				}
				defer u.Close()
				go func() {
					_, _ = io.Copy(u, struct{ io.Reader }{c})
					if t, ok := u.(*net.TCPConn); ok {
						_ = t.CloseWrite()
					}
				}()
				buf := make([]byte, 256<<10)
				_, _ = io.CopyBuffer(struct{ io.Writer }{c}, struct{ io.Reader }{u}, buf)
			}()
		}
	}()
	return nil
}
