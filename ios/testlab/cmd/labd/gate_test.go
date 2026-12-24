package main

import "testing"

func TestLoopbackOnly(t *testing.T) {
	for _, a := range []string{":0", "0.0.0.0:0", "[::]:0", "203.0.113.1:0", "localhost:0", "example.com:0"} {
		if ln, err := listenLoopback(a); err == nil {
			_ = ln.Close()
			t.Errorf("%s is listened on", a)
		}
	}
	for _, a := range []string{"127.0.0.1:0", "[::1]:0"} {
		ln, err := listenLoopback(a)
		if err != nil {
			t.Errorf("%s: %v", a, err)
			continue
		}
		_ = ln.Close()
	}
}
