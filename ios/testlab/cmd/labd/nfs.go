package main

import (
	"context"
	"log"
	"net"
	"os"
	"time"

	"github.com/go-git/go-billy/v5"
	"github.com/go-git/go-billy/v5/osfs"
	nfs "github.com/willscott/go-nfs"
	nfshelper "github.com/willscott/go-nfs/helpers"
)

// exportOnly knows one export; NFS and MOUNT answer on the same port.
type exportOnly struct {
	nfs.Handler
	export string
}

func (h exportOnly) Mount(ctx context.Context, c net.Conn, req nfs.MountRequest) (nfs.MountStatus, billy.Filesystem, []nfs.AuthFlavor) {
	st, fsys, auths := h.Handler.Mount(ctx, c, req)
	if string(req.Dirpath) != h.export {
		st = nfs.MountStatusErrNoEnt // go-nfs still wants the file system here
	}
	return st, fsys, auths
}

// changeable accepts a client's owner and mode and leaves the file alone.
type changeable struct{ billy.Filesystem }

func (changeable) Chmod(string, os.FileMode) error            { return nil }
func (changeable) Lchown(string, int, int) error              { return nil }
func (changeable) Chown(string, int, int) error               { return nil }
func (changeable) Chtimes(string, time.Time, time.Time) error { return nil }

func serveNFS(g *gate, media, export string) error {
	fsys := changeable{osfs.New(media, osfs.WithBoundOS())}
	// Handles are forgotten beyond the limit: more than the library's files.
	h := nfshelper.NewCachingHandler(exportOnly{nfshelper.NewNullAuthHandler(fsys), export}, 1<<16)
	go func() { log.Printf("nfs ended: %v", nfs.Serve(g, h)) }()
	return nil
}
