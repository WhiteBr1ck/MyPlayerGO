package proxy

import (
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestPickProxy(t *testing.T) {
	gh, _ := url.Parse("https://github.com/x")
	cases := []struct{ server, bypass, want string }{
		{"127.0.0.1:7890", "", "http://127.0.0.1:7890"},
		{"http=10.0.0.1:8080;https=10.0.0.1:8443", "", "http://10.0.0.1:8443"},
		{"socks=127.0.0.1:1080", "", "socks5://127.0.0.1:1080"},
		{"127.0.0.1:7890", "*.github.com;github.com", ""},
		{"127.0.0.1:7890", "<local>", "http://127.0.0.1:7890"},
		{"", "", ""},
	}
	for _, c := range cases {
		got := ""
		if u := pickProxy(c.server, c.bypass, gh); u != nil {
			got = u.String()
		}
		if got != c.want {
			t.Errorf("pickProxy(%q, %q) = %q want %q", c.server, c.bypass, got, c.want)
		}
	}
}

// withSystem swaps the system's proxy and the name lookups for a test.
func withSystem(t *testing.T, sys string, sysErr error, hosts map[string]string) {
	t.Helper()
	for _, k := range []string{"HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"} {
		t.Setenv(k, "")
	}
	oldOS, oldLookup := osProxy, lookup
	t.Cleanup(func() { osProxy, lookup = oldOS, oldLookup; names.Clear(); Set(System, "") })
	osProxy = func(*url.URL) (*url.URL, error) {
		if sys == "" {
			return nil, sysErr
		}
		u, _ := url.Parse(sys)
		return u, sysErr
	}
	lookup = func(_ context.Context, _, host string) ([]netip.Addr, error) {
		if ip, ok := hosts[host]; ok {
			return []netip.Addr{netip.MustParseAddr(ip)}, nil
		}
		return nil, errors.New("no such host")
	}
	names.Clear()
	Set(System, "")
}

func via(t *testing.T, f func(*http.Request) (*url.URL, error), host string) string {
	t.Helper()
	r, err := http.NewRequest("GET", "https://"+host+"/x", nil)
	if err != nil {
		t.Fatal(err)
	}
	u, err := f(r)
	if err != nil {
		t.Fatal(err)
	}
	if u == nil {
		return ""
	}
	return u.String()
}

func TestWays(t *testing.T) {
	const sys = "http://127.0.0.1:7890"
	withSystem(t, sys, nil, map[string]string{"nas.example.com": "192.168.1.5", "tail.example.com": "100.90.1.2", "emby.example.com": "1.2.3.4", "blocked.example.com": "127.0.0.1", "fake.example.com": "198.18.0.7"})
	for host, want := range map[string]bool{
		"api.themoviedb.org": true, "8.8.8.8": true, "[2001:db8::1]": true,
		"localhost": false, "127.0.0.1": false, "192.168.1.5": false, "10.0.0.2": false, "100.90.1.2": false,
		"nas": false, "nas.local": false, "[::1]": false, "[fd00::1]": false,
	} {
		for _, f := range []func(*http.Request) (*url.URL, error){Public, Servers} {
			if got := via(t, f, host); (got != "") != want {
				t.Errorf("%s: %q, want a proxy: %v", host, got, want)
			}
		}
	}
	for host, want := range map[string]bool{"nas.example.com": false, "tail.example.com": false, "emby.example.com": true, "blocked.example.com": true, "fake.example.com": true, "unknown.example.com": true} {
		if got := via(t, Servers, host); (got != "") != want {
			t.Errorf("a server at %s: %q, want a proxy: %v", host, got, want)
		}
	}
	if !Active() || ForProgram("https://a.example.com/x.m3u8") == "" || ForProgram("http://127.0.0.1:5000/stream/x") != "" || ForProgram(`D:\film.mkv`) != "" {
		t.Error("the relay is for addresses outside this computer")
	}

	Set(Off, "http://10.0.0.9:1")
	if via(t, Public, "api.bgm.tv") != "" || Active() || ForProgram("https://a.example.com/") != "" {
		t.Error("off, yet a proxy")
	}
	Set(Custom, "socks5://10.0.0.9")
	if got := via(t, Public, "api.bgm.tv"); got != "socks5://10.0.0.9:1080" {
		t.Errorf("custom: %q", got)
	}
	if got := via(t, Servers, "nas.example.com"); got != "" {
		t.Errorf("custom, a computer at home: %q", got)
	}
	Set(Custom, "nonsense://")
	if got := via(t, Public, "api.bgm.tv"); got != sys {
		t.Errorf("an unreadable custom proxy: %q", got)
	}
}

func TestSystemUnreadable(t *testing.T) {
	withSystem(t, "", errors.New("no PAC"), nil)
	if got := via(t, Public, "api.bgm.tv"); got != "" || Active() {
		t.Errorf("got %q", got)
	}
}

func TestParse(t *testing.T) {
	for in, want := range map[string]string{
		"127.0.0.1:7890": "http://127.0.0.1:7890", " HTTP://proxy.lan ": "http://proxy.lan:80", "socks5://u:p@1.2.3.4": "socks5://u:p@1.2.3.4:1080", "https://p.example.com/": "https://p.example.com:443",
		"": "", "ftp://x:1": "", "http://": "", "http://a/b": "", "a b:80": "", "127.0.0.1:port": "",
	} {
		u, err := Parse(in)
		got := ""
		if err == nil {
			got = u.String()
		}
		if got != want {
			t.Errorf("%q: %q, want %q", in, got, want)
		}
	}
}

func TestCheck(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := ln.Addr().String()
	if err := Check(t.Context(), addr); err != nil {
		t.Error(err)
	}
	ln.Close()
	if err := Check(t.Context(), addr); err == nil || errors.Is(err, ErrAddress) {
		t.Errorf("nothing listens: %v", err)
	}
	if err := Check(t.Context(), "x y"); !errors.Is(err, ErrAddress) {
		t.Errorf("not an address: %v", err)
	}
}

// upstream is a proxy of the user's that leads every name to one server. It
// speaks SOCKS5 or HTTP CONNECT.
func upstream(t *testing.T, socks bool, to string) (addr string, asked func() []string) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ln.Close() })
	var mu sync.Mutex
	var seen []string
	note := func(s string) { mu.Lock(); seen = append(seen, s); mu.Unlock() }
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() {
				defer c.Close()
				if socks {
					b := make([]byte, 262)
					_, _ = io.ReadFull(c, b[:2])
					_, _ = io.ReadFull(c, b[:b[1]])
					_, _ = c.Write([]byte{5, 0})
					_, _ = io.ReadFull(c, b[:5]) // ver cmd rsv atyp len
					n := int(b[4])
					_, _ = io.ReadFull(c, b[:n+2])
					note(string(b[:n]) + ":" + url.PathEscape(strings.TrimSpace(itoa(int(binary.BigEndian.Uint16(b[n:n+2]))))))
					_, _ = c.Write([]byte{5, 0, 0, 1, 0, 0, 0, 0, 0, 0})
				} else {
					var head []byte
					one := make([]byte, 1)
					for !strings.HasSuffix(string(head), "\r\n\r\n") {
						if _, err := c.Read(one); err != nil {
							return
						}
						head = append(head, one[0])
					}
					note(strings.Fields(string(head))[1])
					_, _ = io.WriteString(c, "HTTP/1.1 200 OK\r\n\r\n")
				}
				out, err := net.Dial("tcp", to)
				if err != nil {
					return
				}
				defer out.Close()
				go func() { _, _ = io.Copy(out, c); out.Close() }()
				_, _ = io.Copy(c, out)
			}()
		}
	}()
	return ln.Addr().String(), func() []string { mu.Lock(); defer mu.Unlock(); return append([]string{}, seen...) }
}

func itoa(n int) string {
	if n < 10 {
		return string(rune('0' + n))
	}
	return itoa(n/10) + string(rune('0'+n%10))
}

func TestRelay(t *testing.T) {
	site := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, "over TLS "+r.Host) }))
	defer site.Close()
	plain := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Proxy-Authorization") != "" {
			t.Error("the relay's password went on to the site")
		}
		_, _ = io.WriteString(w, "plain "+r.Host+" "+r.Header.Get("Range"))
	}))
	defer plain.Close()
	withSystem(t, "", nil, nil)
	ps, err := url.Parse(Relay())
	if err != nil || !strings.HasPrefix(ps.Host, "127.0.0.1:") {
		t.Fatalf("relay at %v, %v", ps, err)
	}
	get := func(p *url.URL, u string) (int, string) {
		tr := site.Client().Transport.(*http.Transport).Clone()
		tr.Proxy = http.ProxyURL(p)
		tr.TLSClientConfig.ServerName = "example.com" // the test certificate's
		defer tr.CloseIdleConnections()
		r, _ := http.NewRequest("GET", u, nil)
		r.Header.Set("Range", "bytes=5-")
		resp, err := (&http.Client{Transport: tr, Timeout: 10 * time.Second}).Do(r)
		if err != nil {
			return 0, err.Error()
		}
		defer resp.Body.Close()
		b, _ := io.ReadAll(resp.Body)
		return resp.StatusCode, string(b)
	}
	// Computers at home: directly, whatever the setting.
	if _, body := get(ps, plain.URL+"/x"); body != "plain "+strings.TrimPrefix(plain.URL, "http://")+" bytes=5-" {
		t.Errorf("directly: %q", body)
	}
	for _, socks := range []bool{true, false} {
		addr, asked := upstream(t, socks, site.Listener.Addr().String())
		scheme := map[bool]string{true: "socks5://", false: "http://"}[socks]
		Set(Custom, scheme+addr)
		if _, body := get(ps, "https://film.example.com/x"); body != "over TLS film.example.com" {
			t.Errorf("%s: %q", scheme, body)
		}
		if got := asked(); len(got) != 1 || got[0] != "film.example.com:443" {
			t.Errorf("%s was asked for %v", scheme, got)
		}
	}
	addr, _ := upstream(t, true, plain.Listener.Addr().String())
	Set(Custom, "socks5://"+addr)
	if _, body := get(ps, "http://film.example.com/x"); body != "plain film.example.com bytes=5-" {
		t.Errorf("plain over SOCKS: %q", body)
	}
	// Without the password it serves nobody.
	open := *ps
	open.User = nil
	if code, _ := get(&open, plain.URL); code != http.StatusProxyAuthRequired {
		t.Errorf("without a password: %d", code)
	}
}
