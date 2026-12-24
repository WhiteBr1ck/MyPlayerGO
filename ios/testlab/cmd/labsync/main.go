// Command labsync is a second copy of an account's data, as the desktop app
// keeps it: the same services on a data folder of their own. With it the
// phone's sync is tested against "the PC" on the lab's servers.
//
//	labsync -data <folder> [-proto WebDAV|SMB|SFTP|NFS|FTP] [-folder /path] <command> …
//
//	new <username> [password]   an account with servers, history, favourites, settings and a playlist, put into the folder
//	join <username> [password]  signs in to the folder's account
//	sync                        syncs once
//	play <path> <seconds>       a film of the NAS was watched up to there
//	fav <id> | unfav <id>       a favourite
//	set accent|theme|bluray <value>
//	shortcut <path>             a folder of this PC
//	state                       what it holds, as JSON
//	clean                       removes the folder's files from the server
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/fonts"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/iptv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/service"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, "labsync:", err)
		os.Exit(1)
	}
}

func labServer(proto string) store.MountServer {
	s := store.MountServer{ID: "pc-" + strings.ToLower(proto), Name: "Lab " + proto, Protocol: proto, Host: "127.0.0.1", Username: "test", Password: "test123"}
	switch proto {
	case "WebDAV":
		s.Port, s.Path, s.Scheme = 18080, "/dav", "http"
	case "SMB":
		s.Port, s.Path = 18445, "/media"
	case "SFTP":
		s.Port, s.Path = 12022, "/media"
	case "NFS":
		s.Port, s.MountPort, s.Path, s.Username, s.Password = 12049, 12049, "/media", "", ""
	case "FTP":
		s.Port, s.Path, s.Scheme = 12021, "/", "ftp"
	default:
		check(fmt.Errorf("no lab server %s", proto))
	}
	return vfs.NormalizeServer(s)
}

func main() {
	data := flag.String("data", "", "the PC's data folder")
	proto := flag.String("proto", "WebDAV", "the server the sync folder is on")
	folder := flag.String("folder", "/labsync", "the sync folder")
	flag.Parse()
	args := flag.Args()
	if *data == "" || len(args) == 0 {
		flag.Usage()
		os.Exit(2)
	}
	log.SetOutput(io.Discard)
	arg := func(i int) string {
		if i < len(args) {
			return args[i]
		}
		return ""
	}
	fs := vfs.FileStore{Server: labServer(*proto), Dir: *folder}
	if args[0] == "clean" {
		names, err := fs.List("")
		check(err)
		for _, n := range names {
			if strings.HasPrefix(n, "MyPlayerGO-") {
				check(fs.Delete(n))
			}
		}
		return
	}

	check(os.MkdirAll(*data, 0o755))
	st := store.NewManagerAt(*data, *data)
	gw, err := vfs.StartGateway(st)
	check(err)
	defer gw.Close()
	fi := fonts.NewIndexer(filepath.Join(*data, "font-stage"))
	a := service.NewAppAPI(st, fi, gw, mpv.NewController(*data, st, fi), false)
	loc := store.LocalProfile{SyncServerID: labServer(*proto).ID, SyncFolder: *folder}

	switch args[0] {
	case "new":
		check(vfs.MakeFolder(labServer(*proto), *folder))
		now := time.Now().UnixMilli()
		check(st.Update(func(s *store.State) {
			s.Servers = []store.MountServer{labServer("WebDAV"), labServer("SMB")}
			s.Settings.Accent, s.Settings.Theme, s.Settings.BlurayMenuEnabled = "teal", "dark", true
			s.Shortcuts = []store.FolderShortcut{{ID: "sc-1", Name: "Films", Path: `D:\Films`}}
			s.History = []store.HistoryEntry{
				{MediaID: "pc-1", Title: "PC film", Path: "smb://127.0.0.1/media/电影/pc-film.mkv", ServerID: "pc-smb", PositionSec: 600, DurationSec: 7200, PlayedAt: now - 7200e3, IsRealFile: true},
				{MediaID: "pc-2", Title: "Local film", Path: `D:\Films\local.mkv`, ServerID: "local", PositionSec: 60, DurationSec: 7200, PlayedAt: now - 3600e3, IsRealFile: true},
			}
			s.FavoriteIDs = []string{"pc-1"}
		}))
		_, err := a.AccountNameDefault(store.LocalProfile{Name: arg(1), Username: arg(1), Emoji: "🦊", Signature: "from the PC"})
		check(err)
		_, err = a.IptvSaveSource(iptv.Source{Name: "PC TV", URL: "http://127.0.0.1:18800/playlist.m3u"})
		check(err)
		_, err = a.AccountCloudEnable(loc, "new", "")
		check(err)
		if arg(2) != "" {
			_, err = a.AccountPasswordSet("", arg(2))
			check(err)
		}
	case "join":
		_, err := a.UpsertServer(labServer(*proto))
		check(err)
		list, err := a.AccountListRemote(loc)
		check(err)
		i := slices.IndexFunc(list, func(r service.RemoteAccount) bool { return r.Username == arg(1) })
		if i < 0 {
			check(fmt.Errorf("no account %s in %s", arg(1), *folder))
		}
		r, err := a.AccountSignIn(loc, list[i].ID, arg(2), "")
		check(err)
		if r.Ask {
			check(fmt.Errorf("this PC has records of its own"))
		}
	case "sync":
		_, err := a.AccountSyncNow()
		check(err)
	case "play":
		sec, err := strconv.ParseFloat(arg(2), 64)
		check(err)
		// The server its address is on: part of what the sync knows it by.
		on := "SMB"
		if strings.HasPrefix(arg(1), "http") {
			on = "WebDAV"
		}
		i := slices.IndexFunc(st.Snapshot().Servers, func(v store.MountServer) bool { return v.Protocol == on })
		if i < 0 {
			check(fmt.Errorf("no %s server here", on))
		}
		st.UpsertHistory(store.HistoryEntry{MediaID: vfs.MediaIDForPath(arg(1)), Title: filepath.Base(arg(1)), Path: arg(1), ServerID: st.Snapshot().Servers[i].ID, PositionSec: sec, DurationSec: 7200, PlayedAt: time.Now().UnixMilli(), IsRealFile: true})
	case "fav":
		check(a.SaveFavorites(append(st.Snapshot().FavoriteIDs, arg(1))))
	case "unfav":
		check(a.SaveFavorites(slices.DeleteFunc(st.Snapshot().FavoriteIDs, func(id string) bool { return id == arg(1) })))
	case "set":
		check(st.Update(func(s *store.State) {
			switch arg(1) {
			case "accent":
				s.Settings.Accent = arg(2)
			case "theme":
				s.Settings.Theme = arg(2)
			case "bluray":
				s.Settings.BlurayMenuEnabled = arg(2) == "on"
			}
		}))
	case "shortcut":
		check(st.Update(func(s *store.State) {
			s.Shortcuts = append(s.Shortcuts, store.FolderShortcut{ID: "sc-" + strconv.Itoa(len(s.Shortcuts)+1), Name: filepath.Base(arg(1)), Path: arg(1)})
		}))
	case "state":
	default:
		flag.Usage()
		os.Exit(2)
	}

	type film struct {
		Path     string  `json:"path"`
		Position float64 `json:"position"`
		PlayedAt string  `json:"playedAt"`
	}
	type server struct {
		Name       string `json:"name"`
		Protocol   string `json:"protocol"`
		User       string `json:"user"`
		NeedsLogin bool   `json:"needsLogin"`
	}
	s := st.Snapshot()
	out := map[string]any{"accent": s.Settings.Accent, "theme": s.Settings.Theme, "language": s.Settings.Language, "bluray": s.Settings.BlurayMenuEnabled, "favorites": s.FavoriteIDs}
	films, servers, folders, tv := []film{}, []server{}, []string{}, []string{}
	for _, h := range s.History {
		films = append(films, film{h.Path, h.PositionSec, time.UnixMilli(h.PlayedAt).Format("15:04:05")})
	}
	for _, v := range s.Servers {
		servers = append(servers, server{v.Name, v.Protocol, v.Username, v.NeedsLogin})
	}
	for _, f := range s.Shortcuts {
		folders = append(folders, f.Path)
	}
	for _, v := range a.IptvGetData().Sources {
		tv = append(tv, v.Name)
	}
	out["history"], out["servers"], out["folders"], out["tv"] = films, servers, folders, tv
	for _, p := range s.Profiles {
		if p.ID == s.ActiveProfileID {
			out["account"] = map[string]any{"name": p.Name, "username": p.Username, "emoji": p.Emoji, "signature": p.Signature, "photo": p.Avatar != "", "synced": p.LastSynced, "error": p.SyncError, "password": p.LoginSync}
		}
	}
	b, _ := json.MarshalIndent(out, "", " ")
	fmt.Println(string(b))
}
