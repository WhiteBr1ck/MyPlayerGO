package plugin

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Installed plugins are folders named by their id:
//
//	<data>/plugins/<id>/          the plugin as it was packed
//	<data>/plugins/.<id>-<random> one being installed or removed
//
// A new version is written beside the old one and takes its place in two
// renames; a crash between them leaves the old one in the folder set aside,
// from where Recover puts it back.

// Dir is where the plugins are kept.
func Dir(dataDir string) string { return filepath.Join(dataDir, "plugins") }

// PathOf is an installed plugin's folder.
func PathOf(dataDir, id string) string { return filepath.Join(Dir(dataDir), id) }

// Installed is a plugin's folder as it is now. Err says why it can't be
// used (Manifest is nil then).
type Installed struct {
	ID       string
	Dir      string
	Manifest *Manifest
	Err      error
}

// oldName is the version before, inside the folder set aside.
const oldName = "old"

// Install puts the plugin in place of an older one of the same id.
func (p *Package) Install(dataDir string) error {
	parent := Dir(dataDir)
	if err := os.MkdirAll(parent, 0o755); err != nil {
		return err
	}
	stage, err := os.MkdirTemp(parent, "."+p.Manifest.ID+"-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(stage)
	next := filepath.Join(stage, "new")
	if err := p.write(next); err != nil {
		return err
	}
	final := PathOf(dataDir, p.Manifest.ID)
	old := filepath.Join(stage, oldName)
	had := true
	if err := rename(final, old); notExist(err) {
		had = false
	} else if err != nil {
		return refuse("inUse", err)
	}
	if err := rename(next, final); err != nil {
		if had {
			_ = rename(old, final)
		}
		return err
	}
	return nil
}

func (p *Package) write(dir string) error {
	for _, f := range p.files {
		dst := filepath.Join(dir, filepath.FromSlash(f.name))
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(dst, f.data, 0o644); err != nil {
			return err
		}
	}
	return nil
}

// Uninstall removes the plugin's folder, in one step first, so it is never
// half there.
func Uninstall(dataDir, id string) error {
	if !ValidID(id) {
		return refuse("id", maxID)
	}
	trash, err := os.MkdirTemp(Dir(dataDir), "."+id+"-")
	if notExist(err) {
		return nil
	} else if err != nil {
		return err
	}
	defer os.RemoveAll(trash)
	if err := rename(PathOf(dataDir, id), filepath.Join(trash, "gone")); err != nil && !notExist(err) {
		return err
	}
	return nil
}

// Recover ends what a crash broke off: an old version set aside goes back
// when no new one took its place, and the rest is removed. For the main
// process at launch, when nothing is being installed.
func Recover(dataDir string) {
	dirs, _ := filepath.Glob(filepath.Join(Dir(dataDir), ".*-*"))
	for _, d := range dirs {
		name := strings.TrimPrefix(filepath.Base(d), ".")
		id := name[:strings.LastIndexByte(name, '-')]
		if ValidID(id) {
			if _, err := os.Lstat(PathOf(dataDir, id)); notExist(err) {
				_ = os.Rename(filepath.Join(d, oldName), PathOf(dataDir, id))
			}
		}
		_ = os.RemoveAll(d)
	}
}

// List reads every installed plugin, sorted by id.
func List(dataDir string) []Installed {
	es, _ := os.ReadDir(Dir(dataDir))
	out := []Installed{}
	for _, e := range es {
		id := e.Name()
		if !ValidID(id) {
			continue // not one of ours
		}
		in := Installed{ID: id, Dir: PathOf(dataDir, id)}
		p, err := ReadDir(in.Dir)
		if err == nil && p.Manifest.ID != id {
			err = refuse("otherId", p.Manifest.ID)
		}
		if err != nil {
			in.Err = err
		} else {
			in.Manifest = p.Manifest
		}
		out = append(out, in)
	}
	slices.SortFunc(out, func(a, b Installed) int { return strings.Compare(a.ID, b.ID) })
	return out
}

// rename tries for half a second: a virus scanner may still be reading what
// was just written.
func rename(from, to string) error {
	var err error
	for range 10 {
		if err = os.Rename(from, to); err == nil || notExist(err) {
			return err
		}
		time.Sleep(50 * time.Millisecond)
	}
	return err
}
