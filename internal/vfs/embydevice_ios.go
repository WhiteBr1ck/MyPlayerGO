package vfs

import "fmt"

// SetMediaBrowserDevice names this phone to Jellyfin and Emby. Jellyfin
// revokes a device's earlier token when it signs in again, so a phone that
// called itself what the PC does would keep signing it out.
func SetMediaBrowserDevice(name, id string) {
	mbAuthHeader = fmt.Sprintf(`MediaBrowser Client="MyPlayerGO", Device="%s", DeviceId="myplayergo-%s", Version="1.0.0"`, name, id)
}
