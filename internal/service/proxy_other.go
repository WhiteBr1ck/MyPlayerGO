//go:build !windows && !darwin && !linux

package service

import "net/url"

func systemProxy(target *url.URL) (*url.URL, error) {
	return nil, nil
}
