package library

import (
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// IndexVersion tracks the serialized format of <AccountDir>/libraries/<id>.json.
const IndexVersion = 3

// DirSnapshotVersion tracks the directory-level incremental snapshot schema
// stored inside RootSnapshot. Older v3 indexes (DirSnapVersion == 0) still load
// immediately for first-screen rendering and upgrade transparently on next scan.
const DirSnapshotVersion = 1

// SidecarStamp fingerprints a matched NFO or artwork file so incremental
// rescans detect in-place edits or replacements without a full rescan.
type SidecarStamp struct {
	RelPath string `json:"p"`
	Size    int64  `json:"s"`
	ModNano int64  `json:"m"`
}

// Entry is one indexed video file (or BDMV disc folder) in a local library.
type Entry struct {
	ID           string         `json:"id"`
	Root         string         `json:"root"`
	RelDir       string         `json:"relDir"` // slash path relative to Root ("/" at root)
	Path         string         `json:"path"`
	Name         string         `json:"name"`
	Size         int64          `json:"size"`
	ModTime      int64          `json:"modTime"` // unix ms
	IsBDMV       bool           `json:"isBdmv,omitempty"`
	IsStrm       bool           `json:"isStrm,omitempty"`
	Extra        bool           `json:"extra,omitempty"`
	HasNfo       bool           `json:"hasNfo,omitempty"`
	HasPoster    bool           `json:"hasPoster,omitempty"`
	HasBackdrop  bool           `json:"hasBackdrop,omitempty"`
	NfoFiles     []SidecarStamp `json:"nfoFiles,omitempty"`
	PosterFile   *SidecarStamp  `json:"posterFile,omitempty"`
	BackdropFile *SidecarStamp  `json:"backdropFile,omitempty"`
	PartLabel    string         `json:"partLabel,omitempty"`
	PartOrder    int            `json:"partOrder,omitempty"`
	// Heuristic show/episode metadata computed during scan.
	ShowDir    string `json:"showDir,omitempty"`
	ShowName   string `json:"showName,omitempty"`
	ShowSeason bool   `json:"showSeason,omitempty"`
	Season     int    `json:"season,omitempty"`
	SeasonSet  bool   `json:"seasonSet,omitempty"` // true when Season (including 0 for Specials) is explicit
	Episode    int    `json:"episode,omitempty"`
	Category   string `json:"category,omitempty"` // "" | "main" | "special" | "bonus"
}

// DirSnapshot records lightweight directory-level metadata for incremental
// rescans without duplicating full Entry payloads (EntryIdx references
// RootSnapshot.Entries by slice index).
type DirSnapshot struct {
	ModNano        int64         `json:"m"`
	SubDirs        []string      `json:"d,omitempty"`
	EntryIdx       []int         `json:"ei,omitempty"`
	IsBDMV         bool          `json:"b,omitempty"`
	InExtraDir     bool          `json:"x,omitempty"`
	TvshowNfo      *SidecarStamp `json:"tv,omitempty"`
	FolderPoster   *SidecarStamp `json:"p,omitempty"`
	FolderBackdrop *SidecarStamp `json:"bg,omitempty"`
	DirMtimeValid  bool          `json:"v,omitempty"`
}

// RootSnapshot holds the last indexed state of one root directory in a library.
type RootSnapshot struct {
	Root           string                 `json:"root"`
	ScannedAt      int64                  `json:"scannedAt"`
	Offline        bool                   `json:"offline,omitempty"`
	DirSnapVersion int                    `json:"dirSnapVersion,omitempty"`
	ConfigSig      string                 `json:"configSig,omitempty"`
	Truncated      bool                   `json:"truncated,omitempty"`
	DirMods        map[string]int64       `json:"dirMods,omitempty"`
	Dirs           map[string]DirSnapshot `json:"dirs,omitempty"`
	Entries        []Entry                `json:"entries"`
}

// Index is the persisted per-library file index.
type Index struct {
	Version   int                     `json:"version"`
	LibraryID string                  `json:"libraryId"`
	ScannedAt int64                   `json:"scannedAt"`
	Roots     map[string]RootSnapshot `json:"roots"`
}

// ScanStatus reports the live or last-completed scan state of one library.
type ScanStatus struct {
	LibraryID    string   `json:"libraryId"`
	Running      bool     `json:"running"`
	Phase        string   `json:"phase"` // "" | "walking" | "local-meta" | "done" | "cancelled" | "error"
	ScannedDirs  int      `json:"scannedDirs"`
	ScannedFiles int      `json:"scannedFiles"`
	TotalItems   int      `json:"totalItems"`
	UnitCount    int      `json:"unitCount"`
	Added        int      `json:"added"`
	Removed      int      `json:"removed"`
	OfflineRoots []string `json:"offlineRoots,omitempty"`
	LastScanned  int64    `json:"lastScanned,omitempty"`
	Error        string   `json:"error,omitempty"`
}

// ScanStats records directory-level incremental scan telemetry.
type ScanStats struct {
	ReadDirs         int `json:"readDirs"`
	ReusedDirs       int `json:"reusedDirs"`
	StatCalls        int `json:"statCalls"`
	FullFallbackDirs int `json:"fullFallbackDirs"`
}

// ScanOptions controls incremental vs forced full scanning behavior.
type ScanOptions struct {
	Full bool
	// ForceCoarseMtimeCheck, when set in tests, overrides the clock used for
	// coarse-mtime safety checks. Zero defaults to time.Now.
	Now func() int64
}

// ScanResult summarizes a completed library scan for downstream indexing/scraping.
type ScanResult struct {
	Status     ScanStatus
	Full       bool
	RunID      uint64
	AccountDir string
	Stats      ScanStats
	Added      []Entry
	Changed    []Entry
	Removed    []string // file paths removed from the index
	All        []Entry
}

// Query specifies filtering, sorting, and pagination over a local library.
type Query struct {
	Filter    string `json:"filter,omitempty"`    // "" | "all" | "unplayed" | "played" | "favorite" | "resumable" | "unmatched"
	Kind      string `json:"kind,omitempty"`      // "" | "all" | "movie" | "show"
	Genre     string `json:"genre,omitempty"`
	Actor     string `json:"actor,omitempty"`
	Year      int    `json:"year,omitempty"`
	Folder    string `json:"folder,omitempty"`    // one of library's configured root folders
	Search    string `json:"search,omitempty"`
	SortBy    string `json:"sortBy,omitempty"`    // "added" | "release" | "name" | "year" | "rating" | "random"
	SortOrder string `json:"sortOrder,omitempty"` // "asc" | "desc"
	Seed      int64  `json:"seed,omitempty"`      // stable seed for random sort pagination
	Start     int    `json:"start,omitempty"`
	Limit     int    `json:"limit,omitempty"`
}

// MoviePart is one disc/part of a multi-part stacked movie (e.g. CD1..CD10).
type MoviePart struct {
	Label    string        `json:"label"`
	Order    int           `json:"order"`
	Item     vfs.MediaItem `json:"item"`
	Watched  bool          `json:"watched"`
	Progress float64       `json:"progress,omitempty"`
	PlayedAt int64         `json:"playedAt,omitempty"`
}

// Card is one top-level display unit in a local library grid (a movie/video
// or an aggregated multi-season show).
type Card struct {
	Kind          string         `json:"kind"` // "movie" | "show"
	Key           string         `json:"key"`
	Title         string         `json:"title"`
	OriginalTitle string         `json:"originalTitle,omitempty"`
	Year          int            `json:"year,omitempty"`
	ReleaseDate   string         `json:"releaseDate,omitempty"`
	PartLabel     string         `json:"partLabel,omitempty"`
	PartCount     int            `json:"partCount,omitempty"`
	Parts         []MoviePart    `json:"parts,omitempty"`
	ResumePart    int            `json:"resumePart,omitempty"`
	Rating        float64        `json:"rating,omitempty"`
	PosterURL     string         `json:"posterUrl,omitempty"`
	BackdropURL   string         `json:"backdropUrl,omitempty"`
	Genres        []string       `json:"genres,omitempty"`
	Tags          []string       `json:"tags,omitempty"`
	Actors        []string       `json:"actors,omitempty"`
	AddedAt       int64          `json:"addedAt,omitempty"`
	Matched       bool           `json:"matched"`
	Watched       bool           `json:"watched"`
	Favorite      bool           `json:"favorite"`
	Progress      float64        `json:"progress,omitempty"`
	Item          *vfs.MediaItem `json:"item,omitempty"`
	ShowPath      string         `json:"showPath,omitempty"`
	EpisodeCount  int            `json:"episodeCount,omitempty"`
	SpecialCount  int            `json:"specialCount,omitempty"`
	ExtraCount    int            `json:"extraCount,omitempty"`
	WatchedCount  int            `json:"watchedCount,omitempty"`
	SeasonCount   int            `json:"seasonCount,omitempty"`
	Sample        *vfs.MediaItem `json:"sample,omitempty"`
	EpisodeIDs    []string       `json:"episodeIds,omitempty"`
	RootFolders   []string       `json:"rootFolders,omitempty"`
}

// ActorFacet summarizes one actor/voice actor present in the library and the
// number of cards (movies/shows) they appear in.
type ActorFacet struct {
	Name  string `json:"name"`
	Count int    `json:"count"`
}

// Facets lists the available filter values across the whole library.
type Facets struct {
	Genres  []string     `json:"genres"`
	Actors  []ActorFacet `json:"actors,omitempty"`
	Years   []int        `json:"years"`
	Folders []string     `json:"folders"`
}

// Page is a paginated query result for LocalLibraryView.
type Page struct {
	Items        []Card   `json:"items"`
	Total        int      `json:"total"`
	TotalFiles   int      `json:"totalFiles"`
	Facets       Facets   `json:"facets"`
	OfflineRoots []string `json:"offlineRoots,omitempty"`
}

// ShowEpisode is one episode (main, special, or bonus extra) within a show.
type ShowEpisode struct {
	Item     vfs.MediaItem `json:"item"`
	Season   int           `json:"season"`
	Episode  int           `json:"episode"`
	Category string        `json:"category,omitempty"` // "main" | "special" | "bonus"
	Conflict bool          `json:"conflict,omitempty"` // true when another file shares the same (Season, Episode)
}

// ShowDetail holds all episodes and bonus extras of a show merged across the
// library's folders.
type ShowDetail struct {
	Key           string        `json:"key"`
	Title         string        `json:"title"`
	PosterURL     string        `json:"posterUrl,omitempty"`
	BackdropURL   string        `json:"backdropUrl,omitempty"`
	Episodes      []ShowEpisode `json:"episodes"`
	Extras        []ShowEpisode `json:"extras,omitempty"`
	ConflictCount int           `json:"conflictCount,omitempty"`
	RootFolders   []string      `json:"rootFolders,omitempty"`
}

// MetaSnapshot is the lightweight metadata projection QueryIndex needs from
// scrape.Store without coupling internal/library to HTTP/service internals.
type MetaSnapshot struct {
	Found         bool
	Source        string
	ID            int
	Kind          string // "movie" | "tv"
	Title         string
	OriginalTitle string
	Year          int
	ReleaseDate   string
	Rating        float64
	Genres        []string
	Tags          []string
	Actors        []string
	PosterURL     string
	BackdropURL   string
	StillURL      string
	Season        int
	SeasonZero    bool
	Episode       int
	WorkKey       string
}

// QueryContext supplies user state and cached metadata for library queries.
type QueryContext struct {
	Watched          map[string]bool
	Favorites        map[string]bool
	Progress         map[string]float64 // keyed by mediaId or normalized path
	PlayedAt         map[string]int64   // latest playback timestamp (unix ms), keyed by mediaId or normalized path
	ShowScrapedTitle bool
	MetaOf           func(key string) MetaSnapshot
}

// HomeLibrary is a lightweight home-page slice of one ShowOnHome local library.
type HomeLibrary struct {
	Library        store.LocalLibrary `json:"library"`
	Total          int                `json:"total"`
	TotalFiles     int                `json:"totalFiles"`
	CoverURL       string             `json:"coverUrl,omitempty"`
	CoverPosterURL string             `json:"coverPosterUrl,omitempty"`
	OfflineRoots   []string           `json:"offlineRoots,omitempty"`
	Items          []Card             `json:"items"`
}

// HomePayload aggregates ShowOnHome local libraries and hero candidates for HomeView.
type HomePayload struct {
	Libraries []HomeLibrary   `json:"libraries"`
	Hero      []vfs.MediaItem `json:"hero"`
}
