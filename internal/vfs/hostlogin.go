//go:build ios || hosttest

package vfs

import (
	"sync"
	"time"
)

// The app asks a server for many things at once as it starts. They wait for
// one sign-in (mbSignIn); when it fails, they take its answer, too: each for
// itself they went on trying one after the other, a dozen wrong passwords in
// a row for the server, and a dozen timeouts for one that is off.

type mbFailure struct {
	at  time.Time
	err error
}

var mbFailures sync.Map // mbKey -> mbFailure

// mbNoteFailed keeps how a sign-in ended (nil: well).
func mbNoteFailed(key string, err error) {
	if err == nil {
		mbFailures.Delete(key)
		return
	}
	mbFailures.Store(key, mbFailure{time.Now(), err})
}

// mbFailedSince is the error of a sign-in that failed after asked.
func mbFailedSince(key string, asked time.Time) error {
	if f, ok := mbFailures.Load(key); ok && f.(mbFailure).at.After(asked) {
		return f.(mbFailure).err
	}
	return nil
}
