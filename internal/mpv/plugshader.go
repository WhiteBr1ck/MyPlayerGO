package mpv

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

/*
 * The shaders of third-party plugins (package plugin). The service says
 * which are switched on (SetPluginShaders); syncShaders puts those that go
 * with the film after Anime4K and before the tone lift. A picture is shown
 * without them.
 *
 * One that is broken doesn't stop the film: libplacebo says so in the log,
 * leaves that hook out and plays on. The log is read over a connection of
 * its own, opened with the first plugin shader. When it reports a shader,
 * each plugin shader is tried by itself (findBroken), and the ones that fail
 * are taken out and reported (OnShadersFailed). So nothing is blamed for an
 * error it didn't make, Anime4K's or our own shaders' included.
 *
 * Two things mpv remembers for as long as it runs make that less simple:
 *   - a file is read once: the same path with another text (a plugin updated
 *     while a film plays) stays the old one;
 *   - a text that failed is left out silently when it comes again.
 * So a text mpv has to look at anew goes in as a copy under another name,
 * with a comment that makes it another text.
 */

// PluginShader is a plugin's shader that is switched on.
type PluginShader struct {
	Plugin string // the plugin's id
	ID     string // the shader's, within the plugin
	Files  []string
	For    string // "sdr", "hdr" or "all" films
}

func (s PluginShader) same(o PluginShader) bool { return s.Plugin == o.Plugin && s.ID == o.ID }

// plugShaders is a controller's plugin shaders (guarded by its mu).
type plugShaders struct {
	want []PluginShader // switched on
	in   []PluginShader // of those, the ones in mpv's list
	// probing: probe (one shader's copies) stands in for them.
	probing bool
	probe   []string
	failed  chan struct{} // an error while probing
	quiet   string        // the list no broken one was found in
	// What follows belongs to the mpv behind run: heard is the one whose log
	// is read, path what each text was given to it as, read the files it has
	// read, bad the texts it refused.
	run   *cmdConn
	heard *cmdConn
	path  map[string]string
	read  map[string]bool
	bad   map[string]bool
	dir   string // the copies
	seq   int
}

// SetPluginShaders takes the plugin shaders that are switched on, in order.
func (c *Controller) SetPluginShaders(list []PluginShader) {
	c.mu.Lock()
	c.plug.want = slices.Clone(list)
	c.plug.quiet = ""
	c.mu.Unlock()
	if c.conn() != nil {
		c.syncPluginShaders()
	}
}

// syncPluginShaders brings mpv's list in line after a change of the film or
// of the plugins (nothing to do without plugin shaders).
func (c *Controller) syncPluginShaders() {
	c.mu.Lock()
	some := len(c.plug.want)+len(c.plug.in) > 0
	c.mu.Unlock()
	if some {
		c.syncShaders()
	}
}

// fits says the shader goes with the film. What the film is shows with its
// first frame; until then only shaders for every film are in.
func (s PluginShader) fits(transfer string, dovi int) bool {
	t := strings.ToLower(transfer)
	hdr := strings.Contains(t, "pq") || strings.Contains(t, "hlg") || dovi > 0
	switch s.For {
	case "hdr":
		return hdr
	case "sdr":
		return !hdr && t != ""
	}
	return true
}

// pluginShaderPaths are the files for mpv's list.
func (c *Controller) pluginShaderPaths() []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	p := &c.plug
	p.in = nil
	if len(p.want) == 0 && !p.probing || c.cmdc == nil || vfs.IsImageFile(c.source.Path) {
		return nil
	}
	if p.run != c.cmdc {
		p.forget()
		p.run = c.cmdc
	}
	if p.probing {
		return p.probe
	}
	var out []string
	for _, s := range p.want {
		if !s.fits(c.snap.Transfer, c.snap.DoviProfile) {
			continue
		}
		var files []string
		for _, f := range s.Files {
			raw, err := os.ReadFile(f)
			if err != nil {
				files = nil // removed under us: without it
				break
			}
			files = append(files, p.give(f, raw))
		}
		if len(files) > 0 {
			out = append(out, files...)
			p.in = append(p.in, s)
		}
	}
	return out
}

// forget drops what an mpv before this one knew.
func (p *plugShaders) forget() {
	if p.dir != "" {
		_ = os.RemoveAll(p.dir)
	}
	p.run, p.dir = nil, ""
	p.path, p.read, p.bad = map[string]string{}, map[string]bool{}, map[string]bool{}
}

func textKey(raw []byte) string {
	sum := sha256.Sum256(raw)
	return hex.EncodeToString(sum[:])
}

// give is the path mpv gets a file's text as: its own, or a copy when mpv
// read another text there or refused this one before.
func (p *plugShaders) give(file string, raw []byte) string {
	text := textKey(raw)
	key := file + "|" + text
	if at := p.path[key]; at != "" {
		return at
	}
	at := file
	if p.read[file] || p.bad[text] {
		at = p.copy(file, raw)
	}
	p.read[at] = true
	p.path[key] = at
	return at
}

// copy writes the text under a new name, as a new text (file itself when it
// can't be written).
func (p *plugShaders) copy(file string, raw []byte) string {
	if p.dir == "" {
		dir, err := os.MkdirTemp("", copiesPrefix)
		if err != nil {
			return file
		}
		p.dir = dir
	}
	p.seq++
	at := filepath.Join(p.dir, fmt.Sprintf("%d-%s", p.seq, filepath.Base(file)))
	if os.WriteFile(at, fmt.Appendf(slices.Clip(raw), "\n// %d\n", p.seq), 0o644) != nil {
		return file
	}
	return at
}

const copiesPrefix = "myplayergo-shaders-"

// DropShaderCopies removes what a player that was killed left behind (a day
// old at least: another one may be playing).
func DropShaderCopies() {
	dirs, _ := filepath.Glob(filepath.Join(os.TempDir(), copiesPrefix+"*"))
	for _, d := range dirs {
		if fi, err := os.Stat(d); err == nil && time.Since(fi.ModTime()) > 24*time.Hour {
			_ = os.RemoveAll(d)
		}
	}
}

/* ---------- Broken ones ---------- */

// hearShaders reads mpv's errors from now on, and returns once mpv sends
// them: what is put into the list after that can't fail unheard.
func (c *Controller) hearShaders() {
	c.mu.Lock()
	cc, pipe := c.cmdc, c.pipe
	skip := cc == nil || pipe == "" || c.plug.heard == cc
	if !skip {
		c.plug.heard = cc
	}
	c.mu.Unlock()
	if skip {
		return
	}
	f, err := dialIPC(pipe, time.Second)
	if err != nil {
		return
	}
	if _, err := f.Write([]byte(`{"command":["request_log_messages","error"],"request_id":1}` + "\n")); err != nil {
		_ = f.Close()
		return
	}
	ready := make(chan struct{})
	go func() {
		defer f.Close()
		sc := bufio.NewScanner(f)
		sc.Buffer(make([]byte, 0, 64*1024), 8*1024*1024)
		on := false
		for sc.Scan() {
			var m ipcLine
			if json.Unmarshal(sc.Bytes(), &m) != nil {
				continue
			}
			if m.RequestID != nil && !on {
				on = true
				close(ready)
			}
			if m.Event == "log-message" && shaderFailure(m.Prefix, m.Text) {
				c.shaderFailed(cc)
			}
		}
	}()
	select {
	case <-ready:
	case <-time.After(time.Second):
	}
}

// shaderFailure says a line of mpv's log is a user shader being left out.
// (The compiler's own words come before it, with the whole source.)
func shaderFailure(prefix, text string) bool {
	return strings.HasPrefix(prefix, "vo/gpu-next") &&
		(strings.Contains(text, "Failed executing hook") || strings.Contains(text, "Failed to parse user shader"))
}

// shaderFailed: mpv left a shader out.
func (c *Controller) shaderFailed(cc *cmdConn) {
	c.mu.Lock()
	defer c.mu.Unlock()
	p := &c.plug
	switch {
	case cc != c.cmdc:
	case p.probing:
		select {
		case p.failed <- struct{}{}:
		default:
		}
	case len(p.in) > 0 && p.quiet != c.shaderList:
		p.probing, p.probe = true, nil
		p.failed = make(chan struct{}, 1)
		go c.findBroken(cc, slices.Clone(p.in), p.failed)
	}
}

// findBroken tries each plugin shader by itself, takes out the ones that
// fail and reports them.
func (c *Controller) findBroken(cc *cmdConn, tried []PluginShader, failed chan struct{}) {
	// Without any, until the errors of the list before are through.
	c.syncShaders()
	drawn(cc)
	select {
	case <-failed:
	default:
	}
	var broken []PluginShader
	for _, s := range tried {
		c.mu.Lock()
		gone := c.cmdc != cc || c.plug.run != cc
		c.plug.probe = nil
		for _, f := range s.Files {
			if raw, err := os.ReadFile(f); err == nil && !gone {
				c.plug.probe = append(c.plug.probe, c.plug.copy(f, raw))
			}
		}
		c.mu.Unlock()
		if gone {
			break
		}
		c.syncShaders()
		if failsNow(cc, failed) {
			broken = append(broken, s)
		}
	}
	c.mu.Lock()
	p := &c.plug
	p.probing, p.probe = false, nil
	for _, s := range broken {
		p.want = slices.DeleteFunc(p.want, s.same)
		for _, f := range s.Files {
			if raw, err := os.ReadFile(f); err == nil && p.run == cc {
				text := textKey(raw)
				p.bad[text] = true
				delete(p.path, f+"|"+text)
			}
		}
	}
	c.mu.Unlock()
	if c.conn() != nil {
		c.syncShaders()
	}
	if len(broken) == 0 {
		// Not a plugin's: don't look again until the list changes.
		c.mu.Lock()
		p.quiet = c.shaderList
		c.mu.Unlock()
		return
	}
	if c.OnShadersFailed != nil {
		c.OnShadersFailed(broken)
	}
}

// failsNow says whether the list just sent brings an error: mpv draws with
// it at the next frame (at once while paused), and compiles it then.
func failsNow(cc *cmdConn, failed chan struct{}) bool {
	for _, step := range []func(){nil, func() { drawn(cc) }} {
		wait := 350 * time.Millisecond
		if step != nil {
			step()
			wait = 100 * time.Millisecond
		}
		select {
		case <-failed:
			return true
		case <-time.After(wait):
		}
	}
	return false
}

// drawn waits for the frame mpv is drawing: its passes come from the thread
// that draws, which is busy for as long as it compiles.
func drawn(cc *cmdConn) { _, _ = cc.call(10*time.Second, "get_property", "vo-passes") }

/* ---------- Telling ---------- */

// PlayerNotice is a line the player shows once (Seq tells two apart).
type PlayerNotice struct {
	Seq  int64  `json:"seq"`
	Text string `json:"text"`
}

// Notify shows a line in the player.
func (c *Controller) Notify(text string) {
	c.mu.Lock()
	seq := time.Now().UnixMilli()
	if n := c.snap.Notice; n != nil {
		seq = max(seq, n.Seq+1)
	}
	c.snap.Notice = &PlayerNotice{Seq: seq, Text: text}
	c.dirty = true
	c.mu.Unlock()
}
