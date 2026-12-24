package main

import (
	"fmt"
	"image"
	"image/jpeg"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"

	"golang.org/x/image/draw"
)

// servePlex looks like a Plex Media Server to the app (the requests of
// internal/vfs/plex*.go; a real one needs an account): two films and one
// show with two seasons, posters, markers, chapters, progress and
// "watched" kept while labd runs. The token is lab-plex-token.
const plexToken = "lab-plex-token"

type plexItem = map[string]any

type plexLab struct {
	media  string
	mu     sync.Mutex
	meta   map[string]plexItem
	order  []string
	thumbs map[string]string // rating key + "/thumb" or "/art" → file below media
	parts  map[string]string // part id → file below media
}

func servePlex(g *gate, media string) error {
	p := &plexLab{media: media, meta: map[string]plexItem{}, thumbs: map[string]string{}, parts: map[string]string{}}
	p.fill()
	return serveHTTP(g, p)
}

func tags(l ...string) []any {
	var out []any
	for i, t := range l {
		out = append(out, plexItem{"id": i + 1, "tag": t})
	}
	return out
}

func (p *plexLab) add(key string, it plexItem) {
	it["ratingKey"] = key
	if it["key"] == nil {
		it["key"] = "/library/metadata/" + key
	}
	p.meta[key] = it
	p.order = append(p.order, key)
}

// pictures gives an item its poster and fanart.
func (p *plexLab) pictures(it plexItem, key, poster, fanart string) {
	p.thumbs[key+"/thumb"], p.thumbs[key+"/art"] = poster, fanart
	it["thumb"], it["art"] = "/library/metadata/"+key+"/thumb/1", "/library/metadata/"+key+"/art/1"
}

func (p *plexLab) file(part int, rel string, ms int, streams ...any) []any {
	var size int64
	if fi, err := os.Stat(filepath.Join(p.media, rel)); err == nil {
		size = fi.Size()
	}
	p.parts[strconv.Itoa(part)] = rel
	ext := strings.TrimPrefix(filepath.Ext(rel), ".")
	res := "1080"
	if v, _ := streams[0].(plexItem); v["height"] == 2160 {
		res = "4k"
	}
	return []any{plexItem{"id": part + 1000, "duration": ms, "bitrate": size * 8 / int64(ms), "container": ext, "videoResolution": res, "Part": []any{plexItem{
		"id": part, "key": fmt.Sprintf("/library/parts/%d/1/file.%s", part, ext), "file": "/data/" + rel, "size": size, "container": ext, "Stream": streams}}}}
}

func (p *plexLab) fill() {
	video := func(codec string, w, h, bits int) plexItem {
		return plexItem{"id": 1, "streamType": 1, "index": 0, "codec": codec, "width": w, "height": h, "bitDepth": bits, "frameRate": 23.976, "default": true}
	}
	audio := func(i int, codec string, ch int, lang, title string) plexItem {
		return plexItem{"id": 10 + i, "streamType": 2, "index": i, "codec": codec, "channels": ch, "languageCode": lang, "default": i == 1, "displayTitle": title}
	}
	text := func(i int, codec, lang, title string) plexItem {
		return plexItem{"id": 20 + i, "streamType": 3, "index": i, "codec": codec, "languageCode": lang, "displayTitle": title}
	}
	hdr := video("hevc", 3840, 2160, 10)
	hdr["colorTrc"], hdr["colorPrimaries"], hdr["colorSpace"] = "smpte2084", "bt2020", "bt2020nc"
	dir := "电影/流浪地球 (2019)/"
	it := plexItem{"type": "movie", "title": "流浪地球", "originalTitle": "流浪地球", "year": 2019, "summary": "太阳即将毁灭，人类带着地球寻找新的家园。（测试资料）", "tagline": "带着地球去流浪", "duration": 90000,
		"addedAt": 1766000000, "originallyAvailableAt": "2019-02-05", "contentRating": "PG-13", "audienceRating": 7.9, "studio": "实验室", "librarySectionID": 1,
		"Genre": tags("科幻", "冒险"), "Director": tags("郭帆"), "Role": tags("吴京", "屈楚萧"), "Guid": []any{plexItem{"id": "tmdb://535167"}},
		"Marker":  []any{plexItem{"type": "intro", "startTimeOffset": 0, "endTimeOffset": 10800}, plexItem{"type": "credits", "startTimeOffset": 81000, "endTimeOffset": 90000}},
		"Chapter": []any{plexItem{"tag": "片头", "startTimeOffset": 0}, plexItem{"tag": "第一章", "startTimeOffset": 10800}, plexItem{"tag": "第二章", "startTimeOffset": 36000}, plexItem{"tag": "片尾字幕", "startTimeOffset": 81000}},
		"Media": p.file(601, dir+"流浪地球.The.Wandering.Earth.2019.2160p.UHD.BluRay.HDR10.HEVC.TrueHD.5.1.mkv", 90000, hdr,
			audio(1, "truehd", 6, "chi", "国语 (TRUEHD 5.1)"), audio(2, "ac3", 6, "chi", "国语 (AC3 5.1)"), audio(3, "ac3", 2, "eng", "English (AC3 Stereo)"), text(4, "pgs", "chi", "简体中文 (PGS)"), text(6, "srt", "chi", "简体中文 (SRT)"))}
	p.pictures(it, "101", dir+"poster.jpg", dir+"fanart.jpg")
	p.add("101", it)
	dir = "电影/Arrival (2016)/"
	it = plexItem{"type": "movie", "title": "降临", "originalTitle": "Arrival", "year": 2016, "summary": "十二艘外星飞船降临地球。（测试资料）", "duration": 90000, "viewOffset": 30000, "lastViewedAt": 1766300000,
		"addedAt": 1766100000, "originallyAvailableAt": "2016-11-11", "contentRating": "PG-13", "audienceRating": 8.2, "studio": "Lab", "librarySectionID": 1,
		"Genre": tags("科幻", "剧情"), "Director": tags("Denis Villeneuve"), "Role": tags("Amy Adams", "Jeremy Renner"), "Guid": []any{plexItem{"id": "imdb://tt2543164"}, plexItem{"id": "tmdb://329865"}},
		"Media": p.file(602, dir+"Arrival.2016.1080p.WEB-DL.H264.DDP5.1.mp4", 90000, video("h264", 1920, 1080, 8),
			audio(1, "eac3", 6, "eng", "English (EAC3 5.1)"), audio(2, "aac", 2, "eng", "English (AAC Stereo)"), text(3, "mov_text", "chi", "中文 (MOV_TEXT)"), text(4, "mov_text", "eng", "English (MOV_TEXT)"))}
	p.pictures(it, "102", dir+"poster.jpg", dir+"fanart.jpg")
	p.add("102", it)

	dir = "剧集/庆余年 (2019)/"
	show := plexItem{"key": "/library/metadata/200/children", "type": "show", "title": "庆余年", "year": 2019, "summary": "年轻人范闲在庆国的成长故事。（测试资料）", "childCount": 2, "leafCount": 6, "viewedLeafCount": 0,
		"addedAt": 1766200000, "originallyAvailableAt": "2019-11-26", "Genre": tags("剧情", "古装"), "Role": tags("张若昀", "李沁"), "librarySectionID": 2}
	p.pictures(show, "200", dir+"poster.jpg", dir+"fanart.jpg")
	p.add("200", show)
	for s := 1; s <= 2; s++ {
		sk := strconv.Itoa(200 + 10*s)
		season := plexItem{"key": "/library/metadata/" + sk + "/children", "type": "season", "title": fmt.Sprintf("第 %d 季", s), "index": s, "parentRatingKey": "200", "parentTitle": "庆余年", "leafCount": 3, "viewedLeafCount": 0}
		p.pictures(season, sk, fmt.Sprintf("%sseason%02d-poster.jpg", dir, s), dir+"fanart.jpg")
		p.add(sk, season)
		for e := 1; e <= 3; e++ {
			k := strconv.Itoa(200 + 10*s + e)
			ep := plexItem{"type": "episode", "title": fmt.Sprintf("第 %d 集", e), "index": e, "parentIndex": s, "parentRatingKey": sk, "parentTitle": season["title"], "parentThumb": season["thumb"],
				"grandparentRatingKey": "200", "grandparentTitle": "庆余年", "grandparentThumb": show["thumb"], "grandparentArt": show["art"], "summary": "（测试资料）", "duration": 150000,
				"addedAt": 1766200000 + s*10 + e, "originallyAvailableAt": fmt.Sprintf("20%d-11-%02d", 15+4*s+s/2, 25+e), "librarySectionID": 2,
				"Marker": []any{plexItem{"type": "intro", "startTimeOffset": 10000, "endTimeOffset": 30000}, plexItem{"type": "credits", "startTimeOffset": 125000, "endTimeOffset": 142000}},
				"Media":  p.file(700+10*s+e, fmt.Sprintf("%sSeason %d/庆余年.S%02dE%02d.1080p.WEB-DL.H265.AAC.mkv", dir, s, s, e), 150000, video("hevc", 1920, 1080, 8), audio(1, "aac", 2, "chi", "国语 (AAC Stereo)"), text(2, "srt", "chi", "简体中文 (SRT)"))}
			p.pictures(ep, k, dir+"fanart.jpg", dir+"fanart.jpg")
			p.add(k, ep)
		}
	}
}

func num(v any) int64 {
	switch n := v.(type) {
	case int:
		return int64(n)
	case int64:
		return n
	}
	return 0
}

// pick lists items in order; mu held.
func (p *plexLab) pick(keep func(plexItem) bool) []any {
	out := []any{}
	for _, k := range p.order {
		if keep(p.meta[k]) {
			out = append(out, p.meta[k])
		}
	}
	return out
}

func (p *plexLab) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	send := func(v plexItem) { sendJSON(w, plexItem{"MediaContainer": v}) }
	path, q := r.URL.Path, r.URL.Query()
	about := plexItem{"machineIdentifier": "lab-plex", "version": "1.41.0", "friendlyName": "实验 Plex"}
	if path == "/identity" {
		send(about)
		return
	}
	if t := r.Header.Get("X-Plex-Token"); t != plexToken && q.Get("X-Plex-Token") != plexToken {
		http.Error(w, "no", http.StatusUnauthorized)
		return
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	list := func(l []any) {
		total := len(l)
		start, _ := strconv.Atoi(q.Get("X-Plex-Container-Start"))
		size, err := strconv.Atoi(q.Get("X-Plex-Container-Size"))
		l = l[min(max(start, 0), total):]
		if err == nil && size < len(l) {
			l = l[:max(size, 0)]
		}
		send(plexItem{"size": len(l), "totalSize": total, "offset": start, "Metadata": l})
	}
	of := func(kind string) func(plexItem) bool { return func(i plexItem) bool { return i["type"] == kind } }
	seg := strings.Split(strings.Trim(path, "/"), "/")
	switch {
	case path == "/":
		send(about)
	case path == "/library/sections":
		send(plexItem{"Directory": []any{
			plexItem{"key": "1", "type": "movie", "title": "电影", "composite": "/library/metadata/101/thumb/1", "art": "/library/metadata/101/art/1"},
			plexItem{"key": "2", "type": "show", "title": "剧集", "composite": "/library/metadata/200/thumb/1", "art": "/library/metadata/200/art/1"}}})
	case len(seg) == 4 && seg[1] == "sections" && seg[3] == "all":
		kind := map[string]string{"1": "movie", "2": "show"}[seg[2]]
		if t := map[string]string{"1": "movie", "2": "show", "3": "season", "4": "episode"}[q.Get("type")]; t != "" {
			if (t == "movie") != (seg[2] == "1") {
				t = ""
			}
			kind = t
		}
		l := p.pick(func(i plexItem) bool {
			if i["type"] != kind {
				return false
			}
			if q.Get("unwatched") == "1" && num(i["viewCount"]) > 0 {
				return false
			}
			if t := q.Get("title"); t != "" && !strings.Contains(fmt.Sprint(i["title"], i["originalTitle"]), t) {
				return false
			}
			if want := q.Get("genre"); want != "" {
				for _, g := range i["Genre"].([]any) {
					if genreKey(g.(plexItem)["tag"].(string)) == want {
						return true
					}
				}
				return false
			}
			return true
		})
		sortPlex(l, q.Get("sort"))
		list(l)
	case len(seg) == 4 && seg[1] == "sections" && seg[3] == "genre":
		seen, out := map[string]bool{}, []any{}
		for _, i := range p.pick(func(i plexItem) bool { return fmt.Sprint(i["librarySectionID"]) == seg[2] && i["Genre"] != nil }) {
			for _, g := range i.(plexItem)["Genre"].([]any) {
				if t := g.(plexItem)["tag"].(string); !seen[t] {
					seen[t] = true
					out = append(out, plexItem{"key": genreKey(t), "title": t})
				}
			}
		}
		send(plexItem{"Directory": out})
	case len(seg) == 4 && seg[1] == "sections":
		send(plexItem{"Directory": []any{}, "Metadata": []any{}})
	case path == "/library/onDeck", path == "/hubs/home/continueWatching":
		list(p.pick(func(i plexItem) bool { return i["Media"] != nil && num(i["viewOffset"]) > 0 }))
	case path == "/hubs/search":
		find := func(kind string) plexItem {
			return plexItem{"type": kind, "Metadata": p.pick(func(i plexItem) bool {
				return i["type"] == kind && strings.Contains(strings.ToLower(fmt.Sprint(i["title"], i["originalTitle"], i["grandparentTitle"])), strings.ToLower(q.Get("query")))
			})}
		}
		send(plexItem{"Hub": []any{find("movie"), find("show"), find("episode")}})
	case len(seg) == 4 && seg[1] == "metadata" && seg[3] == "children":
		list(p.pick(func(i plexItem) bool { return i["parentRatingKey"] == seg[2] }))
	case len(seg) == 4 && seg[1] == "metadata" && seg[3] == "allLeaves":
		list(p.pick(func(i plexItem) bool { return i["grandparentRatingKey"] == seg[2] }))
	case len(seg) == 4 && seg[1] == "metadata" && seg[3] == "similar":
		list(p.pick(func(i plexItem) bool { return of("movie")(i) && i["ratingKey"] != seg[2] }))
	case len(seg) == 5 && seg[1] == "metadata" && p.thumbs[seg[2]+"/"+seg[3]] != "":
		http.ServeFile(w, r, filepath.Join(p.media, p.thumbs[seg[2]+"/"+seg[3]]))
	case len(seg) == 3 && seg[1] == "metadata":
		l := []any{}
		for _, id := range strings.Split(seg[2], ",") {
			if i := p.meta[id]; i != nil {
				l = append(l, i)
			}
		}
		if len(l) == 0 {
			http.NotFound(w, r)
			return
		}
		send(plexItem{"size": len(l), "Metadata": l})
	case len(seg) == 5 && seg[1] == "parts" && p.parts[seg[2]] != "":
		file := filepath.Join(p.media, p.parts[seg[2]])
		p.mu.Unlock() // a film takes its time
		http.ServeFile(w, r, file)
		p.mu.Lock()
	case path == "/:/timeline":
		if i := p.meta[strings.TrimPrefix(q.Get("key"), "/library/metadata/")]; i != nil {
			ms, _ := strconv.ParseInt(q.Get("time"), 10, 64)
			if i["viewOffset"] = ms; ms > num(i["duration"])*9/10 {
				i["viewOffset"], i["viewCount"] = 0, int(num(i["viewCount"]))+1
			}
		}
		send(plexItem{})
	case path == "/:/scrobble", path == "/:/unscrobble":
		for _, k := range p.order {
			i := p.meta[k]
			if key := q.Get("key"); k != key && i["parentRatingKey"] != key && i["grandparentRatingKey"] != key {
				continue
			}
			i["viewOffset"], i["viewCount"] = 0, 0
			if path == "/:/scrobble" {
				i["viewCount"] = 1
			}
		}
		for _, k := range p.order {
			if i := p.meta[k]; i["leafCount"] != nil {
				i["viewedLeafCount"] = len(p.pick(func(e plexItem) bool {
					return num(e["viewCount"]) > 0 && e["Media"] != nil && (e["parentRatingKey"] == k || e["grandparentRatingKey"] == k)
				}))
			}
		}
		send(plexItem{})
	case path == "/photo/:/transcode":
		s := strings.Split(strings.Trim(q.Get("url"), "/"), "/")
		if len(s) < 4 || p.thumbs[s[2]+"/"+s[3]] == "" {
			http.NotFound(w, r)
			return
		}
		width, _ := strconv.Atoi(q.Get("width"))
		scaled(w, r, filepath.Join(p.media, p.thumbs[s[2]+"/"+s[3]]), width)
	default:
		http.NotFound(w, r)
	}
}

func genreKey(tag string) string { return strconv.Itoa(int([]rune(tag)[0])) }

func sortPlex(l []any, by string) {
	field, dir, _ := strings.Cut(by, ":")
	if field = strings.TrimPrefix(field, "episode."); field == "" || field == "random" {
		return
	}
	if field == "titleSort" {
		field = "title"
	}
	sort.SliceStable(l, func(i, j int) bool {
		if dir == "desc" {
			i, j = j, i
		}
		a, b := l[i].(plexItem)[field], l[j].(plexItem)[field]
		if x, y := num(a), num(b); x != y {
			return x < y
		}
		return fmt.Sprint(a) < fmt.Sprint(b)
	})
}

func scaled(w http.ResponseWriter, r *http.Request, file string, width int) {
	f, err := os.Open(file)
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	img, err := jpeg.Decode(f)
	if err != nil || width <= 0 || width >= img.Bounds().Dx() {
		http.ServeFile(w, r, file)
		return
	}
	b := img.Bounds()
	out := image.NewRGBA(image.Rect(0, 0, width, width*b.Dy()/b.Dx()))
	draw.ApproxBiLinear.Scale(out, out.Bounds(), img, b, draw.Src, nil)
	w.Header().Set("Content-Type", "image/jpeg")
	_ = jpeg.Encode(w, out, &jpeg.Options{Quality: 85})
}
