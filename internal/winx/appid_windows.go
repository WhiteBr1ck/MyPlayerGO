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
// it, EnsureStartEntry for a portable copy). The media controls take the app's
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

// propText is a PROPVARIANT that holds a text.
type propText struct {
	kind uint16
	_    [3]uint16
	text *uint16
	_    uintptr
}

const vtLPWSTR = 31

// setAppID writes the ID into a property store.
func setAppID(store uintptr) error {
	id, _ := windows.UTF16PtrFromString(AppID)
	v := propText{kind: vtLPWSTR, text: id}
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

// startEntries are where the Start menu may have the app: the portable
// copy's entry first, then the installer's.
func startEntries() []string {
	var out []string
	for _, id := range []*windows.KNOWNFOLDERID{windows.FOLDERID_Programs, windows.FOLDERID_CommonPrograms} {
		if dir, err := windows.KnownFolderPath(id, 0); err == nil {
			out = append(out, filepath.Join(dir, "MyPlayerGO.lnk"), filepath.Join(dir, "MyPlayerGO", "MyPlayerGO.lnk"))
		}
	}
	return out
}

// EnsureStartEntry gives the Start menu an entry for exe, a portable copy,
// when it has none with the app's ID: without one the media controls can't
// name the app. added: that was done before, so an entry that is gone was
// taken away by the user and stays away. It reports whether it wrote one.
func EnsureStartEntry(exe string, added bool) (bool, error) {
	return ensureStartEntry(startEntries(), exe, added)
}

func ensureStartEntry(entries []string, exe string, added bool) (bool, error) {
	if len(entries) == 0 {
		return false, errors.New("no Start menu")
	}
	for _, p := range entries {
		if to, id := readLink(p); id == AppID && isFile(to) {
			return false, nil
		}
	}
	own := entries[0]
	if isFile(own) {
		// Of this app and its folder was moved, or made by hand for this copy.
		if to, id := readLink(own); id != AppID && !strings.EqualFold(filepath.Clean(to), filepath.Clean(exe)) {
			return false, nil
		}
	} else if added {
		return false, nil
	}
	err := writeLink(own, exe)
	return err == nil, err
}

func isFile(p string) bool {
	st, err := os.Stat(p)
	return err == nil && st.Mode().IsRegular()
}

// OnFixedDrive: exe lies on a disk of this PC that stays, and not in the
// folder for temporary files (as when started inside a zip).
func OnFixedDrive(exe string) bool {
	vol := filepath.VolumeName(exe)
	if len(vol) != 2 {
		return false
	}
	if rel, err := filepath.Rel(os.TempDir(), exe); err == nil && !strings.HasPrefix(rel, "..") {
		return false
	}
	p, err := windows.UTF16PtrFromString(vol + `\`)
	return err == nil && windows.GetDriveType(p) == windows.DRIVE_FIXED
}

// readLink is what a shortcut opens and the ID it has ("" for none).
func readLink(path string) (to, id string) {
	if !isFile(path) {
		return "", ""
	}
	_ = withLink(func(link, file uintptr) error {
		name, err := windows.UTF16PtrFromString(path)
		if err != nil {
			return err
		}
		if hr := comCall(file, 5, uintptr(unsafe.Pointer(name)), 0); int32(hr) < 0 { // Load
			return windows.Errno(hr)
		}
		b := make([]uint16, windows.MAX_LONG_PATH)
		comCall(link, 3, uintptr(unsafe.Pointer(&b[0])), uintptr(len(b)), 0, 0) // GetPath
		to = windows.UTF16ToString(b)
		var store uintptr
		if hr := comCall(link, 0, uintptr(unsafe.Pointer(&iidIPropertyStore)), uintptr(unsafe.Pointer(&store))); int32(hr) < 0 {
			return windows.Errno(hr)
		}
		defer comCall(store, vtRelease)
		var v propText
		if hr := comCall(store, 5, uintptr(unsafe.Pointer(&pkeyAppID)), uintptr(unsafe.Pointer(&v))); int32(hr) >= 0 && v.kind == vtLPWSTR && v.text != nil { // GetValue
			id = windows.UTF16PtrToString(v.text)
			windows.CoTaskMemFree(unsafe.Pointer(v.text))
		}
		return nil
	})
	return to, id
}

// writeLink makes a shortcut to exe with the app's ID.
func writeLink(path, exe string) error {
	return withLink(func(link, file uintptr) error {
		to, err := windows.UTF16PtrFromString(exe)
		if err != nil {
			return err
		}
		dir, _ := windows.UTF16PtrFromString(filepath.Dir(exe))
		if hr := comCall(link, 20, uintptr(unsafe.Pointer(to))); int32(hr) < 0 { // SetPath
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
		name, _ := windows.UTF16PtrFromString(path)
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
