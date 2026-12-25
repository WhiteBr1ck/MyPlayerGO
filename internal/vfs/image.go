package vfs

import (
	"path"
	"regexp"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/jxr"
)

// imageExts are the pictures the player shows: what the bundled mpv decodes.
var imageExts = map[string]bool{
	".jpg": true, ".jpeg": true, ".jfif": true, ".png": true, ".webp": true, ".avif": true,
	".heic": true, ".heif": true, ".hif": true, ".jxl": true, ".gif": true, ".bmp": true,
	".tif": true, ".tiff": true, ".psd": true, ".exr": true, ".hdr": true, ".tga": true,
	".dds": true, ".jp2": true, ".qoi": true,
}

// IsImageFile reports whether name (a path, or a URL whose path or gateway
// query names the file) ends in a picture's extension.
func IsImageFile(name string) bool { return imageExt(mediaExt(name)) }

// IsJXR reports whether name is a JPEG XR picture (Windows' HDR
// screenshots), which mpv can't read by itself.
func IsJXR(name string) bool { return jxr.Supported && jxrExts[mediaExt(name)] }

var jxrExts = map[string]bool{".jxr": true, ".wdp": true, ".hdp": true}

func imageExt(ext string) bool { return imageExts[ext] || jxr.Supported && jxrExts[ext] }

func listedExt(ext string) bool { return videoExts[ext] || audioExts[ext] || imageExt(ext) }

func buildImageItem(fullPath, displayName string, size int64, serverID, shortcutID, streamURL string) MediaItem {
	sum := sha1Sum(fullPath)
	return MediaItem{
		ID:             stableID("media", fullPath),
		Title:          displayName,
		OriginalTitle:  displayName,
		Kind:           "image",
		Container:      strings.ToUpper(strings.TrimPrefix(mediaExt(fullPath), ".")),
		FileSize:       FormatBytes(size),
		SizeBytes:      size,
		ServerID:       serverID,
		ShortcutID:     shortcutID,
		Path:           fullPath,
		StreamURL:      streamURL,
		IsRealFile:     true,
		PosterTheme:    paletteThemes[int(sum[0])%len(paletteThemes)],
		AudioTracks:    []MediaTrack{},
		SubtitleTracks: []MediaTrack{},
		Chapters:       []ChapterInfo{},
	}
}

const artWords = `poster|folder|cover|front|fanart|backdrop|background|banner|logo|clearlogo|clearart|characterart|landscape|thumb|thumbnail|disc|discart|cdart|keyart|albumart`

var (
	reArtName = regexp.MustCompile(`^(?:(?:` + artWords + `)\d{0,3}|albumart[_{].*|movie|show|season(?:\d+|-all|-specials)(?:-(?:` + artWords + `))?)$`)
	reArtTail = regexp.MustCompile(`[-_.](?:` + artWords + `)\d{0,3}$`)
)

// splitImages takes the pictures out of a folder's entries. Those that dress
// up its films, shows or music (posters, covers, a film's own thumbnail)
// are nobody's to browse and go; a folder of nothing but pictures keeps all.
func splitImages(entries []Entry) (rest, images []Entry) {
	rest = entries[:0:0]
	films := map[string]bool{}
	for _, e := range entries {
		if e.Kind == "image" {
			images = append(images, e)
			continue
		}
		rest = append(rest, e)
		if e.Media != nil {
			films[stem(e.Name)] = true
		}
	}
	if len(rest) == 0 {
		return rest, images
	}
	kept := images[:0]
	for _, e := range images {
		if !artwork(e.Name, films) {
			kept = append(kept, e)
		}
	}
	return rest, kept
}

func artwork(name string, films map[string]bool) bool {
	s := stem(name)
	return films[s] || reArtName.MatchString(s) || reArtTail.MatchString(s)
}

// Artwork says which pictures of a folder, given the names of its files,
// splitImages would leave out for films or music beside them.
func Artwork(names []string) func(name string) bool {
	films := map[string]bool{}
	for _, n := range names {
		if IsMediaFile(n) && !IsImageFile(n) {
			films[stem(n)] = true
		}
	}
	return func(name string) bool { return len(films) > 0 && artwork(name, films) }
}

func stem(name string) string {
	return strings.ToLower(strings.TrimSuffix(name, path.Ext(name)))
}

// withoutImages is what a library is made of.
func withoutImages(entries []Entry) []Entry {
	rest, _ := splitImages(entries)
	return rest
}
