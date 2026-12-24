//go:build darwin

package proxy

import (
	"net/http"
	"net/url"

	"github.com/egoist/mygo/netproxy"
)

func systemProxy(target *url.URL) (*url.URL, error) {
	if target == nil {
		return nil, nil
	}
	return netproxy.Proxy(&http.Request{URL: target})
}
