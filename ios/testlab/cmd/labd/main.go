// Command labd is the iOS test lab's servers in one process: WebDAV, NFS,
// SFTP and FTP on the media folder, an IPTV provider, a 弹弹play look-alike
// and a small Plex look-alike, with a gate in front of each (and of the SMB
// and Jellyfin servers, which are processes of their own) that can make it
// vanish, hang or go slow. Everything listens on 127.0.0.1 only.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"golang.org/x/net/webdav"
)

const (
	user = "test"
	pass = "test123"
)

// The lab's ports. Keep in step with lab.sh and TESTMEDIA.md.
const (
	portControl  = 18700
	portSMB      = 18445 // impacket itself on 18446
	portDAV      = 18080
	portNFS      = 12049
	portSFTP     = 12022
	portFTP      = 12021
	portJellyfin = 18096 // Jellyfin itself on 18097
	portEmby     = 18196 // Emby itself on 18197
	portPlex     = 13240
	portIPTV     = 18800
	portDanmaku  = 18900
)

func addr(port int) string { return net.JoinHostPort("127.0.0.1", strconv.Itoa(port)) }

type server struct {
	name  string
	port  int
	start func(*gate) error
}

func main() {
	lab := flag.String("lab", "", "the lab folder")
	flag.Parse()
	if *lab == "" {
		log.Fatal("-lab is needed")
	}
	media := filepath.Join(*lab, "media")
	root, err := os.OpenRoot(media)
	if err != nil {
		log.Fatal(err)
	}

	servers := []server{
		{"webdav", portDAV, func(g *gate) error { return serveDAV(g, media) }},
		{"nfs", portNFS, func(g *gate) error { return serveNFS(g, media, "/media") }},
		{"sftp", portSFTP, func(g *gate) error { return serveSFTP(g, root, filepath.Join(*lab, "keys")) }},
		{"ftp", portFTP, func(g *gate) error { return serveFTP(g, root) }},
	}
	servers = append(servers, moreServers(*lab, media)...)
	for _, s := range servers {
		g, err := newGate(s.name, addr(s.port))
		if err != nil {
			log.Fatal(err)
		}
		if err := s.start(g); err != nil {
			log.Fatalf("%s: %v", s.name, err)
		}
	}
	for _, p := range []struct {
		name     string
		port, up int
	}{{"smb", portSMB, portSMB + 1}, {"jellyfin", portJellyfin, portJellyfin + 1}, {"emby", portEmby, portEmby + 1}} {
		if err := proxy(p.name, addr(p.port), addr(p.up)); err != nil {
			log.Fatal(err)
		}
	}
	ln, err := listenLoopback(addr(portControl))
	if err != nil {
		log.Fatal(err)
	}
	log.Print("ready")
	log.Fatal(http.Serve(ln, control()))
}

// control is the lab's own address: /fail?proto=&mode=&kbps= and /status.
func control() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/fail", func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		kbps, _ := strconv.Atoi(q.Get("kbps"))
		names := strings.Split(q.Get("proto"), ",")
		if q.Get("proto") == "all" {
			names = gateNames()
		}
		for _, n := range names {
			g := gateOf(n)
			if g == nil {
				http.Error(w, "proto is all or one of "+strings.Join(gateNames(), ", "), http.StatusBadRequest)
				return
			}
			if err := g.set(q.Get("mode"), kbps); err != nil {
				http.Error(w, err.Error(), http.StatusBadRequest)
				return
			}
		}
		fmt.Fprintln(w, "ok")
	})
	mux.HandleFunc("/status", func(w http.ResponseWriter, r *http.Request) {
		type row struct {
			Name  string `json:"name"`
			Addr  string `json:"addr"`
			Mode  string `json:"mode"`
			Kbps  int    `json:"kbps,omitempty"`
			Conns int    `json:"connections"`
			Total int    `json:"connectionsSoFar"`
			Sent  int64  `json:"bytesSent"`
		}
		var out []row
		for _, n := range gateNames() {
			g := gateOf(n)
			g.mu.Lock()
			out = append(out, row{n, g.addr, g.mode, g.kbps, len(g.conns), g.total, g.sent})
			g.mu.Unlock()
		}
		w.Header().Set("Content-Type", "application/json")
		e := json.NewEncoder(w)
		e.SetIndent("", "  ")
		_ = e.Encode(out)
	})
	return mux
}

func serveHTTP(g *gate, h http.Handler) error {
	go func() { log.Printf("%s ended: %v", g.name, http.Serve(g, h)) }()
	return nil
}

func serveDAV(g *gate, media string) error {
	h := &webdav.Handler{Prefix: "/dav", FileSystem: webdav.Dir(media), LockSystem: webdav.NewMemLS()}
	return serveHTTP(g, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if u, p, ok := r.BasicAuth(); !ok || u != user || p != pass {
			w.Header().Set("WWW-Authenticate", `Basic realm="lab"`)
			http.Error(w, "sign in", http.StatusUnauthorized)
			return
		}
		h.ServeHTTP(w, r)
	}))
}
