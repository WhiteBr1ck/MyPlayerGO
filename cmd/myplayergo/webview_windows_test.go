package main

import "testing"

func TestWebViewMajor(t *testing.T) {
	for dir, want := range map[string]int{
		`C:\Program Files (x86)\Microsoft\EdgeWebView\Application\131.0.2903.70`: 131,
		`C:\x\92.0.902.55\`: 92, `C:\x\Application`: 0, ``: 0,
	} {
		if got := majorOf(dir); got != want {
			t.Errorf("%q: %d, want %d", dir, got, want)
		}
	}
	t.Logf("this computer: %d", webViewMajor())
}
