//go:build ios || hosttest

package vfs

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

func TestHostSubsOfJellyfin(t *testing.T) {
	stream := func(kind string, n int, codec, path, lang string, ext, forced bool) map[string]any {
		return map[string]any{"Type": kind, "Index": n, "Codec": codec, "Path": path, "Language": lang, "IsExternal": ext, "IsForced": forced}
	}
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch p := r.URL.Path; {
		case strings.HasSuffix(p, "/AuthenticateByName"):
			_ = json.NewEncoder(w).Encode(map[string]any{"AccessToken": "tok", "User": map[string]any{"Id": "u1"}})
		case r.Header.Get("X-Emby-Token") != "tok":
			http.Error(w, "no", 401)
		case p == "/Users/u1/Items/f1":
			_ = json.NewEncoder(w).Encode(map[string]any{"MediaSources": []any{
				map[string]any{"Id": "v1", "MediaStreams": []any{stream("Subtitle", 2, "subrip", `D:\films\a.en.srt`, "eng", true, false)}},
				map[string]any{"Id": "v2", "MediaStreams": []any{
					stream("Video", 0, "hevc", "", "", false, false), stream("Subtitle", 1, "subrip", "", "eng", false, false),
					stream("Subtitle", 3, "DVDSUB", "/films/b.idx", "eng", true, false), stream("Subtitle", 4, "ass", "/films/b.zh-CN.ass", "chi", true, true)}},
			}})
		case p == "/Videos/f1/v2/Subtitles/4/Stream.ass":
			_, _ = io.WriteString(w, "[Script Info]")
		default:
			http.NotFound(w, r)
		}
	}))
	defer s.Close()
	srv := store.MountServer{ID: "hs1", Protocol: "Jellyfin", Address: s.URL, Username: "u", Password: "p"}
	l, err := HostItemSubs(srv, "", s.URL+"/Videos/f1/stream?static=true&MediaSourceId=v2")
	if err != nil || len(l) != 1 {
		t.Fatalf("%v %+v", err, l)
	}
	if g := l[0]; g.Name != "b.zh-CN.ass" || g.Order != 1 || g.Format != "ass" || !g.Forced || g.Language != "chi" {
		t.Fatalf("%+v", g)
	}
	b, err := OpenHostSub(context.Background(), srv, l[0].Key, l[0].Format)
	if err != nil {
		t.Fatal(err)
	}
	text, _ := io.ReadAll(b)
	b.Close()
	if string(text) != "[Script Info]" {
		t.Fatalf("%q", text)
	}
	// Another version, or none named: the first one's.
	if l, _ = HostItemSubs(srv, "f1", "https://cdn.example/film.mkv"); len(l) != 1 || l[0].Name != "a.en.srt" {
		t.Fatalf("%+v", l)
	}
	for _, key := range []string{"../../System/Info", "f1/v2/4/../..", ""} {
		if b, err := OpenHostSub(context.Background(), srv, key, "srt"); err == nil {
			b.Close()
			t.Errorf("opened %q", key)
		}
	}
}
