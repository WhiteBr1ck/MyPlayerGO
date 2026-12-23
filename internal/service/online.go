package service

import (
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/danmaku"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subfind"
)

/* What the app reads from public services (film data and pictures, online
   subtitles, 弹幕) goes through the system's proxy, as a browser does. */

var onlineTransport = func() *http.Transport {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.Proxy = onlineProxy
	return tr
}()

func init() {
	subfind.UseTransport(onlineTransport)
	danmaku.UseTransport(onlineTransport)
}

func onlineClient(timeout time.Duration) *http.Client {
	return &http.Client{Timeout: timeout, Transport: onlineTransport}
}

// osProxy is the system's setting (tests swap it).
var osProxy = systemProxy

// onlineProxy follows the proxy environment variables, else the system's
// proxy. An address on the home network is reached directly, and so is
// everything when the system's setting can't be read.
func onlineProxy(r *http.Request) (*url.URL, error) {
	if u, err := http.ProxyFromEnvironment(r); u != nil || err != nil {
		return u, err
	}
	if homeHost(r.URL.Hostname()) {
		return nil, nil
	}
	u, err := osProxy(r.URL)
	if err != nil {
		return nil, nil
	}
	return u, nil
}

var sharedRange = netip.MustParsePrefix("100.64.0.0/10") // Tailscale and the like

// homeHost reports whether host is this computer or one on its network.
func homeHost(host string) bool {
	host = strings.ToLower(strings.TrimSuffix(host, "."))
	if ip := net.ParseIP(host); ip != nil {
		a, _ := netip.AddrFromSlice(ip)
		a = a.Unmap()
		return a.IsLoopback() || a.IsPrivate() || a.IsLinkLocalUnicast() || a.IsUnspecified() || sharedRange.Contains(a)
	}
	if !strings.Contains(host, ".") {
		return true
	}
	for _, s := range []string{".local", ".lan", ".home.arpa", ".localhost"} {
		if strings.HasSuffix(host, s) {
			return true
		}
	}
	return false
}
