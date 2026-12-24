//go:build windows

package proxy

import (
	"net/http"
	"net/url"

	"github.com/egoist/mygo/netproxy"
	"golang.org/x/sys/windows/registry"
)

// systemProxy reads the Internet Options. A setup script (PAC) is left to
// WinHTTP; without one it isn't asked: it would look for one on the network.
func systemProxy(target *url.URL) (*url.URL, error) {
	k, err := registry.OpenKey(registry.CURRENT_USER, `Software\Microsoft\Windows\CurrentVersion\Internet Settings`, registry.QUERY_VALUE)
	if err != nil {
		return nil, nil
	}
	defer k.Close()
	if script, _, _ := k.GetStringValue("AutoConfigURL"); script != "" && target != nil {
		return netproxy.Proxy(&http.Request{URL: target})
	}
	if on, _, err := k.GetIntegerValue("ProxyEnable"); err != nil || on == 0 {
		return nil, nil
	}
	server, _, _ := k.GetStringValue("ProxyServer")
	bypass, _, _ := k.GetStringValue("ProxyOverride")
	return pickProxy(server, bypass, target), nil
}
