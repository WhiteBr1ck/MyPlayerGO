//go:build windows

package winx

import (
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

// The media controls name the app by the ID of the window they belong to.
// The shell gives a program an ID made of its path, which they cut down to
// the file's name and don't find (未知应用). An ID of our own for the whole
// program would part it from the buttons people pinned to the taskbar, so
// only the hidden window behind the controls (mygo's) gets one, with a name
// and an icon registered for it as unpackaged apps do for notifications.

const (
	mediaAppID  = "WhiteBr1ck.MyPlayerGO"
	mediaAppKey = `Software\Classes\AppUserModelId\` + mediaAppID
	mygoClass   = "MyGoApp"
)

var (
	procPropsForWindow = windows.NewLazySystemDLL("shell32.dll").NewProc("SHGetPropertyStoreForWindow")
	procFindWindowExW  = user32.NewProc("FindWindowExW")
	iidIPropertyStore  = windows.GUID{Data1: 0x886d8eeb, Data2: 0x8cf2, Data3: 0x4446, Data4: [8]byte{0x8d, 0x02, 0xcd, 0xba, 0x1d, 0xbd, 0xcf, 0x99}}
	// System.AppUserModel.ID
	pkeyAppID = struct {
		format windows.GUID
		id     uint32
	}{windows.GUID{Data1: 0x9f4c2855, Data2: 0x9f79, Data3: 0x4b39, Data4: [8]byte{0xa8, 0xd0, 0xe1, 0xd4, 0x2d, 0xe1, 0xd5, 0xf3}}, 5}
)

// NameMediaControls gives the media controls the app's name and icon (a PNG
// file). Call it on the main thread before they are first shown.
func NameMediaControls(name, icon string) {
	hwnd := ownWindow(mygoClass)
	if hwnd == 0 {
		return
	}
	k, _, err := registry.CreateKey(registry.CURRENT_USER, mediaAppKey, registry.SET_VALUE)
	if err != nil {
		return
	}
	_ = k.SetStringValue("DisplayName", name)
	if icon != "" {
		_ = k.SetStringValue("IconUri", icon)
	}
	k.Close()
	var store uintptr
	if hr, _, _ := procPropsForWindow.Call(hwnd, uintptr(unsafe.Pointer(&iidIPropertyStore)), uintptr(unsafe.Pointer(&store))); int32(hr) < 0 || store == 0 {
		return
	}
	id, _ := windows.UTF16PtrFromString(mediaAppID)
	v := struct { // PROPVARIANT, VT_LPWSTR
		kind uint16
		_    [3]uint16
		text *uint16
		_    uintptr
	}{kind: 31, text: id}
	comCall(store, 6, uintptr(unsafe.Pointer(&pkeyAppID)), uintptr(unsafe.Pointer(&v))) // SetValue
	comCall(store, 7)                                                                   // Commit
	comCall(store, vtRelease)
}

// ForgetMediaControls takes the registered name away again.
func ForgetMediaControls() { _ = registry.DeleteKey(registry.CURRENT_USER, mediaAppKey) }

// ownWindow is this process's top window of a class.
func ownWindow(class string) uintptr {
	name, err := syscall.UTF16PtrFromString(class)
	if err != nil {
		return 0
	}
	var hwnd uintptr
	for {
		hwnd, _, _ = procFindWindowExW.Call(0, hwnd, uintptr(unsafe.Pointer(name)), 0)
		if hwnd == 0 {
			return 0
		}
		var pid uint32
		if _, _ = windows.GetWindowThreadProcessId(windows.HWND(hwnd), &pid); pid == windows.GetCurrentProcessId() {
			return hwnd
		}
	}
}
