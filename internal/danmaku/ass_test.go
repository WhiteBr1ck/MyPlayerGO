package danmaku

import (
	"fmt"
	"strings"
	"testing"
)

const assHead = "[Script Info]\r\nPlayResX: 1920\r\nPlayResY: 1080\r\n\r\n[V4+ Styles]\r\nFormat: Name, Fontname, Fontsize, PrimaryColour, Alignment\r\nStyle: D,Arial,50,&H33FFFFFF,7\r\n\r\n[Events]\r\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\r\n"

func TestParseASS(t *testing.T) {
	b := "\xef\xbb\xbf" + assHead +
		"Dialogue: 0,0:00:05.50,0:00:13.50,D,,0,0,0,,{\\move(1920, 25, -200, 25)}你好, 世界\r\n" +
		"Dialogue: 0,0:00:01.00,0:00:09.00,D,,0,0,0,,{\\an7\\move(1920,75,-100,75)\\c&H0000FF&}红\r\n" +
		"Dialogue: 0,1:00:02.00,1:00:06.00,D,,0,0,0,,{\\an8\\pos(960,40)\\1c&H00FF00&}顶\r\n" +
		"Dialogue: 0,1:00:03.00,1:00:07.00,D,,0,0,0,,{\\pos(960,1000)}底\r\n" +
		"Dialogue: 0,1:00:04.00,1:00:07.00,D,,0,0,0,,{\\move(1920,1,-9,1)}\r\n" +
		"Dialogue: 0,1:00:05.00,1:00:13.00,D,,0,0,0,,{\\move(1920,1,-9,1)}尾\r\n"
	want := []Comment{{1, 1, 0xFF0000, "红"}, {5.5, 1, 0xFFFFFF, "你好, 世界"}, {3602, 5, 0x00FF00, "顶"}, {3603, 4, 0xFFFFFF, "底"}, {3605, 1, 0xFFFFFF, "尾"}}
	if got := ParseASS([]byte(b)); fmt.Sprint(got) != fmt.Sprint(want) {
		t.Fatalf("got %v", got)
	}
	// Subtitles are none, signs that move included.
	sub := assHead + strings.Repeat("Dialogue: 0,0:00:05.50,0:00:13.50,D,,0,0,0,,对白\r\n", 40) + strings.Repeat("Dialogue: 0,0:00:05.50,0:00:13.50,D,,0,0,0,,{\\move(1,2,3,4)}招牌\r\n", 5)
	if got := ParseASS([]byte(sub)); got != nil {
		t.Fatalf("subtitles read as comments: %d", len(got))
	}
	if l, err := Parse([]byte(`<i><d p="1.5,1,25,16777215">x</d></i>`)); err != nil || len(l) != 1 {
		t.Fatalf("xml: %v %v", l, err)
	}
}
