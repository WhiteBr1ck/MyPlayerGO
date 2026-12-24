//go:build hosttest

package vfs

import (
	"net"
	"net/url"
	"sync"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// silentProxy passes connections on; freeze makes those open then go silent (no FIN, no RST),
// as after a change of network. New ones work.
type silentProxy struct {
	ln  net.Listener
	mu  sync.Mutex
	old []*bool
}

func newSilentProxy(t *testing.T, to string) *silentProxy {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	p := &silentProxy{ln: ln}
	go func() {
		for {
			a, err := ln.Accept()
			if err != nil {
				return
			}
			b, err := net.Dial("tcp", to)
			if err != nil {
				a.Close()
				continue
			}
			dead := new(bool)
			p.mu.Lock()
			p.old = append(p.old, dead)
			p.mu.Unlock()
			cp := func(d, s net.Conn) {
				buf := make([]byte, 64<<10)
				for {
					n, err := s.Read(buf)
					p.mu.Lock()
					gone := *dead
					p.mu.Unlock()
					if gone {
						if err != nil {
							return
						}
						continue
					}
					if n > 0 {
						d.Write(buf[:n])
					}
					if err != nil {
						d.Close()
						return
					}
				}
			}
			go cp(a, b)
			go cp(b, a)
		}
	}()
	return p
}
func (p *silentProxy) freeze() {
	p.mu.Lock()
	for _, d := range p.old {
		*d = true
	}
	p.mu.Unlock()
}

// Against the servers of ios/testlab: connections go silent, are dropped, and
// the next read is served over new ones.
func TestDropConnectionsLab(t *testing.T) {
	const film = "/测试/HDR/Test Jellyfin 4K HEVC HDR10 50M.mp4"
	for _, c := range []struct{ proto, to, path, prefix string }{
		{"SMB", "127.0.0.1:18445", "/media", "smb://127.0.0.1/media"},
		{"WebDAV", "127.0.0.1:18080", "/dav", ""},
		{"SFTP", "127.0.0.1:12022", "/media", ""},
		{"NFS", "127.0.0.1:12049", "/media", ""},
	} {
		t.Run(c.proto, func(t *testing.T) {
			if probe, err := net.DialTimeout("tcp", c.to, time.Second); err != nil {
				t.Skip("the lab doesn't run")
			} else {
				_ = probe.Close()
			}
			p := newSilentProxy(t, c.to)
			defer p.ln.Close()
			port := p.ln.Addr().(*net.TCPAddr).Port
			srv := store.MountServer{ID: "drop" + c.proto, Protocol: c.proto, Host: "127.0.0.1", Port: port, Path: c.path, Username: "test", Password: "test123"}
			addr := c.prefix + film
			switch c.proto {
			case "WebDAV":
				srv.Scheme = "http"
				addr = (&url.URL{Scheme: "http", Host: p.ln.Addr().String(), Path: c.path + film}).String()
			case "NFS":
				srv.MountPort = port
				addr = RemoteAddress(srv, film)
			case "SFTP":
				addr = RemoteAddress(srv, c.path+film)
			}
			f, err := OpenHostFile(srv, addr, 4)
			if err != nil {
				t.Fatal(err)
			}
			defer f.Close()
			buf := make([]byte, 1000)
			if _, err := f.ReadAt(buf, 0); err != nil {
				t.Fatal(err)
			}
			time.Sleep(500 * time.Millisecond)
			p.freeze()
			// One read is already waiting on the dead connection.
			done := make(chan error, 1)
			go func() { _, err := f.ReadAt(buf, f.Size()-5<<20); done <- err }()
			time.Sleep(200 * time.Millisecond)
			t0 := time.Now()
			DropConnections()
			select {
			case err := <-done:
				t.Logf("back after %.2f s, %v", time.Since(t0).Seconds(), err)
				if err != nil {
					t.Fail()
				}
			case <-time.After(12 * time.Second):
				t.Fatal("still hanging")
			}
		})
	}
}
