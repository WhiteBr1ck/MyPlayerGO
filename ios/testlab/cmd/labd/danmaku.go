package main

import (
	"encoding/json"
	"fmt"
	"hash/fnv"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
)

// serveDanmaku answers as a danmu_api server does (弹弹play's API): search,
// episodes, match by file name, comments. Every title is known, and every
// comment says when it is due. /token-lab in front of the path works too,
// as the token of a real server does; "busy" and "missing" in a title or
// file name give errors 429 and 404.
func serveDanmaku(g *gate) error {
	mux := http.NewServeMux()
	id := func(title string) int64 {
		h := fnv.New32a()
		_, _ = h.Write([]byte(title))
		return int64(h.Sum32()%900000) + 100000
	}
	titles := map[int64]string{}
	remember := func(t string) int64 {
		n := id(t)
		danmakuMu.Lock()
		titles[n] = t
		danmakuMu.Unlock()
		return n
	}
	bad := func(w http.ResponseWriter, s string) bool {
		s = strings.ToLower(s)
		switch {
		case strings.Contains(s, "busy"):
			http.Error(w, "too many", http.StatusTooManyRequests)
		case strings.Contains(s, "missing"):
			http.Error(w, "not found", http.StatusNotFound)
		default:
			return false
		}
		return true
	}
	mux.HandleFunc("GET /api/v2/search/anime", func(w http.ResponseWriter, r *http.Request) {
		k := strings.TrimSpace(r.URL.Query().Get("keyword"))
		if bad(w, k) {
			return
		}
		if k == "" {
			sendJSON(w, map[string]any{"success": true, "animes": []any{}})
			return
		}
		var l []any
		for i, t := range []string{k, k + " 第二季", k + "（电影）"} {
			n := 12
			kind := "TV动画"
			if i == 2 {
				n, kind = 1, "电影"
			}
			a := remember(t)
			l = append(l, map[string]any{"animeId": a, "bangumiId": strconv.FormatInt(a, 10), "animeTitle": t, "type": "tvseries", "typeDescription": kind, "episodeCount": n})
		}
		sendJSON(w, map[string]any{"success": true, "errorCode": 0, "animes": l})
	})
	mux.HandleFunc("GET /api/v2/bangumi/{id}", func(w http.ResponseWriter, r *http.Request) {
		a, _ := strconv.ParseInt(r.PathValue("id"), 10, 64)
		danmakuMu.Lock()
		t := titles[a]
		danmakuMu.Unlock()
		if t == "" {
			t = "实验动画"
		}
		n := 12
		if strings.HasSuffix(t, "（电影）") {
			n = 1
		}
		var l []any
		for e := 1; e <= n; e++ {
			l = append(l, map[string]any{"episodeId": a*10000 + int64(e), "episodeTitle": fmt.Sprintf("【实验】 第%d话", e), "episodeNumber": strconv.Itoa(e)})
		}
		sendJSON(w, map[string]any{"success": true, "bangumi": map[string]any{"animeId": a, "animeTitle": t, "episodes": l}})
	})
	number := regexp.MustCompile(`(?i)(?:S\d+E|EP?|第|[-\s])0*(\d{1,4})(?:\D|$)`)
	mux.HandleFunc("POST /api/v2/match", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			FileName string `json:"fileName"`
		}
		_ = json.NewDecoder(r.Body).Decode(&q)
		if bad(w, q.FileName) {
			return
		}
		e, title := 1, strings.TrimSpace(q.FileName)
		if m := number.FindStringSubmatchIndex(title); m != nil {
			e, _ = strconv.Atoi(title[m[2]:m[3]])
			title = strings.TrimSpace(title[:m[0]])
		}
		if title == "" {
			title = "实验动画"
		}
		a := remember(title)
		sendJSON(w, map[string]any{"success": true, "isMatched": true, "matches": []any{map[string]any{
			"episodeId": a*10000 + int64(e), "animeId": a, "animeTitle": title, "episodeTitle": fmt.Sprintf("第%d话", e), "shift": 0}}})
	})
	mux.HandleFunc("GET /api/v2/comment/{id}", func(w http.ResponseWriter, r *http.Request) {
		// An hour: two or three a second, a burst every minute, all modes.
		colours := []int{0xFFFFFF, 0xFFFFFF, 0xFFFFFF, 0xFF6666, 0xFFD54A, 0x7FD6FF, 0x9BE88C, 0xE7A6FF}
		words := []string{"前方高能", "哈哈哈哈", "这里是 %s", "时间 %s 打卡", "这个镜头太好看了", "nice shot", "弹幕测试 %s", "一条特别特别特别特别特别特别特别特别特别长的弹幕，用来看它怎样飞过去", "233333", "泪目"}
		var l []any
		n := 0
		add := func(t float64, mode int, s string) {
			if strings.Contains(s, "%s") {
				s = fmt.Sprintf(s, fmt.Sprintf("%02d:%02d", int(t)/60, int(t)%60))
			}
			l = append(l, map[string]any{"cid": n, "p": fmt.Sprintf("%.2f,%d,%d,[lab]%d", t, mode, colours[n%len(colours)], n%97), "m": s})
			n++
		}
		for s := 0; s < 3600; s++ {
			for k := range 2 + s%2 {
				add(float64(s)+0.13+0.31*float64(k), 1, words[(s*3+k)%len(words)])
			}
			if s%20 == 5 {
				add(float64(s), 5, "顶部 %s")
			}
			if s%20 == 12 {
				add(float64(s), 4, "底部 %s")
			}
			if s%60 == 30 {
				for k := range 40 {
					add(float64(s)+0.05*float64(k), 1, words[k%len(words)])
				}
			}
		}
		sendJSON(w, map[string]any{"count": len(l), "comments": l})
	})
	return serveHTTP(g, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if p, ok := strings.CutPrefix(r.URL.Path, "/token-lab"); ok {
			r.URL.Path = p
		} else if !strings.HasPrefix(r.URL.Path, "/api/") {
			http.Error(w, "wrong token", http.StatusForbidden)
			return
		}
		mux.ServeHTTP(w, r)
	}))
}

var danmakuMu sync.Mutex
