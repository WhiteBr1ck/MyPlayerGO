package vfs

import (
	"slices"
	"testing"
)

func TestRebase(t *testing.T) {
	const drive = "/dav/115-1a2b"
	for _, c := range []struct {
		from, to string
		in, want []string
	}{
		{drive, drive + "/影视", []string{"/影视", "/影视/电影", "/影视2", "/", "/照片"}, []string{"/", "/电影"}},
		{drive + "/影视", drive, []string{"/", "/电影"}, []string{"/影视", "/影视/电影"}},
		{drive + "/影视/", drive + "/影视", []string{"/电影/"}, []string{"/电影"}},
	} {
		if g := Rebase(c.from, c.to, c.in); !slices.Equal(g, c.want) {
			t.Errorf("%s to %s: %q, want %q", c.from, c.to, g, c.want)
		}
	}
}
