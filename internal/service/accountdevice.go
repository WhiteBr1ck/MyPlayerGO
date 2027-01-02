package service

import "strings"

// SyncDeviceFiles: folders and files on this device's own disks sync with
// the account, as between PCs. The iOS app switches it off before it starts:
// a phone's folders open nowhere else, and a PC's not on the phone. What
// stays here is then neither sent nor applied nor noted in the ledger, and
// the account keeps the other devices' items as they are.
var SyncDeviceFiles = true

// staysHere: the item with this key belongs to one device's disks (or its
// kind of app) and doesn't travel while SyncDeviceFiles is off.
func (c *syncCtx) staysHere(section, key string) bool {
	if SyncDeviceFiles {
		return false
	}
	switch section {
	case "sidebar", "libraries":
		return true // one item, the whole order: it names folders too
	case "settings":
		return key == "app.blurayMenuEnabled" // the iOS app has no disc menus
	case "favorites", "watched":
		p, ok := strings.CutPrefix(key, "file:")
		return ok && !strings.Contains(p, "://")
	case "profile":
		return false
	}
	if strings.HasPrefix(key, folderKeyPrefix) || strings.HasPrefix(key, libKeyPrefix) {
		return true
	}
	owner, p, ok := strings.Cut(key, "|")
	if !ok || strings.Contains(p, "://") {
		return false
	}
	// A download's copy that was opened as a file of its server.
	dir := strings.TrimRight(c.st.Settings.DownloadDir, "/")
	return strings.HasPrefix(owner, "@") || dir != "" && strings.HasPrefix(p, dir+"/")
}

// dropStaying takes out of a section's changes what stays on this device.
func (c *syncCtx) dropStaying(section string, ch syncChanges) syncChanges {
	if SyncDeviceFiles {
		return ch
	}
	for k := range ch.Set {
		if c.staysHere(section, k) {
			delete(ch.Set, k)
		}
	}
	del := ch.Del[:0:0]
	for _, k := range ch.Del {
		if !c.staysHere(section, k) {
			del = append(del, k)
		}
	}
	ch.Del = del
	return ch
}
