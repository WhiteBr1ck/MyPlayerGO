//go:build !ios && !hosttest

package vfs

import "time"

// See hostlogin.go: here everyone who waited tries for itself.
func mbNoteFailed(string, error) {}

func mbFailedSince(string, time.Time) error { return nil }
