//go:build !windows && !darwin && !linux

package proxy

import "net/url"

func systemProxy(target *url.URL) (*url.URL, error) {
	return nil, nil
}
