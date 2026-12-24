// Package proxy decides which way the app's requests leave this computer:
// through the system's proxy (the default), directly, or through a proxy of
// the user's own. Computers on the home network are always reached directly.
package proxy

import (
	"context"
	"errors"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// Modes of the setting 网络代理. Anything else is System.
const (
	System = ""
	Off    = "off"
	Custom = "custom"
)

type config struct {
	mode string
	own  *url.URL
}

var current atomic.Pointer[config]

func init() {
	current.Store(&config{})
	// Clients without a transport of their own, and those cloned from it.
	http.DefaultTransport.(*http.Transport).Proxy = Servers
}

// Set takes the user's setting. A custom proxy that can't be read counts as
// none entered yet: the system's is used.
func Set(mode, address string) {
	c := &config{mode: mode}
	if mode == Custom {
		if u, err := Parse(address); err == nil {
			c.own = u
		} else {
			c.mode = System
		}
	}
	current.Store(c)
	seen.Clear()
}

// ErrAddress: not a proxy's address.
var ErrAddress = errors.New("not a proxy address")

// Parse reads "host:port", "http://…", "https://…" or "socks5://…", with a
// name and password if the proxy wants them.
func Parse(s string) (*url.URL, error) {
	s = strings.TrimSpace(s)
	if s == "" {
		return nil, ErrAddress
	}
	if !strings.Contains(s, "://") {
		s = "http://" + s
	}
	u, err := url.Parse(s)
	if err != nil || u.Hostname() == "" || u.Path != "" && u.Path != "/" || u.RawQuery != "" || strings.ContainsAny(u.Host, " \t") {
		return nil, ErrAddress
	}
	u.Scheme = strings.ToLower(u.Scheme)
	port := map[string]string{"http": "80", "https": "443", "socks5": "1080", "socks5h": "1080"}[u.Scheme]
	if port == "" {
		return nil, ErrAddress
	}
	if u.Port() == "" {
		u.Host = net.JoinHostPort(u.Hostname(), port)
	}
	return &url.URL{Scheme: u.Scheme, User: u.User, Host: u.Host}, nil
}

// Check reports whether something answers at the proxy's address.
func Check(ctx context.Context, address string) error {
	u, err := Parse(address)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	c, err := new(net.Dialer).DialContext(ctx, "tcp", u.Host)
	if err != nil {
		return err
	}
	return c.Close()
}

// System's setting, asked at most every few seconds per host: on a Mac, or
// with a setup script, it isn't free. Tests swap osProxy.
var (
	osProxy = systemProxy
	seen    sync.Map // scheme://host → answer
)

type answer struct {
	u     *url.URL
	until time.Time
}

func ofSystem(target *url.URL) *url.URL {
	key := target.Scheme + "://" + target.Host
	if v, ok := seen.Load(key); ok && time.Now().Before(v.(answer).until) {
		return v.(answer).u
	}
	u, err := osProxy(target)
	if err != nil {
		u = nil // can't be read: directly
	}
	seen.Store(key, answer{u, time.Now().Add(3 * time.Second)})
	return u
}

// Public is the proxy for a public service (film data, updates): judged by
// the address as it is written. Nil is directly.
func Public(r *http.Request) (*url.URL, error) { return choose(r, false) }

// Servers is Public for addresses the user entered: a name of theirs may
// lead home ("nas.example.com" on 192.168.1.5), and is then reached directly.
func Servers(r *http.Request) (*url.URL, error) { return choose(r, true) }

func choose(r *http.Request, ask bool) (*url.URL, error) {
	c := current.Load()
	host := r.URL.Hostname()
	if c.mode == Off || Home(host) {
		return nil, nil
	}
	u := c.own
	if c.mode != Custom {
		env, err := http.ProxyFromEnvironment(r)
		if err != nil {
			return nil, err
		}
		if u = env; u == nil {
			u = ofSystem(r.URL)
		}
	}
	if u == nil || ask && leadsHome(host) {
		return nil, nil
	}
	return u, nil
}

// Active reports whether any request may go through a proxy now.
func Active() bool {
	switch c := current.Load(); c.mode {
	case Off:
		return false
	case Custom:
		return true
	}
	for _, s := range []string{"https", "http"} {
		r := &http.Request{URL: &url.URL{Scheme: s, Host: "www.example.com", Path: "/"}}
		if u, _ := Public(r); u != nil {
			return true
		}
	}
	return false
}

var sharedRange = netip.MustParsePrefix("100.64.0.0/10") // Tailscale and the like

// Home reports whether host is this computer or one on its network.
func Home(host string) bool {
	host = strings.ToLower(strings.TrimSuffix(host, "."))
	if ip, err := netip.ParseAddr(host); err == nil {
		ip = ip.Unmap()
		return ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsUnspecified() || sharedRange.Contains(ip)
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

// leadsHome looks a name up: whether all its addresses are on the home
// network. A name that can't be looked up here is the proxy's to find.
// 127.0.0.1 doesn't count: some networks answer it for blocked names.
func leadsHome(host string) bool {
	if _, err := netip.ParseAddr(host); err == nil {
		return false // Home has judged it
	}
	if v, ok := names.Load(host); ok && time.Now().Before(v.(name).until) {
		return v.(name).home
	}
	ctx, cancel := context.WithTimeout(context.Background(), 1500*time.Millisecond)
	defer cancel()
	ips, err := lookup(ctx, "ip", host)
	n := name{home: err == nil && len(ips) > 0, until: time.Now().Add(5 * time.Minute)}
	if err != nil {
		n.until = time.Now().Add(30 * time.Second)
	}
	for _, ip := range ips {
		if ip = ip.Unmap(); !ip.IsPrivate() && !sharedRange.Contains(ip) {
			n.home = false
		}
	}
	names.Store(host, n)
	return n.home
}

type name struct {
	home  bool
	until time.Time
}

var (
	names  sync.Map
	lookup = net.DefaultResolver.LookupNetIP // tests swap it
)
