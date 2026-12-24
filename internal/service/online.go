package service

import (
	"net/http"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/danmaku"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subfind"
)

/* What the app reads from public services (film data and pictures, online
   subtitles, 弹幕) goes the way package proxy says: by default
   through the system's proxy, as a browser does. */

var onlineTransport = func() *http.Transport {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.Proxy = proxy.Public
	return tr
}()

func init() {
	subfind.UseTransport(onlineTransport)
	danmaku.UseTransport(onlineTransport)
}

func onlineClient(timeout time.Duration) *http.Client {
	return &http.Client{Timeout: timeout, Transport: onlineTransport}
}
