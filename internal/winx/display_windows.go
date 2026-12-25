//go:build windows

package winx

import (
	"encoding/binary"
	"math"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

var (
	procMonitorFromWindow   = user32.NewProc("MonitorFromWindow")
	procEnumDisplayDevicesW = user32.NewProc("EnumDisplayDevicesW")
	procGetMonitorInfoW     = user32.NewProc("GetMonitorInfoW")
	procEnumDisplaySettings = user32.NewProc("EnumDisplaySettingsW")

	// IID_IDXGIOutput6 {068346e8-aaec-4b84-add7-137f513f77a1}
	iidIDXGIOutput6 = windows.GUID{Data1: 0x068346e8, Data2: 0xaaec, Data3: 0x4b84, Data4: [8]byte{0xad, 0xd7, 0x13, 0x7f, 0x51, 0x3f, 0x77, 0xa1}}
)

const (
	slotEnumOutputs  = 7  // IDXGIAdapter
	slotOutput6Desc1 = 27 // IDXGIOutput6::GetDesc1
	colorSpacePQ     = 12 // DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020
)

type dxgiOutputDesc1 struct {
	DeviceName   [32]uint16
	Desktop      [4]int32
	Attached     int32
	Rotation     uint32
	Monitor      uintptr
	BitsPerColor uint32
	ColorSpace   uint32
	Primaries    [8]float32
	Min          float32
	Max          float32
	MaxFull      float32
}

// WindowDisplay is the display most of the window lies on, asked anew each
// time: HDR may have been switched, the window moved, the display changed
// its picture mode.
func WindowDisplay(hwnd uintptr) *Display {
	mon, _, _ := procMonitorFromWindow.Call(hwnd, 2) // the nearest
	if mon == 0 || procCreateDXGIFactory1.Find() != nil {
		return nil
	}
	var f *comObj
	hr, _, _ := procCreateDXGIFactory1.Call(uintptr(unsafe.Pointer(&iidIDXGIFactory1)), uintptr(unsafe.Pointer(&f)))
	if int32(hr) < 0 || f == nil {
		return nil
	}
	defer f.release()
	for i := uintptr(0); i < 16; i++ {
		var a *comObj
		if hr, _, _ := syscall.SyscallN(f.vtbl[slotEnumAdapters1], uintptr(unsafe.Pointer(f)), i, uintptr(unsafe.Pointer(&a))); int32(hr) < 0 || a == nil {
			return nil
		}
		d := displayOf(a, mon)
		a.release()
		if d != nil {
			return d
		}
	}
	return nil
}

// WindowRefresh is the refresh rate of the display the window is on, in
// whole Hz (59 for 59.94); 0 when Windows doesn't say.
func WindowRefresh(hwnd uintptr) int {
	mon, _, _ := procMonitorFromWindow.Call(hwnd, 2)
	if mon == 0 {
		return 0
	}
	var mi struct { // MONITORINFOEXW
		size          uint32
		monitor, work [4]int32
		flags         uint32
		device        [32]uint16
	}
	mi.size = uint32(unsafe.Sizeof(mi))
	if r, _, _ := procGetMonitorInfoW.Call(mon, uintptr(unsafe.Pointer(&mi))); r == 0 {
		return 0
	}
	// DEVMODEW: 220 bytes, dmSize at 68, dmDisplayFrequency at 184.
	var dm [220]byte
	binary.LittleEndian.PutUint16(dm[68:], uint16(len(dm)))
	const current = 0xFFFFFFFF // ENUM_CURRENT_SETTINGS
	if r, _, _ := procEnumDisplaySettings.Call(uintptr(unsafe.Pointer(&mi.device[0])), current, uintptr(unsafe.Pointer(&dm[0]))); r == 0 {
		return 0
	}
	hz := int(binary.LittleEndian.Uint32(dm[184:]))
	if hz <= 1 { // "the hardware's default"
		return 0
	}
	return hz
}

func displayOf(a *comObj, mon uintptr) *Display {
	for i := uintptr(0); i < 16; i++ {
		var o, o6 *comObj
		if hr, _, _ := syscall.SyscallN(a.vtbl[slotEnumOutputs], uintptr(unsafe.Pointer(a)), i, uintptr(unsafe.Pointer(&o))); int32(hr) < 0 || o == nil {
			return nil
		}
		hr, _, _ := syscall.SyscallN(o.vtbl[0], uintptr(unsafe.Pointer(o)), uintptr(unsafe.Pointer(&iidIDXGIOutput6)), uintptr(unsafe.Pointer(&o6)))
		o.release()
		if int32(hr) < 0 || o6 == nil {
			continue
		}
		var d dxgiOutputDesc1
		// The vtable is longer than comObj's sixteen entries.
		fn := (*(*[32]uintptr)(unsafe.Pointer(o6.vtbl)))[slotOutput6Desc1]
		hr, _, _ = syscall.SyscallN(fn, uintptr(unsafe.Pointer(o6)), uintptr(unsafe.Pointer(&d)))
		o6.release()
		if int32(hr) < 0 || d.Monitor != mon {
			continue
		}
		out := &Display{HDR: d.ColorSpace == colorSpacePQ, Bits: int(d.BitsPerColor), Max: round(d.Max), MaxFull: round(d.MaxFull), Min: float64(d.Min)}
		if edid := monitorEDID(windows.UTF16ToString(d.DeviceName[:])); edid != nil {
			out.Name = edidName(edid)
			out.EdidMax, out.EdidFull, out.EdidMin = edidLight(edid)
		}
		return out
	}
	return nil
}

func round(v float32) float64 { return math.Round(float64(v)) }

type displayDevice struct {
	cb    uint32
	name  [32]uint16
	text  [128]uint16
	flags uint32
	id    [128]uint16
	key   [128]uint16
}

// monitorEDID is what the monitor on a display (\\.\DISPLAY1) says of itself.
func monitorEDID(display string) []byte {
	name, err := windows.UTF16PtrFromString(display)
	if err != nil {
		return nil
	}
	for i := uintptr(0); i < 8; i++ {
		d := displayDevice{}
		d.cb = uint32(unsafe.Sizeof(d))
		// EDD_GET_DEVICE_INTERFACE_NAME: \\?\DISPLAY#GSM5BBF#5&…#{…}
		if r, _, _ := procEnumDisplayDevicesW.Call(uintptr(unsafe.Pointer(name)), i, uintptr(unsafe.Pointer(&d)), 1); r == 0 {
			return nil
		}
		p := strings.Split(windows.UTF16ToString(d.id[:]), "#")
		if d.flags&1 == 0 || len(p) < 3 { // active
			continue
		}
		k, err := registry.OpenKey(registry.LOCAL_MACHINE, `SYSTEM\CurrentControlSet\Enum\DISPLAY\`+p[1]+`\`+p[2]+`\Device Parameters`, registry.QUERY_VALUE)
		if err != nil {
			continue
		}
		b, _, err := k.GetBinaryValue("EDID")
		k.Close()
		if err == nil && len(b) >= 128 {
			return b
		}
	}
	return nil
}

func edidName(b []byte) string {
	for at := 54; at+18 <= 126; at += 18 {
		if b[at] == 0 && b[at+1] == 0 && b[at+3] == 0xfc {
			return strings.TrimSpace(strings.TrimRight(string(b[at+5:at+18]), "\n \x00"))
		}
	}
	return ""
}

// edidLight is the light the EDID promises: the HDR block of CTA-861, or
// DisplayID's display parameters. 0: it doesn't say.
func edidLight(b []byte) (peak, full, dark float64) {
	for at := 128; at+128 <= len(b); at += 128 {
		x := b[at : at+128]
		switch x[0] {
		case 0x02: // CTA-861
			for i := 4; i < int(x[2]) && i < 127; {
				n := int(x[i] & 31)
				if i+1+n > 127 {
					break
				}
				if x[i]>>5 == 7 && n >= 4 && x[i+1] == 6 { // HDR static metadata
					v := x[i+2 : i+1+n]
					if v[2] > 0 {
						peak = 50 * math.Exp2(float64(v[2])/32)
					}
					if len(v) > 3 && v[3] > 0 {
						full = 50 * math.Exp2(float64(v[3])/32)
					}
					if len(v) > 4 && peak > 0 {
						dark = peak * math.Pow(float64(v[4])/255, 2) / 100
					}
				}
				i += 1 + n
			}
		case 0x70: // DisplayID
			for i := 5; i+3 < 127 && x[i] != 0; {
				n := int(x[i+2])
				if i+3+n > 127 {
					break
				}
				if x[i] == 0x21 && n >= 27 && peak == 0 { // display parameters (2.0)
					v := x[i+3:]
					full, peak, dark = half(v[21:]), half(v[23:]), half(v[25:])
				}
				i += 3 + n
			}
		}
	}
	return math.Round(peak), math.Round(full), dark
}

// half reads a 16-bit float.
func half(b []byte) float64 {
	u := binary.LittleEndian.Uint16(b)
	exp, man := int(u>>10&31), float64(u&1023)
	if u>>15 == 1 || exp == 31 {
		return 0
	}
	if exp == 0 {
		return math.Ldexp(man, -24)
	}
	return math.Ldexp(man+1024, exp-25)
}

var procGetDriveTypeW = windows.NewLazySystemDLL("kernel32.dll").NewProc("GetDriveTypeW")

// OnNetwork says whether a path lies on another computer: a share, or a
// drive letter given to one.
func OnNetwork(p string) bool {
	if strings.HasPrefix(p, `\\`) || strings.HasPrefix(p, "//") {
		return !strings.HasPrefix(p, `\\?\`) && !strings.HasPrefix(p, `\\.\`) || strings.HasPrefix(p, `\\?\UNC\`)
	}
	if len(p) < 3 || p[1] != ':' {
		return false
	}
	root, _ := windows.UTF16PtrFromString(p[:2] + `\`)
	r, _, _ := procGetDriveTypeW.Call(uintptr(unsafe.Pointer(root)))
	return r == 4 // DRIVE_REMOTE
}
