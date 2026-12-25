package service

import (
	_ "embed"
	"os"
	"path/filepath"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/winx"
)

//go:embed assets/icon_linux.png
var mediaIconPNG []byte

// nameMedia tells the media controls the app's name and icon (main thread).
func (a *AppAPI) nameMedia() {
	icon := filepath.Join(a.store.DataDir, "app-icon.png")
	if fi, err := os.Stat(icon); err != nil || fi.Size() != int64(len(mediaIconPNG)) {
		if os.WriteFile(icon, mediaIconPNG, 0o644) != nil {
			icon = ""
		}
	}
	winx.NameMediaControls("MyPlayerGO", icon)
}
