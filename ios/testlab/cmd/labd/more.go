package main

import (
	"encoding/json"
	"net/http"
)

// moreServers are the servers that don't serve the media folder as files.
func moreServers(lab, media string) []server {
	return []server{
		{"iptv", portIPTV, func(g *gate) error { return serveIPTV(g, lab) }},
		{"danmaku", portDanmaku, serveDanmaku},
		{"plex", portPlex, func(g *gate) error { return servePlex(g, media) }},
	}
}

func sendJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	_ = json.NewEncoder(w).Encode(v)
}
