//go:build darwin

package main

import (
	"path/filepath"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/service"
)

// installAppMenu installs a native macOS menu bar with the standard App, Edit
// (enabling Cmd+C/V/X/A/Z inside WKWebView text fields), and Window menus.
func installAppMenu() {
	minItem := &mygo.MenuItem{Role: mygo.RoleMinimize}
	closeItem := &mygo.MenuItem{Role: mygo.RoleClose}
	menu := mygo.NewMenu([]*mygo.MenuItem{
		{Role: mygo.RoleAppMenu},
		{Role: mygo.RoleEditMenu},
		{
			Role: mygo.RoleWindow,
			Submenu: []*mygo.MenuItem{
				closeItem,
				minItem,
				{Role: mygo.RoleZoom},
				{Role: mygo.RoleToggleFullScreen},
				mygo.Separator(),
				{Role: mygo.RoleFront},
			},
		},
	})
	// Clear Cmd+W / Cmd+M so the player's own close and Blu-ray menu shortcuts reach WKWebView.
	closeItem.Accelerator = ""
	minItem.Accelerator = ""
	mygo.App.SetMenu(menu)
}

func registerMacHooks(api *service.AppAPI, instanceMode bool) {
	if instanceMode {
		return
	}
	mygo.App.OnActivate(func(hasVisibleWindows bool) {
		if !hasVisibleWindows {
			api.ShowMainWindow()
		}
	})
	mygo.App.OnOpenFile(func(path string) {
		if path == "" {
			return
		}
		mygo.App.WhenReady(func() {
			go func() {
				_, _ = api.PlayMedia(mpv.PlayRequest{
					Path:      path,
					Title:     filepath.Base(path),
					ServerID:  "local",
					MediaID:   "file:" + path,
					NewWindow: true,
				})
			}()
		})
	})
}
