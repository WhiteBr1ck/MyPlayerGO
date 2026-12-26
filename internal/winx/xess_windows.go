//go:build windows

package winx

import (
	"sync"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

// XessFG says whether Intel XeSS Frame Generation can run on the card mpv
// draws on (DXGI's first): Direct3D 12 with Shader Model 6.4. It is looked
// up once.
var XessFG = sync.OnceValue(func() bool {
	create := windows.NewLazySystemDLL("d3d12.dll").NewProc("D3D12CreateDevice")
	if create.Find() != nil {
		return false
	}
	// ID3D12Device {189819f1-1db6-4b57-be54-1821339b85f7}
	iid := windows.GUID{Data1: 0x189819f1, Data2: 0x1db6, Data3: 0x4b57, Data4: [8]byte{0xbe, 0x54, 0x18, 0x21, 0x33, 0x9b, 0x85, 0xf7}}
	const (
		featureLevel12_0  = 0xc000
		checkFeature      = 13 // ID3D12Device::CheckFeatureSupport
		featureShaderInfo = 7  // D3D12_FEATURE_SHADER_MODEL
		shaderModel6_4    = 0x64
	)
	var dev *comObj
	hr, _, _ := create.Call(0, featureLevel12_0, uintptr(unsafe.Pointer(&iid)), uintptr(unsafe.Pointer(&dev)))
	if int32(hr) < 0 || dev == nil {
		return false
	}
	defer dev.release()
	// Asked for as the most wanted, answered with what the card has.
	model := uint32(shaderModel6_4)
	hr, _, _ = syscall.SyscallN(dev.vtbl[checkFeature], uintptr(unsafe.Pointer(dev)), featureShaderInfo, uintptr(unsafe.Pointer(&model)), unsafe.Sizeof(model))
	return int32(hr) >= 0 && model >= shaderModel6_4
})

var procGlobalMemoryStatusEx = kernel32.NewProc("GlobalMemoryStatusEx")

// FreeMemory is how many bytes programs can still ask Windows for: memory
// and page file together. ok false: it can't be told.
func FreeMemory() (free uint64, ok bool) {
	var st struct {
		length, load                      uint32
		totalPhys, availPhys              uint64
		totalPage, availPage              uint64
		totalVirtual, availVirtual, extra uint64
	}
	st.length = uint32(unsafe.Sizeof(st))
	r, _, _ := procGlobalMemoryStatusEx.Call(uintptr(unsafe.Pointer(&st)))
	return st.availPage, r != 0
}
