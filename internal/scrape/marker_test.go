package scrape

import (
	"errors"
	"testing"
)

// The id of a show's folder names no film in it; a film's own folder does.
func TestFolderMarkerAndFilms(t *testing.T) {
	f := newFake(t, keyV3)
	sc := newTestScraper(f, t.TempDir(), keyV3)
	for path, id := range map[string]int{
		"爱乐之城 (2016) {tmdbid-313369}/La.La.Land.2160p.mkv":   313369,
		"爱乐之城 {tmdbid-313369}/xyz.unlisted.mkv":              313369,
		"爱乐之城 (2016) {tmdbid-313369}/BDMV/STREAM/00800.m2ts": 313369,
		"最后生还者 (2023) {tmdbid-100088}/Season 1/S01E03.mkv":   100088,
		"没有的番 (2019) {tmdbid-313369}/没有的番 剧场版.mkv":           0, // film 313369 is another year's
		"没有的番 {tmdbid-313369}/没有的番 剧场版.mkv":                  0, // ... and another title
		"爱乐之城 (2016) {tmdbid-313369}/特典/Unlisted Making.mkv": 0,
		"Unlisted Show [tmdbid-100088].mkv":                  100088, // no film has the id, a show does
	} {
		m, err := sc.Auto(t.Context(), "srv|/v/"+path, "")
		if m.ID != id || (id == 0) != errors.Is(err, ErrNoMatch) {
			t.Errorf("%s: got %d %q, %v; want %d", path, m.ID, m.Title, err, id)
		}
	}
}

// An id that leads nowhere leaves the matching to the title.
func TestDeadMarkerFallsBack(t *testing.T) {
	f := newFake(t, keyV3)
	sc := newTestScraper(f, t.TempDir(), keyV3)
	want, err := sc.Auto(t.Context(), "srv|/v/La.La.Land.2016.mkv", "")
	if err != nil {
		t.Fatal(err)
	}
	m, err := sc.Auto(t.Context(), "srv|/v/La.La.Land.2016.{tmdbid-999999}.mkv", "")
	if err != nil || m.ID != want.ID {
		t.Errorf("got %d, %v; want %d", m.ID, err, want.ID)
	}
}

func TestGenreLead(t *testing.T) {
	for name, want := range map[string]string{
		"韩剧.一吻爆炸.01.mkv":      "一吻爆炸",
		"日剧.好孩子坏孩子.02.mp4":    "好孩子坏孩子",
		"[国漫] 斗破苍穹 第12集.mp4":  "斗破苍穹",
		"【日剧】半泽直树.S01E01.mkv": "半泽直树",
		"日剧天堂.2010.mkv":       "日剧天堂",
		"韩剧.S01E02.mkv":       "韩剧",
	} {
		if g := ParseName(name); g.Title != want {
			t.Errorf("%s: title %q, want %q", name, g.Title, want)
		}
	}
}

// A title given for a file keeps the file's numbering.
func TestNamedGuesses(t *testing.T) {
	ep := ParsePath("/v/韩剧.一吻爆炸.03.mkv")
	gs := namedGuesses("一吻爆炸", ep)
	if len(gs) != 2 || gs[0].Kind != "tv" || gs[0].Season != 1 || gs[0].Episode != 3 || gs[0].Title != "一吻爆炸" || gs[1].Kind != "movie" {
		t.Errorf("a show's title: %+v", gs)
	}
	if gs := namedGuesses("别的剧 S02E05", ep); len(gs) != 1 || gs[0].Season != 2 || gs[0].Episode != 5 {
		t.Errorf("a title with numbering: %+v", gs)
	}
	if gs := namedGuesses("Inception 2010", ParsePath("/v/abc.mkv")); len(gs) != 1 || gs[0].Kind != "movie" {
		t.Errorf("a film: %+v", gs)
	}
	f := newFake(t, keyV3)
	sc := newTestScraper(f, t.TempDir(), keyV3)
	m, err := sc.auto(t.Context(), Job{Key: "srv|/v/zzz.unlisted.03.mkv", Name: "The Last of Us", Force: true, UseName: true})
	if err != nil || m.ID != 100088 || m.Season != 1 || m.Episode != 3 {
		t.Errorf("re-scrape by name: %d S%dE%d, %v", m.ID, m.Season, m.Episode, err)
	}
}

// A folder between the show's and the episode that names nothing.
func TestRenamedFolderBetween(t *testing.T) {
	f := newFake(t, keyV3)
	sc := newTestScraper(f, t.TempDir(), keyV3)
	for path, ep := range map[string]int{
		"The Last of Us (2023)/第3集.mkv":          3,
		"The Last of Us (2023)/国剧易和谐，缺集/第3集.mkv": 3,
		"The Last of Us (2023)/x7/第4集.mkv":       4,
		"剧集/x7/第4集.mkv":                          0, // no folder with a year
	} {
		m, err := sc.Auto(t.Context(), "srv|/v/"+path, "")
		if ep == 0 {
			if !errors.Is(err, ErrNoMatch) {
				t.Errorf("%s: %d %q, %v", path, m.ID, m.Title, err)
			}
			continue
		}
		if err != nil || m.ID != 100088 || m.Season != 1 || m.Episode != ep {
			t.Errorf("%s: %d S%dE%d, %v", path, m.ID, m.Season, m.Episode, err)
		}
	}
}
