package speech

import (
	"strings"
	"testing"
)

func said(start float64, step float64, tokens ...string) Words {
	w := Words{Start: start, Tokens: tokens}
	for i := range tokens {
		w.At = append(w.At, float64(i)*step)
	}
	w.End = start + float64(len(tokens))*step + 0.3
	return w
}

func texts(l []Line) string {
	var s []string
	for _, x := range l {
		s = append(s, x.Text)
	}
	return strings.Join(s, "|")
}

func TestLines(t *testing.T) {
	for _, c := range []struct {
		w    Words
		want string
	}{
		{said(10, 0.2, " All", " right", ",", " fine", ".", " I", "'m", " with", " Mr.", " Smith", "."), "All right, fine.|I'm with Mr. Smith."},
		{said(10, 4, " The", "."), ""},
		{said(10, 0.2, " The", "."), ""},
		{said(10, 0.2, "<|en|>", "<|Speech|>", "."), ""},
		{said(10, 0.2, "今", "天", "天", "气", "很", "好", "。", "我", "们", "走", "吧", "。"), "今天天气很好|我们走吧"},
		{said(10, 0.2, "它", "有", " 3.", "5", " 米"), "它有 3.5 米"},
		{said(10, 0.25, strings.Split("这是一句很长很长的话里面没有句号，但是有一个逗号所以应该在逗号那里断开", "")...), "这是一句很长很长的话里面没有句号|但是有一个逗号所以应该在逗号那里断开"},
		{said(10, 0.2, strings.Split("骨太先生またこ田君と呼んでくださいどっちか決めとけよお前", "")...), "骨太先生またこ田君と呼んでくださいどっちか|決めとけよお前"},
	} {
		if got := texts(Lines(c.w)); got != c.want {
			t.Errorf("%q\n want %q", got, c.want)
		}
	}
	// No line is over the next, and each can be read.
	long := said(0, 0.3, strings.SplitAfter(" one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty", " ")...)
	for i := range long.Tokens {
		long.Tokens[i] = " " + strings.TrimSpace(long.Tokens[i])
	}
	l := Lines(long)
	if len(l) < 2 {
		t.Fatalf("not cut: %v", l)
	}
	for i := range l {
		if len(l[i].Text) > 80 || i > 0 && l[i].Start < l[i-1].End-0.001 {
			t.Errorf("%+v", l)
		}
	}
}
