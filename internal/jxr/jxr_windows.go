//go:build windows

package jxr

import (
	"errors"
	"fmt"
	"runtime"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

// Supported: Windows' imaging component reads JPEG XR.
const Supported = true

var (
	ole32                = windows.NewLazySystemDLL("ole32.dll")
	procCoInitializeEx   = ole32.NewProc("CoInitializeEx")
	procCoUninitialize   = ole32.NewProc("CoUninitialize")
	procCoCreateInstance = ole32.NewProc("CoCreateInstance")
	procSHCreateMemStrm  = windows.NewLazySystemDLL("shlwapi.dll").NewProc("SHCreateMemStream")

	clsidWICFactory = windows.GUID{Data1: 0xcacaf262, Data2: 0x9370, Data3: 0x4615, Data4: [8]byte{0xa1, 0x3b, 0x9f, 0x55, 0x39, 0xda, 0x4c, 0x0a}}
	iidWICFactory   = windows.GUID{Data1: 0xec5ec8a9, Data2: 0xc395, Data3: 0x4314, Data4: [8]byte{0x9c, 0x77, 0x54, 0xd7, 0xa9, 0x35, 0xff, 0x70}}
	iidPixelInfo2   = windows.GUID{Data1: 0xa9db33a2, Data2: 0xaf5f, Data3: 0x43c7, Data4: [8]byte{0xb6, 0x79, 0x74, 0xf5, 0x98, 0x4b, 0x5a, 0xa4}}
	fmtHalf         = wicFormat(0x3a) // 64bppRGBAHalf
	fmtRGB24        = wicFormat(0x0d)
)

// wicFormat: WIC's pixel formats differ in the last byte.
func wicFormat(b byte) windows.GUID {
	if b == 0x3a {
		return windows.GUID{Data1: 0x6fddc324, Data2: 0x4e03, Data3: 0x4bfe, Data4: [8]byte{0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, 0x3a}}
	}
	return windows.GUID{Data1: 0x6fddc324, Data2: 0x4e03, Data3: 0x4bfe, Data4: [8]byte{0xb1, 0x85, 0x3d, 0x77, 0x76, 0x8d, 0xc9, b}}
}

type obj struct{ vtbl *[64]uintptr }

func (o *obj) call(slot int, args ...uintptr) error {
	r, _, _ := syscall.SyscallN(o.vtbl[slot], append([]uintptr{uintptr(unsafe.Pointer(o))}, args...)...)
	if int32(r) < 0 {
		return fmt.Errorf("WIC: %#x", uint32(r))
	}
	return nil
}

func (o *obj) release() {
	if o != nil {
		_, _, _ = syscall.SyscallN(o.vtbl[2], uintptr(unsafe.Pointer(o)))
	}
}

// Decode reads a JPEG XR picture.
func Decode(data []byte) (*Image, error) {
	if len(data) == 0 {
		return nil, errors.New("empty")
	}
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	if hr, _, _ := procCoInitializeEx.Call(0, 0); int32(hr) >= 0 {
		defer procCoUninitialize.Call()
	}
	var f, stream, dec, frame, info, conv *obj
	defer func() {
		for _, o := range []*obj{conv, info, frame, dec, stream, f} {
			o.release()
		}
	}()
	if hr, _, _ := procCoCreateInstance.Call(uintptr(unsafe.Pointer(&clsidWICFactory)), 0, 1, uintptr(unsafe.Pointer(&iidWICFactory)), uintptr(unsafe.Pointer(&f))); int32(hr) < 0 || f == nil {
		return nil, fmt.Errorf("WIC: %#x", uint32(hr))
	}
	p, _, _ := procSHCreateMemStrm.Call(uintptr(unsafe.Pointer(&data[0])), uintptr(uint32(len(data))))
	if p == 0 {
		return nil, errors.New("no memory")
	}
	stream = *(**obj)(unsafe.Pointer(&p))
	// IWICImagingFactory::CreateDecoderFromStream(stream, vendor, on demand)
	if err := f.call(4, uintptr(unsafe.Pointer(stream)), 0, 0, uintptr(unsafe.Pointer(&dec))); err != nil {
		return nil, err
	}
	if err := dec.call(13, 0, uintptr(unsafe.Pointer(&frame))); err != nil { // GetFrame
		return nil, err
	}
	var w, h uint32
	if err := frame.call(3, uintptr(unsafe.Pointer(&w)), uintptr(unsafe.Pointer(&h))); err != nil { // GetSize
		return nil, err
	}
	if w == 0 || h == 0 || uint64(w)*uint64(h) > maxPixels {
		return nil, errors.New("too large")
	}
	var src windows.GUID
	if err := frame.call(4, uintptr(unsafe.Pointer(&src))); err != nil { // GetPixelFormat
		return nil, err
	}
	im := &Image{W: int(w), H: int(h), HDR: deep(f, src)}
	want, bytes := fmtRGB24, 3
	if im.HDR {
		want, bytes = fmtHalf, 8
	}
	from := frame
	if src != want {
		if err := f.call(10, uintptr(unsafe.Pointer(&conv))); err != nil { // CreateFormatConverter
			return nil, err
		}
		// Initialize(source, format, dither none, palette, alpha threshold, palette kind)
		if err := conv.call(8, uintptr(unsafe.Pointer(frame)), uintptr(unsafe.Pointer(&want)), 0, 0, 0, 0); err != nil {
			return nil, err
		}
		from = conv
	}
	stride := int(w) * bytes
	stride = (stride + 3) &^ 3
	size := stride * int(h)
	if im.HDR {
		im.Half = make([]uint16, size/2)
		err := from.call(7, 0, uintptr(uint32(stride)), uintptr(uint32(size)), uintptr(unsafe.Pointer(&im.Half[0]))) // CopyPixels
		runtime.KeepAlive(data)
		return im, err
	}
	pix := make([]byte, size)
	if err := from.call(7, 0, uintptr(uint32(stride)), uintptr(uint32(size)), uintptr(unsafe.Pointer(&pix[0]))); err != nil {
		return nil, err
	}
	im.RGB = make([]byte, int(w)*int(h)*3)
	for y := range int(h) {
		copy(im.RGB[y*int(w)*3:][:int(w)*3], pix[y*stride:])
	}
	runtime.KeepAlive(data)
	return im, nil
}

// deep: the picture has more than the 0 to 1 of a plain one (float or
// fixed point numbers), as Windows' and the graphics drivers' HDR
// screenshots do.
func deep(f *obj, format windows.GUID) bool {
	var ci, pi *obj
	defer func() { pi.release(); ci.release() }()
	if f.call(6, uintptr(unsafe.Pointer(&format)), uintptr(unsafe.Pointer(&ci))) != nil { // CreateComponentInfo
		return false
	}
	if ci.call(0, uintptr(unsafe.Pointer(&iidPixelInfo2)), uintptr(unsafe.Pointer(&pi))) != nil {
		return false
	}
	var kind uint32
	if pi.call(17, uintptr(unsafe.Pointer(&kind))) != nil { // GetNumericRepresentation
		return false
	}
	return kind == 4 || kind == 5 // fixed point, float
}
