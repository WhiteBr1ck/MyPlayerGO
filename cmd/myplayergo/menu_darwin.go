//go:build darwin

package main

import (

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/service"
)

// installAppMenu installs a native macOS menu bar with the standard App, Edit
// (enabling Cmd+C/V/X/A/Z inside WKWebView text fields), and Window menus.
func installAppMenu() {
	minItem := &mygo.MenuItem{Role: mygo.RoleMinimize}
	menu := mygo.NewMenu([]*mygo.MenuItem{
		{Role: mygo.RoleAppMenu},
		{Role: mygo.RoleEditMenu},
		{
			Role: mygo.RoleWindow,
			Submenu: []*mygo.MenuItem{
				{Role: mygo.RoleClose},
				minItem,
				{Role: mygo.RoleZoom},
				{Role: mygo.RoleToggleFullScreen},
				mygo.Separator(),
				{Role: mygo.RoleFront},
			},
		},
	})
	// Clear Cmd+M on Minimize so the player's Cmd+M (Blu-ray disc menu) reaches WKWebView.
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
			go service.OpenFile(api, path, false, true)
		})
	})
}
