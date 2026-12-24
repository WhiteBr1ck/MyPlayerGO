package lyrics

import (
	"encoding/binary"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"

	"golang.org/x/text/encoding/simplifiedchinese"
)

func TestParseLRC(t *testing.T) {
	l := Parse("\ufeff[ti:夜航]\r\n[ar:林间]\r\n[offset:+500]\r\n[00:10.50]第一行\r\n[00:10.50]First line\r\n[01:02.3][00:20:25]Chorus <00:20.50>goes <00:21.00>on\r\n[00:30.00]\r\n[00:50.00]Last\r\n[00:51.00]\r\n[00:52.00]End")
	want := Lyrics{Synced: true, Lines: []Line{
		{At: 10, Text: "第一行", Sub: "First line"}, {At: 19.75, Text: "Chorus goes on"}, {At: 29.5}, {At: 49.5, Text: "Last"}, {At: 51.5, Text: "End"}, {At: 61.8, Text: "Chorus goes on"},
	}}
	if len(l.Lines) != len(want.Lines) || !l.Synced {
		t.Fatalf("%+v", l)
	}
	for i, w := range want.Lines {
		g := l.Lines[i]
		if g.Text != w.Text || g.Sub != w.Sub || g.At < w.At-0.001 || g.At > w.At+0.001 {
			t.Errorf("line %d: %+v, want %+v", i, g, w)
		}
	}
	if l := Parse("[00:01.00]\n[00:09.00]\n"); !l.Empty() {
		t.Errorf("times without words: %+v", l)
	}
}

func TestParsePlain(t *testing.T) {
	l := Parse("[ti:x]\n\nOne\nTwo\n\n\n[Chorus]\nThree\n\n")
	want := Lyrics{Lines: []Line{{Text: "One"}, {Text: "Two"}, {}, {Text: "[Chorus]"}, {Text: "Three"}}}
	if !reflect.DeepEqual(l, want) {
		t.Errorf("%+v", l)
	}
}

func TestDecodeGBK(t *testing.T) {
	b, _ := simplifiedchinese.GB18030.NewEncoder().Bytes([]byte("[00:01.00]晴天"))
	if l := Parse(Decode(b)); len(l.Lines) != 1 || l.Lines[0].Text != "晴天" {
		t.Errorf("%+v", l)
	}
}

func sylt(pieces ...any) []byte {
	b := []byte{3, 'e', 'n', 'g', 2, 1, 0}
	for i := 0; i < len(pieces); i += 2 {
		b = append(append(b, pieces[i].(string)...), 0)
		b = binary.BigEndian.AppendUint32(b, uint32(pieces[i+1].(int)))
	}
	return b
}

func TestParseSYLT(t *testing.T) {
	want := []Line{{At: 1, Text: "Hello world"}, {At: 3, Text: "Again"}}
	for name, b := range map[string][]byte{
		"lines":          sylt("Hello world", 1000, "Again", 3000),
		"words":          sylt("Hello ", 1000, "world\n", 1500, "Again\n", 3000),
		"leading breaks": sylt("\nHello ", 1000, "world", 1500, "\nAgain", 3000),
	} {
		if l := ParseSYLT(b); !l.Synced || !reflect.DeepEqual(l.Lines, want) {
			t.Errorf("%s: %+v", name, l)
		}
	}
	for _, b := range [][]byte{nil, {3, 'e', 'n', 'g', 2, 1}, {3, 'e', 'n', 'g', 1, 1, 0, 'a', 0, 0, 0, 0, 1}, sylt("x", 1)[:9]} {
		if l := ParseSYLT(b); !l.Empty() {
			t.Errorf("%v: %+v", b, l)
		}
	}
}

func TestFind(t *testing.T) {
	var asked string
	list := []entry{
		{TrackName: "晴天 (Live)", ArtistName: "周杰伦", Duration: 330, Synced: "[00:01.00]live", Plain: "live"},
		{TrackName: "晴天", ArtistName: "周杰伦", Duration: 269, Synced: "[00:02.00]studio", Plain: "studio"},
		{TrackName: "晴天", ArtistName: "周杰伦", Duration: 269, Plain: "words only"},
		{TrackName: "晴天", ArtistName: "周杰伦", Duration: 269, Instrumental: true},
	}
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = r.URL.Query().Get("artist_name")
		_ = json.NewEncoder(w).Encode(list)
	}))
	defer ts.Close()
	old := Base
	Base = ts.URL
	defer func() { Base = old }()
	l, err := Find(t.Context(), ts.Client(), Song{Title: "晴天", Artist: "周杰伦 / 某人", Duration: 270})
	if err != nil || !l.Synced || l.Lines[0].Text != "studio" || asked != "周杰伦" {
		t.Errorf("%+v, %v (asked for %q)", l, err, asked)
	}
	// Another recording: its words, not its times.
	l, err = Find(t.Context(), ts.Client(), Song{Title: "晴天", Artist: "周杰伦", Duration: 200})
	if err != nil || l.Synced || l.Empty() {
		t.Errorf("another length: %+v, %v", l, err)
	}
	list = nil
	if _, err := Find(t.Context(), ts.Client(), Song{Title: "晴天", Artist: "周杰伦"}); !errors.Is(err, ErrNone) {
		t.Error(err)
	}
	if _, err := Find(t.Context(), ts.Client(), Song{Title: "晴天"}); !errors.Is(err, ErrNone) {
		t.Error(err)
	}
}
