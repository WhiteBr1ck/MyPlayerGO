package winx

import "sync/atomic"

// The iOS app has no windows of ours: the picture and the pages are the
// Swift side's. What the services ask about them is answered here.

// Light is whether iOS shows the light appearance (the Swift side keeps it).
var Light atomic.Bool

func SystemLightTheme() bool { return Light.Load() }

// WindowVisibleOnScreen: no page shows an audio level on iOS.
func WindowVisibleOnScreen(uintptr) bool { return false }

func StartWindowDrag(uintptr) {}

// SmoothPage: no web page draws anything on iOS.
func SmoothPage(uintptr) {}

// VideoHost stands for the picture's surface, which is the Swift side's.
type VideoHost struct{}

// OnVideoHost runs when a picture's surface is asked for: the Swift player
// is connected then.
var OnVideoHost func()

func NewVideoHost(uintptr) (*VideoHost, error) {
	if OnVideoHost == nil {
		return nil, errUnsupported
	}
	OnVideoHost()
	return &VideoHost{}, nil
}

func (*VideoHost) Size() (int32, int32) { return 0, 0 }
func (*VideoHost) Hold()                {}
func (*VideoHost) Release()             {}
func (*VideoHost) HWND() uintptr        { return 1 }
func (*VideoHost) SetInsets(Insets)     {}
func (*VideoHost) Layout()              {}
func (*VideoHost) Show()                {}
func (*VideoHost) Hide()                {}
func (*VideoHost) Destroy()             {}

func ObserveFullScreen(uintptr, func(string)) func() { return func() {} }
