//go:build ios || hosttest

package vfs

import (
	"context"
	"net"
	"net/http"
	"slices"
	"sync"
)

// Connections after a change of network or a suspension: the phone's address
// is another one, the old connections are dead, and nothing says so. A read
// on one would wait half a minute, or for ever.

var streamConns = struct {
	sync.Mutex
	m map[*streamConn]struct{}
}{m: map[*streamConn]struct{}{}}

type streamConn struct{ net.Conn }

func (c *streamConn) Close() error {
	streamConns.Lock()
	delete(streamConns.m, c)
	streamConns.Unlock()
	return c.Conn.Close()
}

func init() {
	for _, c := range []*http.Client{streamStrict, streamInsecure, httpStrict, httpInsecure} {
		t, ok := c.Transport.(*http.Transport)
		if !ok || t.DialContext == nil {
			continue
		}
		dial := t.DialContext
		t.DialContext = func(ctx context.Context, network, addr string) (net.Conn, error) {
			raw, err := dial(ctx, network, addr)
			if err != nil {
				return nil, err
			}
			s := &streamConn{raw}
			streamConns.Lock()
			streamConns.m[s] = struct{}{}
			streamConns.Unlock()
			return s, nil
		}
	}
}

// DropConnections closes every connection to servers. Reads under way fail
// at once, and go on over new ones.
func DropConnections() {
	smbPool.Lock()
	var shares []*smbConn
	for _, c := range smbPool.m {
		if !c.broken {
			shares = append(shares, c)
		}
	}
	smbPool.Unlock()
	for _, c := range shares {
		c.kill()
	}

	rfsPool.Lock()
	var pooled []*rfsEntry
	for k, l := range rfsPool.m {
		pooled = append(pooled, l...)
		// FTP's that nobody holds go at once: a folder tries only twice, and
		// must not be given one dead connection after the other.
		rfsPool.m[k] = slices.DeleteFunc(slices.Clone(l), func(e *rfsEntry) bool {
			if e.shared || e.busy {
				return false
			}
			e.broken = true
			return true
		})
	}
	rfsPool.Unlock()
	for _, e := range pooled {
		// The transport first: SFTP's own goodbye waits for the server.
		if s, ok := e.c.(*sftpConn); ok {
			go s.ssh.Close()
		}
		if e.shared {
			rfsDrop(e)
		} else {
			go e.c.Close() // whoever holds it sees it fail, and drops it
		}
	}
	rfsHandles.Lock()
	var open []*rfsHandle
	for _, h := range rfsHandles.m {
		open = append(open, h)
	}
	rfsHandles.Unlock()
	for _, h := range open {
		go func() {
			if o, _ := h.current(); o != nil {
				o.kill()
			}
		}()
	}

	streamConns.Lock()
	var streams []*streamConn
	for c := range streamConns.m {
		streams = append(streams, c)
	}
	streamConns.Unlock()
	for _, c := range streams {
		_ = c.Close()
	}
}
