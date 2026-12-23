//go:build linux

package service

import (
	"net/http"
	"net/url"

	"github.com/egoist/mygo/netproxy"
)

// systemProxy asks GIO: GNOME's and KDE's settings, or the desktop portal.
func systemProxy(target *url.URL) (*url.URL, error) {
	if target == nil {
		return nil, nil
	}
	return netproxy.Proxy(&http.Request{URL: target})
}
