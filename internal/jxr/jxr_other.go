//go:build !windows

package jxr

import "errors"

// Supported: only Windows brings a decoder.
const Supported = false

// Decode reads a JPEG XR picture.
func Decode([]byte) (*Image, error) { return nil, errors.New("JPEG XR needs Windows") }
