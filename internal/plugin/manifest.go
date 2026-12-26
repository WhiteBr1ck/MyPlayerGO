// Package plugin reads third-party plugins: packs that hold data only
// (shaders, HDR mapping presets, theme colours) and never a program.
//
// A plugin is a zip with a plugin.json (docs/plugins.md describes it for
// developers). Everything in it is checked before any of it is used, and
// again each time an installed one is read (archive.go), so a folder that
// was changed or is only half there never reaches mpv or a page.
package plugin

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
)

// Schema is the plugin.json version this build reads.
const Schema = 1

// ManifestFile is the description's name.
const ManifestFile = "plugin.json"

// Error is why a plugin was refused, in the UI's language when it is shown.
type Error struct {
	Key  string // i18n key
	Args []any
}

func (e *Error) Error() string { return i18n.T(e.Key, e.Args...) }

func refuse(key string, args ...any) error { return &Error{Key: "plugin.err." + key, Args: args} }

// Text is a text by language ("zh-CN" → …). In plugin.json it is that, or a
// plain string for every language (kept under "").
type Text map[string]string

func (t *Text) UnmarshalJSON(b []byte) error {
	if string(b) == "null" {
		*t = nil
		return nil
	}
	if len(b) > 0 && b[0] == '"' {
		var s string
		if err := json.Unmarshal(b, &s); err != nil {
			return err
		}
		*t = Text{"": s}
		return nil
	}
	m := map[string]string{}
	if json.Unmarshal(b, &m) != nil {
		return errTextType
	}
	*t = m
	return nil
}

// errTextType: a name or description that is neither a string nor strings
// by language.
var errTextType = refuse("textType")

// In is the text for a UI language: its own, the other Chinese, English,
// else any (the first by name, so it stays the same). The pages choose the
// same way (pluginText in lib/plugins.ts).
func (t Text) In(lang string) string {
	order := []string{lang}
	switch lang {
	case i18n.ZhCN:
		order = append(order, i18n.ZhTW)
	case i18n.ZhTW:
		order = append(order, i18n.ZhCN)
	}
	for _, l := range append(order, i18n.EnUS, "") {
		if s := t[l]; s != "" {
			return s
		}
	}
	keys := make([]string, 0, len(t))
	for k := range t {
		keys = append(keys, k)
	}
	slices.Sort(keys)
	for _, k := range keys {
		if t[k] != "" {
			return t[k]
		}
	}
	return ""
}

// Manifest is plugin.json. Fields it doesn't know are ignored: a later
// version may bring some.
type Manifest struct {
	Schema      int    `json:"schema"`
	ID          string `json:"id"`
	Version     string `json:"version"`
	Name        Text   `json:"name"`
	Description Text   `json:"description,omitempty"`
	Author      string `json:"author,omitempty"`
	Homepage    string `json:"homepage,omitempty"`
	License     string `json:"license,omitempty"`
	// MinApp is the oldest app version it works with ("" for any).
	MinApp     string      `json:"minApp,omitempty"`
	Shaders    []Shader    `json:"shaders,omitempty"`
	HdrPresets []HdrPreset `json:"hdrPresets,omitempty"`
	Themes     []Theme     `json:"themes,omitempty"`
}

// Shader is one switch in the player: mpv user shader files, in order.
type Shader struct {
	ID          string   `json:"id"`
	Name        Text     `json:"name"`
	Description Text     `json:"description,omitempty"`
	Files       []string `json:"files"`
	// For is the films it is used with: "all" (also when left out), "sdr"
	// or "hdr".
	For string `json:"for"`
}

// HdrPreset is a set of HDR mapping settings.
type HdrPreset struct {
	ID               string  `json:"id"`
	Name             Text    `json:"name"`
	Curve            string  `json:"curve"`
	ContrastRecovery float64 `json:"contrastRecovery"`
	// TargetPeak is the display's peak in nits on an HDR display (0: as mpv
	// finds it).
	TargetPeak int `json:"targetPeak"`
	// ComputePeak measures the film's peak (on when left out).
	ComputePeak *bool  `json:"computePeak,omitempty"`
	Gamut       string `json:"gamut"`
}

// Theme is the app's colours, for light, dark or both.
type Theme struct {
	ID    string  `json:"id"`
	Name  Text    `json:"name"`
	Light *Colors `json:"light,omitempty"`
	Dark  *Colors `json:"dark,omitempty"`
}

// Colors are #rrggbb; one left out ("") stays the app's own.
type Colors struct {
	Accent string `json:"accent,omitempty"`
	Window string `json:"window,omitempty"`
	Canvas string `json:"canvas,omitempty"`
	Raised string `json:"raised,omitempty"`
	Sunken string `json:"sunken,omitempty"`
}

var (
	// Curves are the tone mapping curves a preset may ask mpv for, Gamuts
	// the ways to bring colours into the display's range.
	Curves = []string{"bt.2390", "bt.2446a", "spline", "st2094-40", "st2094-10", "hable", "mobius", "reinhard", "clip"}
	Gamuts = []string{"perceptual", "relative", "clip"}
	fors   = []string{"all", "sdr", "hdr"}
)

// Lengths (in characters) and counts of what a page has to show.
const (
	maxID     = 64
	maxName   = 40
	maxDesc   = 300
	maxURL    = 300
	maxItems  = 32
	maxFiles  = 16
	minTarget = 100
	maxTarget = 10000
)

var (
	idRe      = regexp.MustCompile(`^[a-z0-9][a-z0-9-]*\.[a-z0-9][a-z0-9-]*$`)
	itemRe    = regexp.MustCompile(`^[a-z0-9][a-z0-9-]*$`)
	versionRe = regexp.MustCompile(`^[0-9A-Za-z][0-9A-Za-z.+-]{0,31}$`)
	appRe     = regexp.MustCompile(`^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$`)
	colorRe   = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)
)

// ValidID says id can name a plugin (and its folder).
func ValidID(id string) bool {
	first, _, _ := strings.Cut(id, ".")
	return len(id) <= maxID && idRe.MatchString(id) && !deviceName(first)
}

// Parse reads and checks a plugin.json, and fills in what it may leave out.
// Whether the files it names are there is checked with them (archive.go).
func Parse(raw []byte) (*Manifest, error) {
	raw = bytes.TrimPrefix(raw, []byte{0xEF, 0xBB, 0xBF})
	// The version first: another one may hold anything.
	var v struct {
		Schema json.RawMessage `json:"schema"`
	}
	if err := json.Unmarshal(raw, &v); err != nil {
		return nil, jsonError(raw, err)
	}
	if len(v.Schema) == 0 {
		return nil, refuse("missing", "schema")
	}
	if string(v.Schema) != fmt.Sprint(Schema) {
		return nil, refuse("schema", Schema)
	}
	var m Manifest
	if err := json.Unmarshal(raw, &m); err != nil {
		return nil, jsonError(raw, err)
	}
	if err := m.check(); err != nil {
		return nil, err
	}
	return &m, nil
}

// jsonError says where plugin.json is not what it should be.
func jsonError(raw []byte, err error) error {
	if errors.Is(err, errTextType) {
		return errTextType
	}
	var te *json.UnmarshalTypeError
	if errors.As(err, &te) && te.Field != "" {
		return refuse("type", te.Field)
	}
	var se *json.SyntaxError
	if errors.As(err, &se) {
		at := min(max(int(se.Offset), 0), len(raw))
		return refuse("json", 1+bytes.Count(raw[:at], []byte("\n")), se)
	}
	return refuse("jsonOther", err)
}

func (m *Manifest) check() error {
	if m.ID == "" {
		return refuse("missing", "id")
	}
	if !ValidID(m.ID) {
		return refuse("id", maxID)
	}
	if m.Version == "" {
		return refuse("missing", "version")
	}
	if !versionRe.MatchString(m.Version) {
		return refuse("version")
	}
	if m.MinApp != "" && !appRe.MatchString(m.MinApp) {
		return refuse("minApp")
	}
	if err := checkName("name", m.Name); err != nil {
		return err
	}
	if err := checkText("description", m.Description, maxDesc); err != nil {
		return err
	}
	if err := checkLine("author", m.Author, maxName); err != nil {
		return err
	}
	if err := checkLine("license", m.License, maxName); err != nil {
		return err
	}
	if err := checkLine("homepage", m.Homepage, maxURL); err != nil {
		return err
	}
	if m.Homepage != "" && !httpsURL(m.Homepage) {
		return refuse("homepage")
	}
	if len(m.Shaders)+len(m.HdrPresets)+len(m.Themes) == 0 {
		return refuse("empty")
	}
	if err := checkItems("shaders", len(m.Shaders), func(i int) (string, Text) { return m.Shaders[i].ID, m.Shaders[i].Name }); err != nil {
		return err
	}
	for i := range m.Shaders {
		if err := m.Shaders[i].check(fmt.Sprintf("shaders[%d]", i)); err != nil {
			return err
		}
	}
	if err := checkItems("hdrPresets", len(m.HdrPresets), func(i int) (string, Text) { return m.HdrPresets[i].ID, m.HdrPresets[i].Name }); err != nil {
		return err
	}
	for i := range m.HdrPresets {
		if err := m.HdrPresets[i].check(fmt.Sprintf("hdrPresets[%d]", i)); err != nil {
			return err
		}
	}
	if err := checkItems("themes", len(m.Themes), func(i int) (string, Text) { return m.Themes[i].ID, m.Themes[i].Name }); err != nil {
		return err
	}
	for i := range m.Themes {
		if err := m.Themes[i].check(fmt.Sprintf("themes[%d]", i)); err != nil {
			return err
		}
	}
	return nil
}

func (s *Shader) check(at string) error {
	if err := checkText(at+".description", s.Description, maxDesc); err != nil {
		return err
	}
	if s.For == "" {
		s.For = "all"
	}
	if !slices.Contains(fors, s.For) {
		return refuse("choice", at+".for", clip(s.For), strings.Join(fors, " / "))
	}
	if len(s.Files) == 0 {
		return refuse("missing", at+".files")
	}
	if len(s.Files) > maxFiles {
		return refuse("count", at+".files", maxFiles)
	}
	return nil
}

func (p *HdrPreset) check(at string) error {
	if p.Curve == "" {
		return refuse("missing", at+".curve")
	}
	if !slices.Contains(Curves, p.Curve) {
		return refuse("choice", at+".curve", clip(p.Curve), strings.Join(Curves, " / "))
	}
	if p.Gamut == "" {
		p.Gamut = "perceptual"
	}
	if !slices.Contains(Gamuts, p.Gamut) {
		return refuse("choice", at+".gamut", clip(p.Gamut), strings.Join(Gamuts, " / "))
	}
	if !(p.ContrastRecovery >= 0 && p.ContrastRecovery <= 1) {
		return refuse("range", at+".contrastRecovery", 0, 1)
	}
	if p.TargetPeak != 0 && (p.TargetPeak < minTarget || p.TargetPeak > maxTarget) {
		return refuse("range", at+".targetPeak", minTarget, maxTarget)
	}
	if p.ComputePeak == nil {
		on := true
		p.ComputePeak = &on
	}
	return nil
}

func (t *Theme) check(at string) error {
	if t.Light.empty() && t.Dark.empty() {
		return refuse("missing", at+".light / dark")
	}
	if err := t.Light.check(at+".light", lightInk); err != nil {
		return err
	}
	return t.Dark.check(at+".dark", darkInk)
}

func (c *Colors) empty() bool { return c == nil || *c == Colors{} }

func (c *Colors) check(at string, ink [2]string) error {
	if c == nil {
		return nil
	}
	for _, f := range []struct {
		name string
		v    *string
		bg   bool
	}{{"accent", &c.Accent, false}, {"window", &c.Window, true}, {"canvas", &c.Canvas, true}, {"raised", &c.Raised, true}, {"sunken", &c.Sunken, true}} {
		if *f.v == "" {
			continue
		}
		field := at + "." + f.name
		if !colorRe.MatchString(*f.v) {
			return refuse("color", field)
		}
		*f.v = strings.ToLower(*f.v)
		if !f.bg {
			continue
		}
		// The text colours stay the app's: both have to be readable on it.
		for i, need := range [2]float64{7, 4.5} {
			if got := contrast(*f.v, ink[i]); got < need {
				return refuse("contrast", field, floor1(got), ink[i], need)
			}
		}
	}
	return nil
}

/* ---------- Pieces ---------- */

// checkItems checks a list's length, ids and names.
func checkItems(at string, n int, item func(int) (string, Text)) error {
	if n > maxItems {
		return refuse("count", at, maxItems)
	}
	seen := map[string]bool{}
	for i := range n {
		id, name := item(i)
		field := fmt.Sprintf("%s[%d]", at, i)
		if id == "" {
			return refuse("missing", field+".id")
		}
		if len(id) > maxID || !itemRe.MatchString(id) {
			return refuse("itemId", field+".id", maxID)
		}
		if seen[id] {
			return refuse("twice", field+".id", id)
		}
		seen[id] = true
		if err := checkName(field+".name", name); err != nil {
			return err
		}
	}
	return nil
}

func checkName(at string, t Text) error {
	if strings.TrimSpace(t.In(i18n.ZhCN)) == "" {
		return refuse("missing", at)
	}
	return checkText(at, t, maxName)
}

func checkText(at string, t Text, limit int) error {
	if len(t) > maxItems {
		return refuse("count", at, maxItems)
	}
	for lang, s := range t {
		field := at
		if lang != "" {
			field += "." + clip(lang)
		}
		if err := checkLine(field, s, limit); err != nil {
			return err
		}
	}
	return nil
}

// checkLine takes one line of text without control characters or marks that
// turn the writing around (a name could show as another one).
func checkLine(at, s string, limit int) error {
	if utf8.RuneCountInString(s) > limit {
		return refuse("long", at, limit)
	}
	for _, r := range s {
		if unicode.IsControl(r) || unicode.Is(unicode.Bidi_Control, r) || r == '\u2028' || r == '\u2029' || r == utf8.RuneError {
			return refuse("chars", at)
		}
	}
	return nil
}

// httpsURL is a plain https address: a host, no name or password in it.
func httpsURL(s string) bool {
	rest, ok := strings.CutPrefix(s, "https://")
	host, _, _ := strings.Cut(rest, "/")
	return ok && host != "" && !strings.ContainsAny(s, " \\\"'<>`") && !strings.Contains(host, "@")
}

// clip shortens what a message repeats from the file.
func clip(s string) string {
	r := []rune(strings.Map(func(r rune) rune {
		if unicode.IsControl(r) {
			return ' '
		}
		return r
	}, s))
	if len(r) > 60 {
		return string(r[:60]) + "…"
	}
	return string(r)
}
