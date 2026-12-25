//go:build darwin && !ios

package i18n

import (
	"bytes"

	"github.com/ebitengine/purego"
)

func systemTag() string {
	cf, err := purego.Dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", purego.RTLD_GLOBAL|purego.RTLD_NOW)
	if err != nil {
		return ""
	}
	var (
		preferred func() uintptr
		count     func(uintptr) int
		at        func(uintptr, int) uintptr
		cString   func(uintptr, *byte, int, uint32) bool
		release   func(uintptr)
	)
	purego.RegisterLibFunc(&preferred, cf, "CFLocaleCopyPreferredLanguages")
	purego.RegisterLibFunc(&count, cf, "CFArrayGetCount")
	purego.RegisterLibFunc(&at, cf, "CFArrayGetValueAtIndex")
	purego.RegisterLibFunc(&cString, cf, "CFStringGetCString")
	purego.RegisterLibFunc(&release, cf, "CFRelease")
	list := preferred()
	if list == 0 {
		return ""
	}
	defer release(list)
	const utf8 = 0x08000100
	buf := make([]byte, 64)
	if count(list) == 0 || !cString(at(list, 0), &buf[0], len(buf), utf8) {
		return ""
	}
	tag, _, _ := bytes.Cut(buf, []byte{0})
	return string(tag)
}
