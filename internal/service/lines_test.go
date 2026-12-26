package service

import (
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// Other PCs know a server by its first address, whichever is in use here.
func TestServerIdentityWithLines(t *testing.T) {
	one := vfs.NormalizeServer(store.MountServer{Protocol: "Emby", Host: "10.0.0.2"})
	two := one
	two.Lines = []store.ServerLine{{Host: "10.0.0.2"}, {Scheme: "https", Host: "emby.example.com", Port: 443}}
	two = vfs.NormalizeServer(vfs.OnLine(two, two.Lines[1]))
	if two.Host != "emby.example.com" || serverIdentity(one) != serverIdentity(two) {
		t.Fatal(two.Host, serverIdentity(one), serverIdentity(two))
	}
}
