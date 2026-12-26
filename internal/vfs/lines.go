package vfs

import (
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

// 线路: a Jellyfin or Emby server reached at several addresses (at home,
// through a tunnel, over a CDN). MountServer.Lines holds them all, the first
// being the server's own on every PC; the address fields are the one in use,
// so nothing else has to know.

// HasLines says a server of this kind can have several addresses. (Plex
// finds its own.)
func HasLines(protocol string) bool { return protocol == "Jellyfin" || protocol == "Emby" }

func lineOf(s store.MountServer) store.ServerLine {
	return store.ServerLine{Scheme: s.Scheme, Host: s.Host, Port: s.Port, Path: s.Path}
}

// OnLine is the server reached at line l.
func OnLine(s store.MountServer, l store.ServerLine) store.MountServer {
	s.Scheme, s.Host, s.Port, s.Path, s.Address = l.Scheme, l.Host, l.Port, l.Path, ""
	migrateServer(&s)
	return s
}

func lineBase(s store.MountServer, l store.ServerLine) string {
	return strings.ToLower(strings.TrimRight(mbBase(OnLine(s, l)), "/"))
}

// LineAt is the line in use, by its place; 0 without any.
func LineAt(s store.MountServer) int {
	at := lineBase(s, lineOf(s))
	return max(0, slices.IndexFunc(s.Lines, func(l store.ServerLine) bool { return lineBase(s, l) == at }))
}

// KeepLine is s on the line old was on, if s has it.
func KeepLine(s, old store.MountServer) store.MountServer {
	at := lineBase(old, lineOf(old))
	for _, l := range s.Lines {
		if lineBase(s, l) == at {
			return OnLine(s, l)
		}
	}
	return s
}

// FirstLine is the server at its first address, by which other PCs know it.
func FirstLine(s store.MountServer) store.MountServer {
	if len(s.Lines) > 1 {
		return OnLine(s, s.Lines[0])
	}
	return s
}

// tidyLines drops empty and repeated lines, and all of them when one is
// left: that is the server's address then. The one in use must be among them.
func tidyLines(s store.MountServer) store.MountServer {
	if !HasLines(s.Protocol) {
		s.Lines = nil
		return s
	}
	var out []store.ServerLine
	seen := map[string]bool{}
	for _, l := range s.Lines {
		l.Name, l.Host, l.Path = strings.TrimSpace(l.Name), strings.TrimSpace(l.Host), strings.TrimSpace(l.Path)
		if l.Host == "" {
			continue
		}
		if l.Scheme != "https" {
			l.Scheme = "http"
		}
		if l.Port == DefaultPort(s.Protocol, l.Scheme) {
			l.Port = 0
		}
		if at := lineBase(s, l); !seen[at] {
			seen[at] = true
			out = append(out, l)
		}
	}
	s.Lines = out
	if len(out) > 0 && !seen[lineBase(s, lineOf(s))] {
		s = OnLine(s, out[0])
	}
	if len(out) < 2 {
		s.Lines = nil
	}
	return s
}

// ToLine moves an address of the server, whichever line it was made on, to
// the line in use.
func ToLine(s store.MountServer, addr string) string {
	at, low := strings.TrimRight(mbBase(s), "/"), strings.ToLower(addr)
	best := ""
	for _, l := range s.Lines {
		if b := lineBase(s, l); len(b) > len(best) && strings.HasPrefix(low, b+"/") {
			best = b
		}
	}
	if best == "" {
		return addr
	}
	return at + addr[len(best):]
}

// CarrySession lets a server whose line changed go on with its session: a
// new sign-in of the same device would end the one a film is played with.
func CarrySession(from, to store.MountServer) {
	mbSessions.Lock()
	defer mbSessions.Unlock()
	if s, ok := mbSessions.m[mbKey(from)]; ok {
		mbSessions.m[mbKey(to)] = s
	}
}

// LineState is how a line answers: in how many ms, 0 when it doesn't; Other
// says another server answers there.
type LineState struct {
	Ms    int  `json:"ms"`
	Other bool `json:"other,omitempty"`
}

// PingLines asks every line of the server at once.
func PingLines(s store.MountServer) []LineState {
	out, ids := make([]LineState, len(s.Lines)), make([]string, len(s.Lines))
	var wg sync.WaitGroup
	for i, l := range s.Lines {
		wg.Go(func() {
			srv := OnLine(s, l)
			c := *clientFor(srv)
			c.Timeout = 6 * time.Second
			start := time.Now()
			info, err := mbPublicInfoWith(&c, srv)
			if err == nil {
				out[i].Ms, ids[i] = max(1, int(time.Since(start).Milliseconds())), info.ID
			}
		})
	}
	wg.Wait()
	own := ids[LineAt(s)]
	for i, id := range ids {
		out[i].Other = own != "" && id != "" && id != own
	}
	return out
}

func mbPublicInfo(srv store.MountServer) (MediaServerInfo, error) {
	return mbPublicInfoWith(clientFor(srv), srv)
}
