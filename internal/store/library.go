package store

import (
	"slices"
	"strings"
)

// Content types for independent local media libraries.
const (
	LibraryTypeMovie = "movie"
	LibraryTypeTV    = "tv"
	LibraryTypeAnime = "anime"
	LibraryTypeVR    = "vr"
	LibraryTypeMixed = "mixed"
)

// Per-library scrape modes.
const (
	ScrapeModeInherit    = ""
	ScrapeModeLocalOnly  = "local_only"
	ScrapeModeLocalFirst = "local_first"
	ScrapeModeOnline     = "online"
	ScrapeModeOff        = "off"
)

// Per-library NFO write-back policies.
const (
	SaveNfoInherit = ""
	SaveNfoOn      = "on"
	SaveNfoOff     = "off"
)

// Per-library MediaInfo persistence policies (inspired by Emby StrmAssistant).
const (
	MediaInfoModeCache   = ""        // read existing *-mediainfo.json + remember played/probed info in local cache
	MediaInfoModePersist = "persist" // also write Emby/StrmAssistant-compatible *-mediainfo.json files
	MediaInfoModeRestore = "restore" // only restore from *-mediainfo.json / cache; skip live detail probing
	MediaInfoModeOff     = "off"     // disable persistence and sidecar reading
)

const (
	DefaultLibraryMaxDepth = 10
	DefaultLibraryMaxItems = 100000
	MaxLibraryDepthLimit   = 32
	MaxLibraryItemsLimit   = 500000
)

// LocalLibrary is an Emby/Jellyfin-style local media library that aggregates
// one or more local/UNC directories under a shared content type, scan policy,
// scrape strategy, and view preferences.
type LocalLibrary struct {
	ID         string              `json:"id"`
	Name       string              `json:"name"`
	Type       string              `json:"type"`
	Folders    []string            `json:"folders"`
	Pinned     bool                `json:"pinned"`
	ShowOnHome bool                `json:"showOnHome"`
	ViewMode   string              `json:"viewMode,omitempty"`  // "" (type default) | "poster" | "backdrop" | "folder" | "list"
	SortBy     string              `json:"sortBy,omitempty"`    // "" | "added" | "release" | "name" | "year" | "rating" | "random"
	SortOrder  string              `json:"sortOrder,omitempty"` // "" | "asc" | "desc"
	Scan       LibraryScanPolicy   `json:"scan"`
	Scrape     LibraryScrapePolicy `json:"scrape"`
	CreatedAt  int64               `json:"createdAt"`
}

// LibraryScanPolicy controls how a local library's directories are walked.
type LibraryScanPolicy struct {
	MaxDepth      int      `json:"maxDepth,omitempty"`      // 0 = DefaultLibraryMaxDepth
	MaxItems      int      `json:"maxItems,omitempty"`      // 0 = DefaultLibraryMaxItems
	ExcludeDirs   []string `json:"excludeDirs,omitempty"`   // directory names or path keywords to skip
	Rescan        string   `json:"rescan,omitempty"`        // "" (incremental on start) | "start" | "12h" | "24h" | "manual"
	IncludeExtra  bool     `json:"includeExtra,omitempty"`  // keep trailers/samples as top-level items
	MediaInfoMode string   `json:"mediaInfoMode,omitempty"` // "" (cache) | "persist" | "restore" | "off"
	MediaInfoDir  string   `json:"mediaInfoDir,omitempty"`  // optional root folder mirroring *-mediainfo.json files
}

// LibraryScrapePolicy overrides global scraping behavior for files belonging
// to this library.
type LibraryScrapePolicy struct {
	Mode       string   `json:"mode,omitempty"`       // "" | "local_only" | "local_first" | "online" | "off"
	NFOOnline  *bool    `json:"nfoOnline,omitempty"`  // nil = inherit global Settings.ScrapeNFOOnline
	Providers  []string `json:"providers,omitempty"`  // empty = type default / global
	OwnSources []string `json:"ownSources,omitempty"` // empty = global own sources; non-empty restricts/orders
	Language   string   `json:"language,omitempty"`   // empty = global Settings.ScrapeLanguage
	SaveNfo    string   `json:"saveNfo,omitempty"`    // "" (inherit) | "on" | "off"
	AutoScrape *bool    `json:"autoScrape,omitempty"` // nil = true for non-off modes
}

// EffectiveMaxDepth returns the directory recursion depth limit for lib.
func (l LocalLibrary) EffectiveMaxDepth() int {
	if l.Scan.MaxDepth <= 0 {
		return DefaultLibraryMaxDepth
	}
	return min(l.Scan.MaxDepth, MaxLibraryDepthLimit)
}

// EffectiveMaxItems returns the safety cap for scanned items in lib.
func (l LocalLibrary) EffectiveMaxItems() int {
	if l.Scan.MaxItems <= 0 {
		return DefaultLibraryMaxItems
	}
	return min(l.Scan.MaxItems, MaxLibraryItemsLimit)
}

// EffectiveViewMode returns the default browsing view for lib.
func (l LocalLibrary) EffectiveViewMode() string {
	switch l.ViewMode {
	case "poster", "backdrop", "folder", "list":
		return l.ViewMode
	}
	if l.Type == LibraryTypeVR {
		return "backdrop"
	}
	return "poster"
}

// NormalizeLocalLibrary cleans and validates a LocalLibrary record in a
// cross-platform-safe way (without corrupting another OS's saved paths).
func NormalizeLocalLibrary(lib LocalLibrary) LocalLibrary {
	lib.ID = strings.TrimSpace(lib.ID)
	lib.Name = strings.TrimSpace(lib.Name)
	switch lib.Type {
	case LibraryTypeMovie, LibraryTypeTV, LibraryTypeAnime, LibraryTypeVR, LibraryTypeMixed:
	default:
		lib.Type = LibraryTypeMixed
	}
	lib.Folders = CleanLibraryFolders(lib.Folders)
	switch lib.ViewMode {
	case "", "poster", "backdrop", "folder", "list":
	default:
		lib.ViewMode = ""
	}
	switch lib.SortBy {
	case "", "added", "release", "name", "year", "rating", "random":
	default:
		lib.SortBy = ""
	}
	switch lib.SortOrder {
	case "", "asc", "desc":
	default:
		lib.SortOrder = ""
	}

	if lib.Scan.MaxDepth < 0 {
		lib.Scan.MaxDepth = 0
	} else if lib.Scan.MaxDepth > MaxLibraryDepthLimit {
		lib.Scan.MaxDepth = MaxLibraryDepthLimit
	}
	if lib.Scan.MaxItems < 0 {
		lib.Scan.MaxItems = 0
	} else if lib.Scan.MaxItems > MaxLibraryItemsLimit {
		lib.Scan.MaxItems = MaxLibraryItemsLimit
	}
	switch lib.Scan.Rescan {
	case "", "start", "12h", "24h", "manual":
	default:
		lib.Scan.Rescan = ""
	}
	switch lib.Scan.MediaInfoMode {
	case MediaInfoModeCache, MediaInfoModePersist, MediaInfoModeRestore, MediaInfoModeOff:
	default:
		lib.Scan.MediaInfoMode = MediaInfoModeCache
	}
	lib.Scan.MediaInfoDir = cleanLibraryPath(lib.Scan.MediaInfoDir)
	lib.Scan.ExcludeDirs = cleanStringList(lib.Scan.ExcludeDirs, false, 100)

	switch lib.Scrape.Mode {
	case ScrapeModeInherit, ScrapeModeLocalOnly, ScrapeModeLocalFirst, ScrapeModeOnline, ScrapeModeOff:
	default:
		lib.Scrape.Mode = ScrapeModeInherit
	}
	switch lib.Scrape.SaveNfo {
	case SaveNfoInherit, SaveNfoOn, SaveNfoOff:
	default:
		lib.Scrape.SaveNfo = SaveNfoInherit
	}
	lib.Scrape.Providers = cleanStringList(lib.Scrape.Providers, true, 16)
	lib.Scrape.OwnSources = cleanStringList(lib.Scrape.OwnSources, false, 20)
	lib.Scrape.Language = strings.TrimSpace(lib.Scrape.Language)
	return lib
}

// CleanLibraryFolders normalizes and deduplicates library root paths while
// preserving both Windows drive/UNC paths and POSIX paths across platforms.
func CleanLibraryFolders(folders []string) []string {
	out := make([]string, 0, len(folders))
	seen := make(map[string]bool, len(folders))
	for _, raw := range folders {
		p := cleanLibraryPath(raw)
		if p == "" {
			continue
		}
		k := libraryPathKey(p)
		if seen[k] {
			continue
		}
		seen[k] = true
		out = append(out, p)
	}
	return out
}

func isWinDriveOrUNC(p string) bool {
	if len(p) >= 2 && p[1] == ':' && ((p[0] >= 'a' && p[0] <= 'z') || (p[0] >= 'A' && p[0] <= 'Z')) {
		return true
	}
	return strings.HasPrefix(p, `\\`)
}

func cleanLibraryPath(raw string) string {
	p := strings.TrimSpace(raw)
	if p == "" {
		return ""
	}
	if isWinDriveOrUNC(p) {
		p = strings.ReplaceAll(p, "/", `\`)
		if len(p) == 2 && p[1] == ':' {
			return p + `\`
		}
		if len(p) == 3 && p[1] == ':' && p[2] == '\\' {
			return p
		}
		return strings.TrimRight(p, `\`)
	}
	if p == "/" {
		return "/"
	}
	return strings.TrimRight(p, "/")
}

func libraryPathKey(p string) string {
	if isWinDriveOrUNC(p) {
		return strings.ToLower(strings.TrimRight(strings.ReplaceAll(p, `\`, "/"), "/"))
	}
	return strings.TrimRight(p, "/")
}

func cleanStringList(in []string, lower bool, limit int) []string {
	if len(in) == 0 {
		return nil
	}
	var out []string
	for _, s := range in {
		s = strings.TrimSpace(s)
		if lower {
			s = strings.ToLower(s)
		}
		if s == "" || slices.Contains(out, s) {
			continue
		}
		out = append(out, s)
		if len(out) >= limit {
			break
		}
	}
	return out
}
