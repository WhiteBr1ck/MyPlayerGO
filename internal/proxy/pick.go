package proxy

import (
	"net"
	"net/url"
	"path"
	"strings"
)

// pickProxy reads a ProxyServer value ("host:port" or
// "http=h:p;https=h:p;socks=h:p") for target, honouring ProxyOverride.
func pickProxy(server, bypass string, target *url.URL) *url.URL {
	host := target.Hostname()
	for _, b := range strings.Split(bypass, ";") {
		b = strings.TrimSpace(strings.ToLower(b))
		if b == "" {
			continue
		}
		if b == "<local>" {
			if !strings.Contains(host, ".") {
				return nil
			}
			continue
		}
		if ok, _ := path.Match(b, strings.ToLower(host)); ok {
			return nil
		}
	}
	server = strings.TrimSpace(server)
	if server == "" {
		return nil
	}
	pick, scheme := server, "http"
	if strings.Contains(server, "=") {
		pick = ""
		entries := map[string]string{}
		for _, part := range strings.Split(server, ";") {
			if k, v, ok := strings.Cut(strings.TrimSpace(part), "="); ok {
				entries[strings.ToLower(k)] = strings.TrimSpace(v)
			}
		}
		for _, k := range []string{target.Scheme, "https", "http"} {
			if v := entries[k]; v != "" {
				pick = v
				break
			}
		}
		if pick == "" && entries["socks"] != "" {
			pick, scheme = entries["socks"], "socks5"
		}
	}
	if pick == "" {
		return nil
	}
	if !strings.Contains(pick, "://") {
		pick = scheme + "://" + pick
	}
	u, err := url.Parse(pick)
	if err != nil || u.Host == "" {
		return nil
	}
	if _, _, err := net.SplitHostPort(u.Host); err != nil {
		u.Host = net.JoinHostPort(u.Host, "80")
	}
	return u
}
