package service

import (
	"slices"
	"testing"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/speech"
)

func TestSpokenIn(t *testing.T) {
	for _, c := range []struct {
		lang, code string
		want       bool
	}{{"zh", "zh-CN", true}, {"zh", "zh-TW", false}, {"yue", "zh-CN", false}, {"en", "en", true}, {"ja", "en", false}, {"", "en", false}} {
		if spokenIn(c.lang, c.code) != c.want {
			t.Errorf("%q into %q", c.lang, c.code)
		}
	}
}

func TestSpeechNotes(t *testing.T) {
	var n speechNotes
	if at, more := n.need(40, 100); at != 40 || !more {
		t.Errorf("nothing yet: %v %v", at, more)
	}
	n.add(40, 60)
	n.add(0, 20)
	n.add(59, 70)
	if !slices.Equal(n.Spans, []span{{0, 20}, {40, 70}}) {
		t.Errorf("%v", n.Spans)
	}
	for _, c := range [][2]float64{{10, 20}, {30, 30}, {45, 70}, {39.8, 70}} {
		if at, _ := n.need(c[0], 100); at != c[1] {
			t.Errorf("from %v: %v, want %v", c[0], at, c[1])
		}
	}
	n.add(20, 40)
	n.add(70, 100)
	if _, more := n.need(0, 100); more || len(n.Spans) != 1 {
		t.Errorf("the whole film: %v", n.Spans)
	}
	n.put([]speech.Line{{Start: 10, End: 12, Text: "b"}, {Start: 1, End: 2, Text: "a"}})
	n.put([]speech.Line{{Start: 10.2, End: 12, Text: "b again"}, {Start: 5, End: 6, Text: "c"}})
	got := ""
	for _, l := range n.Lines {
		got += l.Text + " "
	}
	if got != "a c b " {
		t.Errorf("%q", got)
	}
}
