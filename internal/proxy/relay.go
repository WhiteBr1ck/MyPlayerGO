package proxy

import (
	"bufio"
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"sync"
	"time"

	netproxy "golang.org/x/net/proxy"
)

/* The programs beside the app (mpv, OpenList) take one proxy address and
   know neither SOCKS nor which computers are at home. They are given this
   relay: a proxy on 127.0.0.1, behind a password made anew at each start,
   that sends each connection the way the app's own requests go. */

var relay struct {
	sync.Mutex
	addr string
}

// ForProgram is the proxy address for a program that opens target itself:
// "" when the target is this computer, or no proxy is in use.
func ForProgram(target string) string {
	u, err := url.Parse(target)
	if err != nil || u.Scheme != "http" && u.Scheme != "https" {
		return ""
	}
	if h := u.Hostname(); h == "127.0.0.1" || h == "localhost" || h == "::1" || !Active() {
		return ""
	}
	return Relay()
}

// Relay starts the relay when it isn't running and returns its address
// ("" when it can't start).
func Relay() string {
	relay.Lock()
	defer relay.Unlock()
	if relay.addr != "" {
		return relay.addr
	}
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return ""
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return ""
	}
	pass := hex.EncodeToString(b[:])
	srv := &http.Server{Handler: newRelay(pass), ReadHeaderTimeout: 20 * time.Second}
	go func() { _ = srv.Serve(ln) }()
	relay.addr = "http://app:" + pass + "@" + ln.Addr().String()
	return relay.addr
}

type relayHandler struct {
	want  string
	plain *httputil.ReverseProxy
}

func newRelay(pass string) http.Handler {
	tr := http.DefaultTransport.(*http.Transport).Clone()
	tr.Proxy = Servers
	tr.DisableCompression = true
	return &relayHandler{
		want: "Basic " + base64.StdEncoding.EncodeToString([]byte("app:"+pass)),
		plain: &httputil.ReverseProxy{
			Transport:     tr,
			FlushInterval: -1,
			Rewrite:       func(r *httputil.ProxyRequest) { r.Out.Host = r.In.Host },
			ErrorHandler:  func(w http.ResponseWriter, _ *http.Request, _ error) { w.WriteHeader(http.StatusBadGateway) },
		},
	}
}

func (h *relayHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if subtle.ConstantTimeCompare([]byte(r.Header.Get("Proxy-Authorization")), []byte(h.want)) != 1 {
		w.Header().Set("Proxy-Authenticate", `Basic realm="MyPlayerGO"`)
		w.WriteHeader(http.StatusProxyAuthRequired)
		return
	}
	if r.Method == http.MethodConnect {
		tunnel(w, r)
		return
	}
	if r.URL.Host == "" || r.URL.Scheme != "http" {
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	h.plain.ServeHTTP(w, r)
}

func tunnel(w http.ResponseWriter, r *http.Request) {
	out, err := dial(r.Context(), r.Host)
	if err != nil {
		w.WriteHeader(http.StatusBadGateway)
		return
	}
	defer out.Close()
	hj, ok := w.(http.Hijacker)
	if !ok {
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	in, rw, err := hj.Hijack()
	if err != nil {
		return
	}
	defer in.Close()
	_ = in.SetDeadline(time.Time{})
	if _, err := io.WriteString(in, "HTTP/1.1 200 Connection established\r\n\r\n"); err != nil {
		return
	}
	done := make(chan struct{}, 2)
	go func() { _, _ = io.Copy(out, rw.Reader); done <- struct{}{} }()
	go func() { _, _ = io.Copy(in, out); done <- struct{}{} }()
	<-done // either side ended: both close
}

// dial connects to host:port the way a request to https://host:port goes.
func dial(ctx context.Context, hostport string) (net.Conn, error) {
	if _, _, err := net.SplitHostPort(hostport); err != nil {
		return nil, err
	}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	d := &net.Dialer{}
	p, err := Servers(&http.Request{URL: &url.URL{Scheme: "https", Host: hostport}})
	if err != nil {
		return nil, err
	}
	if p == nil {
		return d.DialContext(ctx, "tcp", hostport)
	}
	switch p.Scheme {
	case "socks5", "socks5h":
		var auth *netproxy.Auth
		if p.User != nil {
			pw, _ := p.User.Password()
			auth = &netproxy.Auth{User: p.User.Username(), Password: pw}
		}
		s, err := netproxy.SOCKS5("tcp", p.Host, auth, d)
		if err != nil {
			return nil, err
		}
		return s.(netproxy.ContextDialer).DialContext(ctx, "tcp", hostport)
	}
	return connect(ctx, d, p, hostport)
}

// connect asks an HTTP proxy for a tunnel to hostport.
func connect(ctx context.Context, d *net.Dialer, p *url.URL, hostport string) (net.Conn, error) {
	c, err := d.DialContext(ctx, "tcp", p.Host)
	if err != nil {
		return nil, err
	}
	if p.Scheme == "https" {
		if c, err = overTLS(ctx, c, p.Hostname()); err != nil {
			return nil, err
		}
	}
	if t, ok := ctx.Deadline(); ok {
		_ = c.SetDeadline(t)
	}
	req := &http.Request{Method: http.MethodConnect, URL: &url.URL{Opaque: hostport}, Host: hostport, Header: http.Header{}}
	if p.User != nil {
		pw, _ := p.User.Password()
		req.Header.Set("Proxy-Authorization", "Basic "+base64.StdEncoding.EncodeToString([]byte(p.User.Username()+":"+pw)))
	}
	br := bufio.NewReader(c)
	if err = req.Write(c); err == nil {
		var resp *http.Response
		if resp, err = http.ReadResponse(br, req); err == nil && resp.StatusCode != http.StatusOK {
			err = errors.New("proxy: " + resp.Status)
		}
	}
	if err != nil {
		_ = c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Time{})
	return &early{c, br}, nil
}

// early hands out what the proxy sent right behind its answer first.
type early struct {
	net.Conn
	r *bufio.Reader
}

func (e *early) Read(p []byte) (int, error) { return e.r.Read(p) }
