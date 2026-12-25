//go:build windows

package winx

import (
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
)

// AppID is the app in the Start menu's entry (build/windows' installer sets
// it, SetStartEntry for a portable copy). The media controls take the app's
// name and icon from the entry with the ID of the window they belong to;
// the ID the shell makes of a program's path they cut down to the file's
// name, which nothing has (未知应用). The taskbar follows along: windows and
// buttons pinned before take the entry's ID too, so they stay together
// (measured with the shell's own resolver).
const AppID = "WhiteBr1ck.MyPlayerGO"

const mygoClass = "MyGoApp"

var (
	procPropsForWindow = windows.NewLazySystemDLL("shell32.dll").NewProc("SHGetPropertyStoreForWindow")
	procFindWindowExW  = user32.NewProc("FindWindowExW")
	procCoInitializeEx = ole32.NewProc("CoInitializeEx")
	procCoUninitialize = ole32.NewProc("CoUninitialize")
	iidIPropertyStore  = windows.GUID{Data1: 0x886d8eeb, Data2: 0x8cf2, Data3: 0x4446, Data4: [8]byte{0x8d, 0x02, 0xcd, 0xba, 0x1d, 0xbd, 0xcf, 0x99}}
	clsidShellLink     = windows.GUID{Data1: 0x00021401, Data4: [8]byte{0xc0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidIShellLinkW     = windows.GUID{Data1: 0x000214f9, Data4: [8]byte{0xc0, 0, 0, 0, 0, 0, 0, 0x46}}
	iidIPersistFile    = windows.GUID{Data1: 0x0000010b, Data4: [8]byte{0xc0, 0, 0, 0, 0, 0, 0, 0x46}}
	// System.AppUserModel.ID
	pkeyAppID = struct {
		format windows.GUID
		id     uint32
	}{windows.GUID{Data1: 0x9f4c2855, Data2: 0x9f79, Data3: 0x4b39, Data4: [8]byte{0xa8, 0xd0, 0xe1, 0xd4, 0x2d, 0xe1, 0xd5, 0xf3}}, 5}
)

// setAppID writes the ID into a property store.
func setAppID(store uintptr) error {
	id, _ := windows.UTF16PtrFromString(AppID)
	v := struct { // PROPVARIANT, VT_LPWSTR
		kind uint16
		_    [3]uint16
		text *uint16
		_    uintptr
	}{kind: 31, text: id}
	if hr := comCall(store, 6, uintptr(unsafe.Pointer(&pkeyAppID)), uintptr(unsafe.Pointer(&v))); int32(hr) < 0 { // SetValue
		return windows.Errno(hr)
	}
	if hr := comCall(store, 7); int32(hr) < 0 { // Commit
		return windows.Errno(hr)
	}
	return nil
}

// NameMediaControls gives the hidden window behind the media controls
// (mygo's) the app's ID. Call it on the main thread.
func NameMediaControls() {
	hwnd := ownWindow(mygoClass)
	if hwnd == 0 {
		return
	}
	var store uintptr
	if hr, _, _ := procPropsForWindow.Call(hwnd, uintptr(unsafe.Pointer(&iidIPropertyStore)), uintptr(unsafe.Pointer(&store))); int32(hr) >= 0 && store != 0 {
		_ = setAppID(store)
		comCall(store, vtRelease)
	}
}

// ownWindow is this process's top window of a class.
func ownWindow(class string) uintptr {
	name, err := windows.UTF16PtrFromString(class)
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

func startEntryPath() (string, error) {
	dir, err := windows.KnownFolderPath(windows.FOLDERID_Programs, 0)
	return filepath.Join(dir, "MyPlayerGO.lnk"), err
}

// StartEntry says whether the Start menu has the entry a portable copy made
// for exe.
func StartEntry(exe string) bool {
	p, err := startEntryPath()
	if err != nil {
		return false
	}
	to := ""
	_ = withLink(func(link, file uintptr) error {
		name, _ := windows.UTF16PtrFromString(p)
		if hr := comCall(file, 5, uintptr(unsafe.Pointer(name)), 0); int32(hr) < 0 { // Load
			return windows.Errno(hr)
		}
		var b [windows.MAX_LONG_PATH]uint16
		comCall(link, 3, uintptr(unsafe.Pointer(&b[0])), uintptr(len(b)), 0, 0) // GetPath
		to = windows.UTF16ToString(b[:])
		return nil
	})
	return to != "" && strings.EqualFold(filepath.Clean(to), filepath.Clean(exe))
}

// SetStartEntry adds exe to the Start menu, or takes that entry away.
func SetStartEntry(exe string, on bool) error {
	p, err := startEntryPath()
	if err != nil {
		return err
	}
	if !on {
		if !StartEntry(exe) {
			return nil
		}
		return os.Remove(p)
	}
	return withLink(func(link, file uintptr) error {
		path, err := windows.UTF16PtrFromString(exe)
		if err != nil {
			return err
		}
		dir, _ := windows.UTF16PtrFromString(filepath.Dir(exe))
		if hr := comCall(link, 20, uintptr(unsafe.Pointer(path))); int32(hr) < 0 { // SetPath
			return windows.Errno(hr)
		}
		comCall(link, 9, uintptr(unsafe.Pointer(dir))) // SetWorkingDirectory
		var store uintptr
		if hr := comCall(link, 0, uintptr(unsafe.Pointer(&iidIPropertyStore)), uintptr(unsafe.Pointer(&store))); int32(hr) < 0 {
			return windows.Errno(hr)
		}
		err = setAppID(store)
		comCall(store, vtRelease)
		if err != nil {
			return err
		}
		name, _ := windows.UTF16PtrFromString(p)
		if hr := comCall(file, 6, uintptr(unsafe.Pointer(name)), 1); int32(hr) < 0 { // Save
			return windows.Errno(hr)
		}
		return nil
	})
}

// withLink runs f with a new shell link, as itself and as a file.
func withLink(f func(link, file uintptr) error) error {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	if hr, _, _ := procCoInitializeEx.Call(0, 2); int32(hr) >= 0 {
		defer procCoUninitialize.Call()
	}
	var link, file uintptr
	if hr, _, _ := procCoCreateInstance.Call(uintptr(unsafe.Pointer(&clsidShellLink)), 0, clsctxInproc, uintptr(unsafe.Pointer(&iidIShellLinkW)), uintptr(unsafe.Pointer(&link))); int32(hr) < 0 || link == 0 {
		return errors.New("no shell link")
	}
	defer comCall(link, vtRelease)
	if hr := comCall(link, 0, uintptr(unsafe.Pointer(&iidIPersistFile)), uintptr(unsafe.Pointer(&file))); int32(hr) < 0 || file == 0 {
		return errors.New("no shell link")
	}
	defer comCall(file, vtRelease)
	return f(link, file)
}
