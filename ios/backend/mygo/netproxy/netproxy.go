// Package netproxy stands in for mygo's: on iOS the system's proxy is read
// by the Swift side and handed over with Set.
package netproxy

import (
	"net/http"
	"net/url"
	"sync/atomic"
)

var current atomic.Pointer[url.URL]

// Set makes every request go through u (nil: directly).
func Set(u *url.URL) { current.Store(u) }

func Proxy(r *http.Request) (*url.URL, error) {
	if h := r.URL.Hostname(); h == "localhost" || h == "127.0.0.1" || h == "::1" {
		return nil, nil
	}
	return current.Load(), nil
}
