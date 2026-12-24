package main

import (
	"bufio"
	"compress/gzip"
	"context"
	"encoding/binary"
	"encoding/xml"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// The IPTV provider: six channels as live HLS and one as MPEG-TS over
// HTTP. Each plays a loop of ten minutes made by mkmedia, lined up with the
// wall clock: the picture says ?m:ss, the last digit of the minute and the
// second it is now (HLS is some seconds behind, as live HLS is).
type liveChannel struct {
	id, name, group string
	number          int
	hls             bool
	titles          []string
}

var liveList = []liveChannel{
	{"lab1", "实验一台", "综合", 1, true, []string{"早间新闻", "天气预报", "电视剧：端口之恋", "回环访谈"}},
	{"lab2", "实验二台", "综合", 2, true, []string{"纪录片：数据包的一生", "午间剧场", "科学课"}},
	{"news", "实验新闻", "新闻", 3, true, []string{"整点新闻", "新闻背景", "国际观察"}},
	{"movie", "实验电影", "电影", 4, true, []string{"电影：127.0.0.1", "电影：最后一个字节", "影评时间"}},
	{"sports", "Lab Sports", "Sports", 5, true, []string{"Football: Host vs Guest", "Tennis", "Sports News"}},
	{"kids", "Lab Kids", "Kids", 6, true, []string{"Tiny Packets", "Drawing Hour", "Good Night Story"}},
	{"ts", "实验 TS 直连", "综合", 7, false, []string{"连续信号测试", "测试图案"}},
}

const (
	loopSec    = 600
	windowSegs = 6
)

// A tsSegment is a piece of the loop from one key frame to a later one.
type tsSegment struct {
	from, to int64
	dur      float64
	at       float64 // seconds into the loop
}

func serveIPTV(g *gate, lab string) error {
	dir := filepath.Join(lab, "live")
	base := "http://" + g.addr
	mux := http.NewServeMux()
	mux.HandleFunc("/playlist.m3u", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "audio/x-mpegurl; charset=utf-8")
		fmt.Fprintf(w, "#EXTM3U x-tvg-url=\"%s/guide.xml\"\n", base)
		for _, c := range liveList {
			u := base + "/live/" + c.id + ".ts"
			if c.hls {
				u = base + "/hls/" + c.id + "/index.m3u8"
			}
			fmt.Fprintf(w, "#EXTINF:-1 tvg-id=\"%s.lab\" tvg-name=\"%s\" tvg-chno=\"%d\" tvg-logo=\"%s/logo/%s.jpg\" group-title=\"%s\",%s\n%s\n",
				c.id, c.name, c.number, base, c.id, c.group, c.name, u)
		}
		// One that is always off the air.
		fmt.Fprintf(w, "#EXTINF:-1 tvg-id=\"off.lab\" group-title=\"综合\",停播频道\n%s/hls/off/index.m3u8\n", base)
	})
	mux.HandleFunc("/guide.xml", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/xml; charset=utf-8")
		guide(w, time.Now())
	})
	mux.HandleFunc("/guide.xml.gz", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/gzip")
		z := gzip.NewWriter(w)
		guide(z, time.Now())
		_ = z.Close()
	})
	mux.HandleFunc("/logo/{name}", func(w http.ResponseWriter, r *http.Request) {
		http.ServeFile(w, r, filepath.Join(dir, filepath.Base(r.PathValue("name"))))
	})
	var mu sync.Mutex
	loops := map[string][]tsSegment{}
	segmentsOf := func(id string) ([]tsSegment, error) {
		mu.Lock()
		defer mu.Unlock()
		if l := loops[id]; l != nil {
			return l, nil
		}
		l, err := cutTS(filepath.Join(dir, id+".ts"))
		if err == nil {
			loops[id] = l
		}
		return l, err
	}
	known := func(id string, hls bool) bool {
		for _, c := range liveList {
			if c.id == id && c.hls == hls {
				return true
			}
		}
		return false
	}
	mux.HandleFunc("/hls/{id}/index.m3u8", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		if !known(id, true) {
			http.NotFound(w, r)
			return
		}
		l, err := segmentsOf(id)
		if err != nil {
			http.Error(w, err.Error(), http.StatusServiceUnavailable)
			return
		}
		w.Header().Set("Content-Type", "application/vnd.apple.mpegurl")
		w.Header().Set("Cache-Control", "no-cache")
		hlsWindow(w, l, time.Now())
	})
	mux.HandleFunc("/hls/{id}/{seg}", func(w http.ResponseWriter, r *http.Request) {
		id := r.PathValue("id")
		n, err := strconv.Atoi(strings.TrimSuffix(r.PathValue("seg"), ".ts"))
		if !known(id, true) || err != nil {
			http.NotFound(w, r)
			return
		}
		l, err := segmentsOf(id)
		if err != nil || n < 0 {
			http.NotFound(w, r)
			return
		}
		s := l[n%len(l)]
		f, err := os.Open(filepath.Join(dir, id+".ts"))
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer f.Close()
		w.Header().Set("Content-Type", "video/mp2t")
		http.ServeContent(w, r, "", time.Time{}, io.NewSectionReader(f, s.from, s.to-s.from))
	})
	// The channel without HLS: ffmpeg repeats the loop with timestamps that
	// go on, at the speed of the clock.
	mux.HandleFunc("/live/{file}", func(w http.ResponseWriter, r *http.Request) {
		id := strings.TrimSuffix(r.PathValue("file"), ".ts")
		if !known(id, false) {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "video/mp2t")
		if r.Method == http.MethodHead {
			return
		}
		ctx, cancel := context.WithCancel(r.Context())
		defer cancel()
		file := filepath.Join(dir, id+".ts")
		first := true
		for ctx.Err() == nil {
			// The rest of the current ten minutes, then whole loops.
			now := time.Now()
			at := float64(now.UnixMilli()%(loopSec*1000)) / 1000
			args := []string{"-hide_banner", "-loglevel", "error", "-nostdin", "-readrate", "1", "-readrate_initial_burst", "3"}
			if first {
				args = append(args, "-ss", fmt.Sprintf("%.3f", at))
			}
			args = append(args, "-stream_loop", "-1", "-i", file, "-map", "0", "-c", "copy", "-f", "mpegts", "-mpegts_flags", "+resend_headers", "pipe:1")
			cmd := exec.CommandContext(ctx, "ffmpeg", args...)
			cmd.Stdout = flushWriter{w}
			if err := cmd.Run(); err != nil && ctx.Err() == nil {
				log.Printf("iptv ts: %v", err)
				return
			}
			first = false
		}
	})
	return serveHTTP(g, mux)
}

type flushWriter struct{ w http.ResponseWriter }

func (f flushWriter) Write(p []byte) (int, error) {
	n, err := f.w.Write(p)
	if fl, ok := f.w.(http.Flusher); ok {
		fl.Flush()
	}
	return n, err
}

// hlsWindow is the media playlist of this moment: the last segments that
// are over. The segment numbers count loops since 1970, so every client
// and every restart of labd agrees on them.
func hlsWindow(w io.Writer, l []tsSegment, now time.Time) {
	loop := now.Unix() / loopSec
	at := float64(now.UnixMilli()-loop*loopSec*1000) / 1000
	last := loop*int64(len(l)) - 1
	for i, s := range l {
		if s.at+s.dur <= at {
			last = loop*int64(len(l)) + int64(i)
		}
	}
	first := last - windowSegs + 1
	target := 0.0
	for _, s := range l {
		target = max(target, s.dur)
	}
	// Every loop starts anew: a discontinuity before its first segment.
	fmt.Fprintf(w, "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:%d\n#EXT-X-MEDIA-SEQUENCE:%d\n#EXT-X-DISCONTINUITY-SEQUENCE:%d\n",
		int(target+0.999), first, (first+int64(len(l))-1)/int64(len(l)))
	for n := first; n <= last; n++ {
		s := l[n%int64(len(l))]
		if n%int64(len(l)) == 0 {
			fmt.Fprint(w, "#EXT-X-DISCONTINUITY\n")
		}
		start := time.UnixMilli(n/int64(len(l))*loopSec*1000 + int64(s.at*1000)).UTC()
		fmt.Fprintf(w, "#EXT-X-PROGRAM-DATE-TIME:%s\n#EXTINF:%.3f,\n%d.ts\n", start.Format("2006-01-02T15:04:05.000Z"), s.dur, n)
	}
}

// cutTS finds where a loop can be cut: at the program tables in front of a
// key frame, about every four seconds.
func cutTS(file string) ([]tsSegment, error) {
	f, err := os.Open(file)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	r := bufio.NewReaderSize(f, 1<<20)
	var out []tsSegment
	var pkt [188]byte
	var pos, tables int64 = 0, -1
	var firstPTS int64 = -1
	const every = 4.0
	for ; ; pos += 188 {
		if _, err := io.ReadFull(r, pkt[:]); err != nil {
			break
		}
		if pkt[0] != 0x47 {
			return nil, fmt.Errorf("%s: no packet at %d", file, pos)
		}
		pid := int(pkt[1]&0x1F)<<8 | int(pkt[2])
		start := pkt[1]&0x40 != 0
		if pid == 0 && start {
			tables = pos
		}
		if pid != 0x100 || !start || pkt[3]&0x20 == 0 || pkt[4] == 0 || pkt[5]&0x40 == 0 {
			continue // not a key frame of the picture
		}
		p := pkt[5+int(pkt[4]):]
		if len(p) < 14 || p[7]&0x80 == 0 {
			continue
		}
		pts := int64(p[9]>>1&7)<<30 | int64(binary.BigEndian.Uint16(p[10:])>>1)<<15 | int64(binary.BigEndian.Uint16(p[12:])>>1)
		if firstPTS < 0 {
			firstPTS = pts
		}
		at := float64(pts-firstPTS) / 90000
		if n := len(out); n > 0 && at-out[n-1].at < every-0.01 {
			continue
		}
		cut := pos
		if tables >= 0 && pos-tables <= 188*8 {
			cut = tables
		}
		if n := len(out); n > 0 {
			out[n-1].to, out[n-1].dur = cut, at-out[n-1].at
		}
		out = append(out, tsSegment{from: cut, at: at})
	}
	if len(out) < 10 {
		return nil, fmt.Errorf("%s: only %d places to cut", file, len(out))
	}
	out[len(out)-1].to, out[len(out)-1].dur = pos, loopSec-out[len(out)-1].at
	return out, nil
}

// guide is the XMLTV guide from a day ago to a day ahead: programmes of 30
// to 60 minutes that start on the half hour.
func guide(w io.Writer, now time.Time) {
	fmt.Fprint(w, "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<tv generator-info-name=\"lab\">\n")
	esc := func(s string) string {
		var b strings.Builder
		_ = xml.EscapeText(&b, []byte(s))
		return b.String()
	}
	for _, c := range liveList {
		fmt.Fprintf(w, "  <channel id=\"%s.lab\"><display-name lang=\"zh\">%s</display-name></channel>\n", c.id, esc(c.name))
	}
	const layout = "20060102150405 -0700"
	for i, c := range liveList {
		t := now.Add(-24 * time.Hour).Truncate(24 * time.Hour)
		for n := i; t.Before(now.Add(24 * time.Hour)); n++ {
			d := time.Duration(30+30*(n%2)) * time.Minute
			title := c.titles[n%len(c.titles)]
			if end := t.Add(d); end.After(now.Add(-24 * time.Hour)) {
				fmt.Fprintf(w, "  <programme start=\"%s\" stop=\"%s\" channel=\"%s.lab\"><title lang=\"zh\">%s</title><desc lang=\"zh\">%s 的节目，%s 到 %s。</desc><category>%s</category></programme>\n",
					t.Format(layout), end.Format(layout), c.id, esc(title), esc(c.name), t.Local().Format("15:04"), end.Local().Format("15:04"), esc(c.group))
			}
			t = t.Add(d)
		}
	}
	fmt.Fprint(w, "</tv>\n")
}
