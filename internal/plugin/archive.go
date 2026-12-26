package plugin

import (
	"archive/zip"
	"bytes"
	"errors"
	"io"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// Limits of a plugin: the zip, what it unpacks to, one file, and how many.
const (
	maxZip     = 16 << 20
	maxTotal   = 32 << 20
	maxFile    = 4 << 20
	maxEntries = 200
	maxDirs    = 200
)

// Package is a plugin that passed every check: what to show, and exactly
// the files to install.
type Package struct {
	Manifest *Manifest
	files    []file
}

type file struct {
	name string // slash path below the plugin's folder
	data []byte
}

// HasManifest says the zip looks like a plugin: a plugin.json at its root
// or in a folder at its root. (Whether it is a good one is ReadZip's.)
func HasManifest(zipPath string) bool {
	zr, err := zip.OpenReader(zipPath)
	if err != nil {
		return false
	}
	defer zr.Close()
	for _, f := range zr.File {
		n := strings.ReplaceAll(f.Name, `\`, "/")
		if path.Base(n) == ManifestFile && strings.Count(n, "/") <= 1 {
			return true
		}
	}
	return false
}

// ReadZip reads a plugin's zip into memory and checks all of it.
func ReadZip(zipPath string) (*Package, error) {
	f, err := os.Open(zipPath)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	raw, err := io.ReadAll(io.LimitReader(f, maxZip+1))
	if err != nil {
		return nil, err
	}
	if len(raw) > maxZip {
		return nil, refuse("zipBig", maxZip>>20)
	}
	return readZip(raw)
}

func readZip(raw []byte) (*Package, error) {
	zr, err := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
	if err != nil {
		return nil, refuse("notZip")
	}
	b := newBox()
	for _, f := range zr.File {
		// Windows' own packer once wrote backslashes.
		name := strings.ReplaceAll(f.Name, `\`, "/")
		mode := f.Mode()
		if mode.IsDir() || strings.HasSuffix(name, "/") {
			if err := b.dir(strings.TrimSuffix(name, "/")); err != nil {
				return nil, err
			}
			continue
		}
		if !mode.IsRegular() {
			return nil, refuse("link", clip(name))
		}
		if err := b.name(name); err != nil {
			return nil, err
		}
		if f.Flags&1 != 0 { // encrypted
			return nil, refuse("unreadable", clip(name))
		}
		rc, err := f.Open()
		if err != nil {
			return nil, refuse("unreadable", clip(name))
		}
		err = b.add(name, rc)
		rc.Close()
		if err != nil {
			return nil, err
		}
	}
	b.unwrap()
	return b.check()
}

// ReadDir reads an installed plugin's folder through the same checks.
func ReadDir(dir string) (*Package, error) {
	if fi, err := os.Lstat(dir); err != nil {
		return nil, err
	} else if !fi.IsDir() {
		return nil, refuse("link", filepath.Base(dir))
	}
	b := newBox()
	err := filepath.WalkDir(dir, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if p == dir {
			return nil
		}
		rel, err := filepath.Rel(dir, p)
		if err != nil {
			return err
		}
		name := filepath.ToSlash(rel)
		if d.IsDir() {
			return b.dir(name)
		}
		if !d.Type().IsRegular() {
			return refuse("link", clip(name))
		}
		switch d.Name() {
		case ".DS_Store", "desktop.ini", "Thumbs.db":
			return nil // the system's, from someone looking into the folder
		}
		if err := b.name(name); err != nil {
			return err
		}
		f, err := os.Open(p)
		if err != nil {
			return err
		}
		defer f.Close()
		return b.add(name, f)
	})
	if err != nil {
		return nil, err
	}
	return b.check()
}

// box collects a plugin's files, checking names and counting real bytes.
type box struct {
	files []file
	total int
	dirs  int
	// seen is every path (folders on the way too) by its folded form:
	// the path as written, and whether it is a folder.
	seen map[string]seenPath
}

type seenPath struct {
	name string
	dir  bool
}

func newBox() *box { return &box{seen: map[string]seenPath{}} }

// fold is what two names have in common that some file system takes for one.
func fold(s string) string { return strings.ToLower(strings.ToUpper(norm.NFC.String(s))) }

// dir takes a folder's name.
func (b *box) dir(name string) error {
	if name == "" || name == "." {
		return nil
	}
	if b.dirs++; b.dirs > maxDirs {
		return refuse("tooMany", maxEntries)
	}
	if err := checkPath(name); err != nil {
		return err
	}
	return b.claim(name, true)
}

// name takes a file's name before its content is read.
func (b *box) name(name string) error {
	if len(b.files) >= maxEntries {
		return refuse("tooMany", maxEntries)
	}
	if err := checkPath(name); err != nil {
		return err
	}
	if !allowedFile(name) {
		return refuse("fileType", clip(name))
	}
	return b.claim(name, false)
}

// claim keeps two names apart that would be one file on some system.
func (b *box) claim(name string, dir bool) error {
	for i, r := range name + "/" {
		if r != '/' {
			continue
		}
		part, isDir := name[:i], dir || i < len(name)
		old, ok := b.seen[fold(part)]
		switch {
		case !ok:
			b.seen[fold(part)] = seenPath{part, isDir}
		case old.name != part || !old.dir || !isDir:
			return refuse("sameName", clip(part))
		}
	}
	return nil
}

// add reads a file, never more than the limits allow whatever its header
// says.
func (b *box) add(name string, r io.Reader) error {
	left := maxTotal - b.total
	data, err := io.ReadAll(io.LimitReader(r, int64(min(maxFile, left))+1))
	if len(data) > maxFile {
		return refuse("fileBig", clip(name), maxFile>>20)
	}
	if len(data) > left {
		return refuse("totalBig", maxTotal>>20)
	}
	if err != nil {
		return refuse("unreadable", clip(name))
	}
	b.total += len(data)
	b.files = append(b.files, file{name, data})
	return nil
}

// unwrap takes off the single folder a zip was packed with.
func (b *box) unwrap() {
	top := ""
	for _, f := range b.files {
		first, _, in := strings.Cut(f.name, "/")
		if !in || top != "" && top != first {
			return
		}
		top = first
	}
	for i := range b.files {
		b.files[i].name = strings.TrimPrefix(b.files[i].name, top+"/")
	}
}

// check reads the description and looks at every file it names.
func (b *box) check() (*Package, error) {
	byName := map[string][]byte{}
	for _, f := range b.files {
		byName[f.name] = f.data
		if ext := strings.ToLower(path.Ext(f.name)); !imageLike(ext, f.data) {
			return nil, refuse("image", clip(f.name))
		}
	}
	raw, ok := byName[ManifestFile]
	if !ok {
		return nil, refuse("noManifest")
	}
	m, err := Parse(raw)
	if err != nil {
		return nil, err
	}
	for _, s := range m.Shaders {
		for _, name := range s.Files {
			if !shaderFile(name) {
				return nil, refuse("shaderExt", clip(name))
			}
			data, ok := byName[name]
			if !ok {
				return nil, refuse("noFile", clip(name))
			}
			if err := checkShader(name, data); err != nil {
				return nil, err
			}
		}
	}
	return &Package{Manifest: m, files: b.files}, nil
}

// checkShader is what can be said about an mpv user shader without a GPU:
// text, with at least one hook. Whether it compiles shows when it is used.
func checkShader(name string, data []byte) error {
	if !utf8.Valid(data) || bytes.IndexByte(data, 0) >= 0 {
		return refuse("shaderText", clip(name))
	}
	for line := range bytes.Lines(data) {
		if bytes.HasPrefix(line, []byte("//!HOOK")) {
			return nil
		}
	}
	return refuse("shaderHook", clip(name))
}

func shaderFile(name string) bool {
	ext := strings.ToLower(path.Ext(name))
	return ext == ".glsl" || ext == ".hook"
}

// allowedFile: the description, shaders, texts, the licence and pictures.
func allowedFile(name string) bool {
	base := path.Base(name)
	switch strings.ToLower(path.Ext(base)) {
	case ".glsl", ".hook", ".md", ".txt", ".png", ".webp", ".jpg":
		return true
	case ".json":
		return base == ManifestFile
	case "":
		return strings.EqualFold(base, "LICENSE")
	}
	return false
}

// imageLike says a picture begins like one (true for anything else).
func imageLike(ext string, data []byte) bool {
	switch ext {
	case ".png":
		return bytes.HasPrefix(data, []byte("\x89PNG\r\n\x1a\n"))
	case ".jpg":
		return bytes.HasPrefix(data, []byte{0xFF, 0xD8, 0xFF})
	case ".webp":
		return len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP"
	}
	return true
}

// checkPath takes a slash path that means the same file, below the plugin's
// folder, on Windows, macOS and Linux.
func checkPath(name string) error {
	bad := func() error { return refuse("path", clip(name)) }
	if name == "" || len(name) > 200 || !utf8.ValidString(name) || strings.ContainsAny(name, `\:*?"<>|`) {
		return bad()
	}
	for _, r := range name {
		if unicode.IsControl(r) || unicode.Is(unicode.Bidi_Control, r) {
			return bad()
		}
	}
	for part := range strings.SplitSeq(name, "/") {
		// A leading dot is ".", "..", or a system's hidden file.
		if part == "" || part[0] == '.' || strings.HasSuffix(part, ".") || strings.HasSuffix(part, " ") || strings.EqualFold(part, "__MACOSX") {
			return bad()
		}
		base, _, _ := strings.Cut(part, ".")
		if deviceName(strings.TrimRight(base, " ")) {
			return bad()
		}
	}
	return nil
}

// deviceName: a name Windows keeps for a device, with any extension.
func deviceName(s string) bool {
	s = strings.ToUpper(s)
	switch s {
	case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$":
		return true
	}
	if n, ok := strings.CutPrefix(s, "COM"); ok || strings.HasPrefix(s, "LPT") {
		if !ok {
			n = s[3:]
		}
		return n != "" && strings.Contains("0123456789¹²³", n) && utf8.RuneCountInString(n) == 1
	}
	return false
}

// notExist: nothing is there (not even something broken).
func notExist(err error) bool { return errors.Is(err, fs.ErrNotExist) }
