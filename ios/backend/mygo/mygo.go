// Package mygo stands in for github.com/egoist/mygo in the iOS build, which
// has no web page and no windows of mygo's: it has just the names package
// service uses. Events go to the Swift side (Host.Emit), a file dialog
// answers with what the Swift side picked before the call (Host.Picked),
// and everything about windows, trays and menus does nothing.
//
// ios/backend/go.mod puts it in mygo's place; the Windows and macOS apps
// never see it.
package mygo

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
)

// Host is what the Swift side provides. Set it before anything else runs.
var Host struct {
	Emit    func(name string, payload []byte)
	OpenURL func(url string)

	mu     sync.Mutex
	picked []string
}

// Pick sets what the next file dialog answers.
func Pick(paths ...string) {
	Host.mu.Lock()
	Host.picked = paths
	Host.mu.Unlock()
}

func takePicked() []string {
	Host.mu.Lock()
	defer Host.mu.Unlock()
	p := Host.picked
	Host.picked = nil
	return p
}

var errNone = errors.New("not available on iOS")

/* ---------- Events ---------- */

type Event[T any] struct{ name string }

func NewEvent[T any](name string) *Event[T] { return &Event[T]{name: name} }

func (e *Event[T]) Name() string { return e.name }

// Emit sends the event to the app. Several windows may be told the same
// thing in a row: package service then names w "player", and only the first
// (w "main", or any other) counts when both are told.
func (e *Event[T]) Emit(_ *Window, payload T) error { return e.Broadcast(payload) }

func (e *Event[T]) Broadcast(payload T) error {
	if Host.Emit == nil {
		return nil
	}
	b, err := json.Marshal(payload)
	if err != nil {
		return err
	}
	Host.Emit(e.name, b)
	return nil
}

/* ---------- Main thread ---------- */

// RunOnMain runs fn at once: there is no UI thread on this side.
func RunOnMain(fn func()) { fn() }

/* ---------- Application ---------- */

type QuitEvent struct{ prevented bool }

func (e *QuitEvent) PreventDefault() { e.prevented = true }

type Application struct {
	mu       sync.Mutex
	name     string
	version  string
	quitting []func(*QuitEvent)
}

var App = &Application{name: "MyPlayerGO"}

func (a *Application) Name() string        { return a.name }
func (a *Application) SetName(n string)    { a.name = n }
func (a *Application) Version() string     { return a.version }
func (a *Application) SetVersion(v string) { a.version = v }
func (a *Application) Quit()               {}

// PathName is a folder of the user's; only the Linux app asks for these.
type PathName string

const (
	PathDocuments PathName = "documents"
	PathPictures  PathName = "pictures"
)

func (a *Application) Path(PathName) (string, error) { return "", errNone }

func (a *Application) Relaunch() {}

func (a *Application) OnBeforeQuit(fn func(*QuitEvent)) func() { return a.onQuit(fn) }
func (a *Application) OnWillQuit(fn func(*QuitEvent)) func()   { return a.onQuit(fn) }
func (a *Application) onQuit(fn func(*QuitEvent)) func() {
	a.mu.Lock()
	a.quitting = append(a.quitting, fn)
	a.mu.Unlock()
	return func() {}
}

// WillTerminate runs what the desktop app runs as it quits.
func (a *Application) WillTerminate() {
	a.mu.Lock()
	fns := append([]func(*QuitEvent){}, a.quitting...)
	a.mu.Unlock()
	for _, fn := range fns {
		fn(&QuitEvent{})
	}
}

/* ---------- Theme, shell, clipboard, dialogs ---------- */

type ThemeSource string

const (
	ThemeSystem ThemeSource = "system"
	ThemeLight  ThemeSource = "light"
	ThemeDark   ThemeSource = "dark"
)

type ThemeModule struct{}

func (ThemeModule) SetSource(ThemeSource) {}

var Theme ThemeModule

type ShellModule struct{}

func (ShellModule) OpenPath(string) error { return errNone }
func (ShellModule) OpenExternal(u string) error {
	if Host.OpenURL == nil {
		return errNone
	}
	Host.OpenURL(u)
	return nil
}

var Shell ShellModule

type ClipboardModule struct{}

func (ClipboardModule) WriteImage([]byte) error { return errNone }

var Clipboard ClipboardModule

type FileFilter struct {
	Name       string
	Extensions []string
}

type OpenDialogOptions struct {
	Parent      *Window
	Title       string
	DefaultPath string
	Filters     []FileFilter
	Directory   bool
	Multiple    bool
}

type SaveDialogOptions struct {
	Parent      *Window
	Title       string
	DefaultPath string
	Filters     []FileFilter
}

type DialogModule struct{}

func (DialogModule) Open(OpenDialogOptions) ([]string, error) { return takePicked(), nil }
func (DialogModule) Save(SaveDialogOptions) (string, error) {
	if p := takePicked(); len(p) > 0 {
		return p[0], nil
	}
	return "", nil
}

var Dialog DialogModule

/* ---------- Windows ---------- */

type Rectangle struct {
	X      int `json:"x"`
	Y      int `json:"y"`
	Width  int `json:"width"`
	Height int `json:"height"`
}

type Point struct {
	X int `json:"x"`
	Y int `json:"y"`
}

type TitleBarStyle int

const TitleBarHidden TitleBarStyle = 1

type Throttling int

const ThrottlingOff Throttling = 1

type PageOptions struct {
	Session              *Session
	Untrusted            bool
	PreloadScript        string
	PreloadAllFrames     bool
	BackgroundThrottling Throttling
}

type WindowOptions struct {
	Title, URL, StateKey, BackgroundColor               string
	Width, Height, MinWidth, MinHeight, TitleBarHeight  int
	TitleBarStyle                                       TitleBarStyle
	Parent                                              *Window
	Frameless, Transparent, SkipTaskbar, DisableResize  bool
	DisableShadow, Hidden, DisableMinimize, AlwaysOnTop bool
	DisableMaximize, Center                             bool
	Page                                                PageOptions
}

type NavigateEvent struct {
	URL string
}

func (*NavigateEvent) PreventDefault() {}

type CloseEvent struct{}

func (*CloseEvent) PreventDefault() {}

type FileDropEvent struct {
	Paths []string
	X, Y  int
}

type Page struct{}

func (*Page) OnWillNavigate(func(*NavigateEvent)) func() { return func() {} }
func (*Page) LoadURL(string) error                       { return errNone }

type Window struct{ Name string }

func NewWindow(WindowOptions) *Window { return &Window{} }

func (*Window) IsDestroyed() bool                      { return false }
func (*Window) IsMinimized() bool                      { return false }
func (*Window) IsMaximized() bool                      { return false }
func (*Window) IsFullScreen() bool                     { return true }
func (*Window) IsAlwaysOnTop() bool                    { return false }
func (*Window) IsFocused() bool                        { return true }
func (*Window) IsVisible() bool                        { return true }
func (*Window) Show()                                  {}
func (*Window) ShowInactive()                          {}
func (*Window) Hide()                                  {}
func (*Window) Close()                                 {}
func (*Window) Focus()                                 {}
func (*Window) Minimize()                              {}
func (*Window) Maximize()                              {}
func (*Window) Unmaximize()                            {}
func (*Window) ToggleMaximize()                        {}
func (*Window) Restore()                               {}
func (*Window) SetFullScreen(bool)                     {}
func (*Window) ToggleFullScreen()                      {}
func (*Window) SetTitle(string)                        {}
func (*Window) SetBounds(Rectangle)                    {}
func (*Window) Bounds() Rectangle                      { return Rectangle{} }
func (*Window) ContentBounds() Rectangle               { return Rectangle{} }
func (*Window) SetSize(int, int)                       {}
func (*Window) SetMinimumSize(int, int)                {}
func (*Window) SetAlwaysOnTop(bool)                    {}
func (*Window) SetIgnoreMouseEvents(bool)              {}
func (*Window) SetInputRegion([]Rectangle)             {}
func (*Window) SetWindowButtonsTheme(ThemeSource)      {}
func (*Window) NativeHandle() uintptr                  { return 0 }
func (*Window) Page() *Page                            { return &Page{} }
func (*Window) OnClose(func(*CloseEvent)) func()       { return func() {} }
func (*Window) OnClosed(func()) func()                 { return func() {} }
func (*Window) OnFocus(func()) func()                  { return func() {} }
func (*Window) OnBlur(func()) func()                   { return func() {} }
func (*Window) OnResize(func()) func()                 { return func() {} }
func (*Window) OnMove(func()) func()                   { return func() {} }
func (*Window) OnMaximize(func()) func()               { return func() {} }
func (*Window) OnUnmaximize(func()) func()             { return func() {} }
func (*Window) OnMinimize(func()) func()               { return func() {} }
func (*Window) OnRestore(func()) func()                { return func() {} }
func (*Window) OnEnterFullScreen(func()) func()        { return func() {} }
func (*Window) OnLeaveFullScreen(func()) func()        { return func() {} }
func (*Window) OnReadyToShow(func()) func()            { return func() {} }
func (*Window) OnFileDrop(func(*FileDropEvent)) func() { return func() {} }

func CallerWindow(context.Context) *Window { return nil }

/* ---------- Sessions (网盘's sign-in pages) ---------- */

type Cookie struct {
	Name, Value, Domain, Path string
}

type CookieFilter struct{ URL, Name string }

type CookiesModule struct{}

func (CookiesModule) List(CookieFilter) ([]Cookie, error) { return nil, errNone }

type Session struct{ Cookies CookiesModule }

func NewEphemeralSession() *Session { return &Session{} }

/* ---------- Tray and menus ---------- */

type MenuItem struct {
	Label   string
	Enabled bool
	Hidden  bool
	Click   func(*MenuItem, *Window)
}

func Separator() *MenuItem { return &MenuItem{} }

type Menu struct{}

func NewMenu([]*MenuItem) *Menu { return &Menu{} }

type TrayOptions struct {
	ID             string
	Icon           []byte
	IconIsTemplate bool
	ToolTip        string
	Menu           *Menu
}

type Tray struct{}

func NewTray(TrayOptions) (*Tray, error) { return nil, errNone }

func (*Tray) SetMenu(*Menu)               {}
func (*Tray) SetTooltip(string)           {}
func (*Tray) OnClick(func()) func()       { return func() {} }
func (*Tray) OnRightClick(func()) func()  { return func() {} }
func (*Tray) OnDoubleClick(func()) func() { return func() {} }
func (*Tray) Bounds() Rectangle           { return Rectangle{} }
func (*Tray) PopUpMenu()                  {}
func (*Tray) Destroy()                    {}

type ScreenModule struct{}

func (ScreenModule) CursorScreenPoint() Point { return Point{} }

var Screen ScreenModule

func (*Page) Eval(string) (any, error) { return nil, errNone }
func (*Page) EvalContext(context.Context, string) (any, error) {
	return nil, errNone
}
func (*Window) Destroy() {}

func (*Menu) Popup(*Window) {}
