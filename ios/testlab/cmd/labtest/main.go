// Command labtest checks the lab's servers from the client side, with the
// app's own Go code (internal/vfs): the connection test, listing the whole
// tree, reading whole files and ranges byte for byte against the media
// folder, writing and deleting a small file, reading speed, that the gates
// fail the way they say, the media servers, IPTV, 弹幕 and the discs. Exit code 1 when something is wrong.
//
//	labtest -lab <folder> [-only smb,nfs] [-big <path below media>] [-fail]
package main

import (
	"bytes"
	"crypto/sha256"
	"flag"
	"fmt"
	"io"
	"math/rand/v2"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

var (
	lab    string
	media  string
	failed int
)

func bad(name, format string, a ...any) {
	failed++
	fmt.Printf("%-10s WRONG  %s\n", name, fmt.Sprintf(format, a...))
}
func good(name, format string, a ...any) {
	fmt.Printf("%-10s ok     %s\n", name, fmt.Sprintf(format, a...))
}

func servers() []store.MountServer {
	key := func(n string) string {
		b, _ := os.ReadFile(filepath.Join(lab, "keys", n))
		return string(b)
	}
	l := []store.MountServer{
		{ID: "lab-smb", Name: "smb", Protocol: "SMB", Host: "127.0.0.1", Port: 18445, Path: "media", Username: "test", Password: "test123"},
		{ID: "lab-dav", Name: "webdav", Protocol: "WebDAV", Scheme: "http", Host: "127.0.0.1", Port: 18080, Path: "/dav", Username: "test", Password: "test123"},
		{ID: "lab-nfs", Name: "nfs", Protocol: "NFS", Host: "127.0.0.1", Port: 12049, MountPort: 12049, Path: "/media"},
		{ID: "lab-sftp", Name: "sftp", Protocol: "SFTP", Host: "127.0.0.1", Port: 12022, Path: "/media", Username: "test", Password: "test123"},
		{ID: "lab-sftp-key", Name: "sftp-key", Protocol: "SFTP", Host: "127.0.0.1", Port: 12022, Path: "/media", Username: "test", PrivateKey: key("sftp_user")},
		{ID: "lab-sftp-pp", Name: "sftp-pass", Protocol: "SFTP", Host: "127.0.0.1", Port: 12022, Path: "/media", Username: "test", PrivateKey: key("sftp_user_passphrase"), KeyPassphrase: "test123"},
		{ID: "lab-ftp", Name: "ftp", Protocol: "FTP", Host: "127.0.0.1", Port: 12021, Path: "/", Username: "test", Password: "test123"},
	}
	for i := range l {
		l[i] = vfs.NormalizeServer(l[i])
	}
	return l
}

func main() {
	flag.StringVar(&lab, "lab", "", "the lab folder")
	only := flag.String("only", "", "servers, comma separated")
	big := flag.String("big", "", "file for the speed test, below media")
	fail := flag.Bool("fail", false, "try the gates")
	flag.Parse()
	media = filepath.Join(lab, "media")
	tmp, err := os.MkdirTemp("", "labtest")
	if err != nil {
		panic(err)
	}
	defer os.RemoveAll(tmp)
	st := store.NewManager(tmp)
	all := servers()
	hosts := mediaServers()
	_ = st.Update(func(s *store.State) { s.Servers = append(append([]store.MountServer{}, all...), hosts...) })
	gw, err := vfs.StartGateway(st)
	if err != nil {
		panic(err)
	}
	defer gw.Close()
	wanted := func(name string) bool { return *only == "" || strings.Contains(","+*only+",", ","+name+",") }
	for _, srv := range all {
		if !wanted(srv.Name) {
			continue
		}
		if r := vfs.TestServer(srv); !r.OK {
			bad(srv.Name, "connection test: %s %s", r.Message, r.Detail)
			continue
		}
		files := walk(srv, gw.BaseURL)
		compare(srv, files)
		writes(srv)
		if *big != "" {
			speed(srv, files, *big)
		}
		if *fail {
			gates(srv, gw.BaseURL, files)
		}
	}
	for _, srv := range hosts {
		if wanted(srv.Name) {
			mediaServer(srv, gw.BaseURL)
		}
	}
	if wanted("iptv") {
		live(filepath.Join(tmp, "tv"))
	}
	if wanted("danmaku") {
		comments()
	}
	if wanted("discs") {
		discs()
	}
	wrongPassword(append(all, hosts...))
	if failed > 0 {
		fmt.Println(failed, "wrong")
		os.Exit(1)
	}
}

// walk lists every folder; it returns the stream address of every playable
// file by its path below media.
func walk(srv store.MountServer, gw string) map[string]string {
	start := time.Now()
	files := map[string]string{}
	folders := 0
	var rec func(p string)
	rec = func(p string) {
		l, err := vfs.ListDir(srv, gw, p)
		if err != nil {
			bad(srv.Name, "list %s: %v", p, err)
			return
		}
		folders++
		for _, e := range l.Entries {
			if e.Media != nil {
				rel := strings.TrimPrefix(e.Path, "/")
				files[rel] = e.Media.StreamURL
				if fi, err := os.Stat(filepath.Join(media, rel)); err != nil {
					bad(srv.Name, "%s is not in the media folder: %v", rel, err)
				} else if !fi.IsDir() && e.Size != fi.Size() {
					bad(srv.Name, "%s: size %d, is %d", rel, e.Size, fi.Size())
				}
			} else if e.Kind == "folder" || e.Kind == "share" {
				rec(e.Path)
			}
		}
	}
	rec("/")
	good(srv.Name, "%d folders, %d playable files listed in %v", folders, len(files), time.Since(start).Round(time.Millisecond))
	return files
}

func get(u string, from, to int64) ([]byte, error) {
	req, err := http.NewRequest(http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	if to >= 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", from, to))
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	return io.ReadAll(resp.Body)
}

// compare reads small files whole and four ranges of every other, eight at
// a time.
func compare(srv store.MountServer, files map[string]string) {
	start := time.Now()
	var wg sync.WaitGroup
	var mu sync.Mutex
	slots := make(chan struct{}, 8)
	var whole, ranges int
	for rel, u := range files {
		local := filepath.Join(media, rel)
		fi, err := os.Stat(local)
		if err != nil || fi.IsDir() || u == "" {
			continue
		}
		if strings.HasPrefix(rel, "千项/") && rand.IntN(50) != 0 {
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			slots <- struct{}{}
			defer func() { <-slots }()
			wrong := func(f string, a ...any) {
				mu.Lock()
				bad(srv.Name, "%s: %s", rel, fmt.Sprintf(f, a...))
				mu.Unlock()
			}
			f, err := os.Open(local)
			if err != nil {
				wrong("%v", err)
				return
			}
			defer f.Close()
			if fi.Size() < 40<<20 {
				got, err := get(u, 0, -1)
				want, _ := io.ReadAll(f)
				if err != nil || sha256.Sum256(got) != sha256.Sum256(want) {
					wrong("whole file differs (%d of %d bytes, %v)", len(got), len(want), err)
				}
				mu.Lock()
				whole++
				mu.Unlock()
				return
			}
			for range 4 {
				from := rand.Int64N(fi.Size() - 3<<20)
				n := rand.Int64N(3<<20) + 1
				got, err := get(u, from, from+n-1)
				want := make([]byte, n)
				_, _ = f.ReadAt(want, from)
				if err != nil || !bytes.Equal(got, want) {
					wrong("range %d+%d differs (%d bytes, %v)", from, n, len(got), err)
				}
				mu.Lock()
				ranges++
				mu.Unlock()
			}
		}()
	}
	wg.Wait()
	good(srv.Name, "%d whole files and %d ranges compared in %v", whole, ranges, time.Since(start).Round(time.Millisecond))
}

func writes(srv store.MountServer) {
	fs := vfs.FileStore{Server: srv, Dir: "/写入测试-" + srv.Name}
	if err := vfs.MakeFolder(srv, fs.Dir); err != nil {
		bad(srv.Name, "make a folder: %v", err)
		return
	}
	defer os.RemoveAll(filepath.Join(media, "写入测试-"+srv.Name))
	data := []byte("写入 " + time.Now().String())
	for range 2 { // the second replaces the first
		if err := fs.Put("a 文件.json", data); err != nil {
			bad(srv.Name, "write: %v", err)
			return
		}
	}
	got, err := fs.Get("a 文件.json")
	if err != nil || !bytes.Equal(got, data) {
		bad(srv.Name, "read back: %q %v", got, err)
	}
	if err := fs.Delete("a 文件.json"); err != nil {
		bad(srv.Name, "delete: %v", err)
	}
	if l, err := fs.List(""); err != nil || len(l) != 0 {
		bad(srv.Name, "after deleting: %v %v", l, err)
	}
	good(srv.Name, "folder made, file written, replaced, read and deleted")
}

func speed(srv store.MountServer, files map[string]string, rel string) {
	u := files[rel]
	if u == "" {
		bad(srv.Name, "no %s", rel)
		return
	}
	fi, err := os.Stat(filepath.Join(media, rel))
	if err != nil {
		bad(srv.Name, "%v", err)
		return
	}
	// Each reader another part of the file, so that no cache helps.
	run := func(readers int, each, base int64) float64 {
		start := time.Now()
		var wg sync.WaitGroup
		for i := range readers {
			wg.Add(1)
			go func() {
				defer wg.Done()
				from := base + int64(i)*each
				req, _ := http.NewRequest(http.MethodGet, u, nil)
				req.Header.Set("Range", fmt.Sprintf("bytes=%d-%d", from, from+each-1))
				resp, err := http.DefaultClient.Do(req)
				if err != nil {
					bad(srv.Name, "%v", err)
					return
				}
				defer resp.Body.Close()
				if n, err := io.Copy(io.Discard, resp.Body); n != each || err != nil {
					bad(srv.Name, "speed read: %d of %d, %v", n, each, err)
				}
			}()
		}
		wg.Wait()
		return float64(readers) * float64(each) / 1e6 / time.Since(start).Seconds()
	}
	part := fi.Size() / 8
	one := run(1, 2*part, 0)
	four := run(4, part, 2*part)
	start := time.Now()
	const seeks = 20
	for range seeks {
		from := 6*part + rand.Int64N(2*part-1<<20)
		if _, err := get(u, from, from+256<<10-1); err != nil {
			bad(srv.Name, "seek: %v", err)
		}
	}
	good(srv.Name, "one reader %.0f MB/s, four readers %.0f MB/s, a seek %.1f ms", one, four, float64(time.Since(start).Microseconds())/1000/seeks)
}

func gate(name, mode string, kbps int) {
	u := fmt.Sprintf("http://127.0.0.1:18700/fail?proto=%s&mode=%s&kbps=%d", url.QueryEscape(name), mode, kbps)
	resp, err := http.Get(u)
	if err != nil {
		bad(name, "control: %v", err)
		return
	}
	_ = resp.Body.Close()
	if resp.StatusCode != 200 {
		bad(name, "control: HTTP %d", resp.StatusCode)
	}
}

// gates tries every way to fail and that the client gets well again.
func gates(srv store.MountServer, gw string, files map[string]string) {
	proto, _, _ := strings.Cut(srv.Name, "-")
	defer gate(proto, "ok", 0)
	list := func(limit time.Duration) (error, bool) {
		ch := make(chan error, 1)
		go func() { _, err := vfs.ListDir(srv, gw, "/"); ch <- err }()
		select {
		case err := <-ch:
			return err, true
		case <-time.After(limit):
			return nil, false
		}
	}
	gate(proto, "drop", 0)
	if err, done := list(30 * time.Second); done && err == nil {
		bad(srv.Name, "drop: still lists")
	}
	gate(proto, "ok", 0)
	if err, _ := list(30 * time.Second); err != nil {
		bad(srv.Name, "after drop: %v", err)
	}
	gate(proto, "cut", 0)
	if err, _ := list(30 * time.Second); err != nil {
		bad(srv.Name, "after cut: %v", err)
	}
	gate(proto, "hang", 0)
	if err, done := list(2 * time.Second); done && err == nil {
		bad(srv.Name, "hang: answers")
	}
	gate(proto, "ok", 0)
	if err, _ := list(30 * time.Second); err != nil {
		bad(srv.Name, "after hang: %v", err)
	}
	for rel, u := range files {
		fi, err := os.Stat(filepath.Join(media, rel))
		if err != nil || fi.Size() < 8<<20 || fi.IsDir() {
			continue
		}
		gate(proto, "slow", 16000) // 2 MB/s
		start := time.Now()
		from := rand.Int64N(fi.Size() - 6<<20)
		if _, err := get(u, from, from+4<<20-1); err != nil {
			bad(srv.Name, "slow: %v", err)
		}
		mbit := 4 * 8.39 / time.Since(start).Seconds()
		gate(proto, "ok", 0)
		if mbit > 24 {
			bad(srv.Name, "slow 16 Mbit/s: %.1f", mbit)
		}
		good(srv.Name, "drop, cut, hang and back; slow 16 Mbit/s gives %.1f", mbit)
		return
	}
}

func wrongPassword(all []store.MountServer) {
	for _, srv := range all {
		if srv.Password == "" {
			continue
		}
		srv.ID += "-wrong"
		srv.Password = "nope"
		if r := vfs.TestServer(srv); r.OK {
			bad(srv.Name, "a wrong password is let in")
		}
	}
	good("all", "a wrong password is refused")
}
