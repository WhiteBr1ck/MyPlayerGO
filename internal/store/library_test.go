package store

import (
	"reflect"
	"testing"
)

func TestNormalizeLocalLibrary(t *testing.T) {
	off := false
	in := LocalLibrary{
		ID:      " lib-1 ",
		Name:    "  电影  ",
		Type:    "unknown",
		Folders: []string{`D:\Movies\`, `d:/movies`, `E:\STRM\Movies`, `D:\`, ``, `  `},
		ViewMode: "invalid",
		SortBy:   "bogus",
		SortOrder: "weird",
		Scan: LibraryScanPolicy{
			MaxDepth:    99,
			MaxItems:    -5,
			Rescan:      "invalid",
			ExcludeDirs: []string{" Extras ", "Extras", "", "@eaDir"},
		},
		Scrape: LibraryScrapePolicy{
			Mode:      "bad",
			NFOOnline: &off,
			Providers: []string{" TMDB ", "tmdb", "Bangumi"},
			SaveNfo:   "off",
		},
	}
	got := NormalizeLocalLibrary(in)
	if got.ID != "lib-1" || got.Name != "电影" || got.Type != LibraryTypeMixed {
		t.Fatalf("basic fields: %+v", got)
	}
	wantFolders := []string{`D:\Movies`, `E:\STRM\Movies`, `D:\`}
	if !reflect.DeepEqual(got.Folders, wantFolders) {
		t.Fatalf("folders = %v, want %v", got.Folders, wantFolders)
	}
	if got.ViewMode != "" || got.SortBy != "" || got.SortOrder != "" {
		t.Fatalf("view/sort not cleared: %+v", got)
	}
	if got.Scan.MaxDepth != MaxLibraryDepthLimit || got.Scan.MaxItems != 0 || got.Scan.Rescan != "" {
		t.Fatalf("scan policy: %+v", got.Scan)
	}
	if !reflect.DeepEqual(got.Scan.ExcludeDirs, []string{"Extras", "@eaDir"}) {
		t.Fatalf("excludeDirs: %v", got.Scan.ExcludeDirs)
	}
	if got.Scrape.Mode != ScrapeModeInherit || got.Scrape.SaveNfo != SaveNfoOff {
		t.Fatalf("scrape policy: %+v", got.Scrape)
	}
	if !reflect.DeepEqual(got.Scrape.Providers, []string{"tmdb", "bangumi"}) {
		t.Fatalf("providers: %v", got.Scrape.Providers)
	}
}

func TestLocalLibraryEffectiveDefaults(t *testing.T) {
	vr := LocalLibrary{Type: LibraryTypeVR}
	if vr.EffectiveViewMode() != "backdrop" {
		t.Fatalf("VR default view = %q, want backdrop", vr.EffectiveViewMode())
	}
	mov := LocalLibrary{Type: LibraryTypeMovie}
	if mov.EffectiveViewMode() != "poster" {
		t.Fatalf("movie default view = %q, want poster", mov.EffectiveViewMode())
	}
	if mov.EffectiveMaxDepth() != DefaultLibraryMaxDepth || mov.EffectiveMaxItems() != DefaultLibraryMaxItems {
		t.Fatalf("effective scan defaults: depth=%d items=%d", mov.EffectiveMaxDepth(), mov.EffectiveMaxItems())
	}
}

func TestLocalLibraryPersistedPerAccount(t *testing.T) {
	dir := t.TempDir()
	m := NewManagerAt(dir, dir)
	lib := NormalizeLocalLibrary(LocalLibrary{
		ID:         "lib-movies",
		Name:       "电影",
		Type:       LibraryTypeMovie,
		Folders:    []string{`D:\Movies`, `D:\STRM\Movies`},
		Pinned:     true,
		ShowOnHome: true,
		Scrape:     LibraryScrapePolicy{Mode: ScrapeModeLocalOnly, SaveNfo: SaveNfoOff},
	})
	if err := m.Update(func(st *State) {
		st.Libraries = []LocalLibrary{lib}
	}); err != nil {
		t.Fatal(err)
	}

	m2 := NewManagerAt(dir, dir)
	got := m2.Snapshot().Libraries
	if len(got) != 1 || got[0].ID != "lib-movies" || len(got[0].Folders) != 2 || got[0].Scrape.Mode != ScrapeModeLocalOnly {
		t.Fatalf("reloaded libraries: %+v", got)
	}

	// Creating a second account starts with empty libraries.
	p2, err := m2.CreateAccount(LocalProfile{Name: "Guest"}, false)
	if err != nil {
		t.Fatal(err)
	}
	other, err := m2.AccountFileOf(p2.ID)
	if err != nil {
		t.Fatal(err)
	}
	if len(other.Libraries) != 0 {
		t.Fatalf("other account should not inherit libraries: %+v", other.Libraries)
	}
}
