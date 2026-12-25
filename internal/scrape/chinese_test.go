package scrape

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// What TMDB lacks in Traditional Chinese comes from Hong Kong's, then the
// mainland's, then the English entry.
func TestTMDBTraditionalChinese(t *testing.T) {
	tr := func(country, title, overview string) map[string]any {
		return map[string]any{"iso_639_1": "zh", "iso_3166_1": country, "data": map[string]any{"title": title, "name": title, "overview": overview}}
	}
	body := map[string]map[string]any{
		"/movie/1":                 {"title": "全面啟動", "overview": "有", "translations": []any{tr("CN", "盗梦空间", "简"), tr("TW", "全面啟動", "有")}},
		"/movie/2":                 {"title": "Original", "translations": []any{tr("CN", "大陆", "简"), tr("HK", "香港", ""), tr("TW", "", "")}},
		"/movie/3":                 {"title": "Original", "translations": []any{}},
		"/movie/4":                 {"title": "臥虎藏龍", "original_language": "zh", "overview": "有", "translations": []any{tr("CN", "卧虎藏龙", "简")}},
		"/tv/5":                    {"name": "Original", "translations": []any{tr("CN", "剧", "简")}},
		"/tv/5/season/1/episode/1": {"name": "第 1 集", "translations": []any{tr("CN", "开端", "简")}},
	}
	var asked []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		asked = append(asked, q.Get("language"))
		if q.Get("language") == "en-US" {
			_, _ = w.Write([]byte(`{"overview":"English"}`))
			return
		}
		out := map[string]any{}
		for k, v := range body[r.URL.Path] {
			out[k] = v
		}
		delete(out, "translations")
		if strings.Contains(q.Get("append_to_response"), "translations") {
			out["translations"] = map[string]any{"translations": body[r.URL.Path]["translations"]}
		}
		_ = json.NewEncoder(w).Encode(out)
	}))
	defer srv.Close()
	client := func(lang string) *tmdb {
		return &tmdb{cfg: Config{TMDBKey: keyV3, TMDBBase: srv.URL, Language: lang}, hc: srv.Client()}
	}
	c := client("zh-TW")
	for _, x := range []struct {
		kind            string
		id              int
		title, overview string
	}{{"movie", 1, "全面啟動", "有"}, {"movie", 2, "香港", "简"}, {"movie", 3, "Original", "English"}, {"movie", 4, "臥虎藏龍", "有"}, {"tv", 5, "剧", "简"}} {
		d, err := c.detail(context.Background(), x.kind, x.id)
		if err != nil {
			t.Fatal(err)
		}
		if got := d.Title + d.Name; got != x.title || d.Overview != x.overview {
			t.Errorf("%s %d: %q %q, want %q %q", x.kind, x.id, got, d.Overview, x.title, x.overview)
		}
	}
	if e, err := c.getEpisode(context.Background(), 5, 1, 1); err != nil || e.Name != "开端" || e.Overview != "简" {
		t.Errorf("episode: %v %+v", err, e)
	}
	if asked[0] != "zh-TW" {
		t.Errorf("asked in %s", asked[0])
	}

	// Simplified Chinese asks as before.
	if d, err := client("zh-CN").detail(context.Background(), "movie", 2); err != nil || d.Title != "Original" || d.Overview != "English" {
		t.Errorf("zh-CN: %v %+v", err, d)
	}
}
