package extcat

import (
	"strings"
	"testing"
)

func TestNewer(t *testing.T) {
	for _, c := range []struct {
		a, b string
		want bool
	}{
		{"1.1", "1.0", true},
		{"1.0", "1.1", false},
		{"1.0", "1.0", false},
		{"1.10", "1.9", true},
		{"2.0", "1.9", true},
		{"v1.1", "1.0", true},
		// A copy installed before two-part versions is 1.0.
		{"1.1", "1.5.1", true},
		{"1.0", "1.5.1", false},
		{"1.0", "3.2.0", false},
		{"1.0", "", true},
		{"x", "1.0", false},
		{"", "", false},
	} {
		if got := Newer(c.a, c.b); got != c.want {
			t.Errorf("Newer(%q, %q) = %v, want %v", c.a, c.b, got, c.want)
		}
	}
}

func TestPackageVersionsHaveTwoParts(t *testing.T) {
	for _, p := range Packages {
		if _, ok := parseVersion(p.Version); !ok || strings.Count(p.Version, ".") != 1 {
			t.Errorf("%s: version %q", p.ID, p.Version)
		}
	}
	if got := ZipName("ext-hdr-falsecolor", "1.0"); got != "hdr-analysis-1.0.zip" {
		t.Errorf("zip name %q", got)
	}
	if got := ZipNameFor("ext-bdj-menu", "1.0", "windows-amd64"); got != "bdj-menu-1.0.zip" {
		t.Errorf("windows zip name %q", got)
	}
	if got := ZipNameFor("ext-bdj-menu", "1.0", "darwin-arm64"); got != "bdj-menu-1.0-darwin-arm64.zip" {
		t.Errorf("darwin zip name %q", got)
	}
}

func TestPlatformMatchingAndCompat(t *testing.T) {
	m := &Manifest{
		Schema: Schema,
		Extensions: []Entry{
			// Legacy untagged Windows entry comes first for old Windows clients.
			{ID: "ext-bdj-menu", Version: "1.0", URL: "bdj-menu-1.0.zip"},
			{ID: "ext-bdj-menu", Platform: "darwin-arm64", Version: "1.0", URL: "bdj-menu-1.0-darwin-arm64.zip"},
			{ID: "ext-enhance", Version: "1.0", URL: "enhance-1.0.zip"},
		},
	}
	if e := m.FindFor("ext-bdj-menu", "windows-amd64"); e == nil || e.URL != "bdj-menu-1.0.zip" {
		t.Fatalf("windows-amd64 got %+v", e)
	}
	if e := m.FindFor("ext-bdj-menu", "darwin-arm64"); e == nil || e.URL != "bdj-menu-1.0-darwin-arm64.zip" {
		t.Fatalf("darwin-arm64 got %+v", e)
	}
	if e := m.FindFor("ext-bdj-menu", "linux-amd64"); e != nil {
		t.Fatalf("linux-amd64 should not match Windows legacy BD-J: %+v", e)
	}
	for _, plat := range []string{"windows-amd64", "darwin-arm64", "linux-amd64"} {
		if e := m.FindFor("ext-enhance", plat); e == nil || e.URL != "enhance-1.0.zip" {
			t.Fatalf("ext-enhance on %s got %+v", plat, e)
		}
	}
}

// The snapshot in the app: nothing in it dropped as unreadable, every
// published package there, its zips on the release and its mirrors.
func TestBuiltin(t *testing.T) {
	m := Builtin()
	if m == nil || len(m.Extensions) != strings.Count(string(builtinJSON), `"sha256"`) {
		t.Fatalf("snapshot: %+v", m)
	}
	for _, e := range m.Extensions {
		if !strings.HasPrefix(e.URL, releaseURL) {
			t.Errorf("%s: %s", e.ID, e.URL)
		}
		us := MirrorURLs(e.URL)
		if len(us) != len(mirrors) || !strings.HasSuffix(us[0], "/"+e.URL) || !strings.HasPrefix(us[0], "https://") {
			t.Errorf("mirrors of %s: %v", e.URL, us)
		}
	}
	for _, p := range Packages {
		if p.ID == "ext-speech-subtitles" {
			continue // not published yet
		}
		if m.FindFor(p.ID, DefaultWindowsPlatform) == nil {
			t.Errorf("%s is missing", p.ID)
		}
	}
	if us := MirrorURLs("https://github.com/WhiteBr1ck/MyPlayerGO/releases/download/v0.1.0/x.exe"); us != nil {
		t.Errorf("the app itself has no mirrors: %v", us)
	}
}
