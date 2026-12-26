package service

import (
	"errors"
	"testing"
)

// The error of OpenList's 迅雷 driver, shortened.
const thunderAsks = "OpenList: failed init storage but storage is already created: failed init storage: \n<div style=\"x\">\n<h3>This login requires verification</h3><pre><code>{\n  \"creditkey\": \"ck0.abc\",\n  \"reviewurl\": \"https://i.xunlei.com/xlcaptcha/vertifyPhone.html?a=1\\u0026deviceid=div101.x\",\n  \"deviceid\": \"div101.x\",\n  \"devicesign\": \"div101.x\"\n}</code></pre></div> (500)"

func TestReviewOf(t *testing.T) {
	r, ok := reviewOf(errors.New(thunderAsks))
	if !ok || r.Panel["creditkey"] != "ck0.abc" || r.Panel["reviewurl"] != "https://i.xunlei.com/xlcaptcha/vertifyPhone.html?a=1&deviceid=div101.x" {
		t.Fatalf("%v %+v", ok, r)
	}
	r, ok = reviewOf(errors.New(`need verify: <a target="_blank" href="https://captcha.example/x?a=1&amp;b=2">Click Here</a>`))
	if !ok || r.URL != "https://captcha.example/x?a=1&b=2" {
		t.Fatalf("%v %+v", ok, r)
	}
	for _, s := range []string{
		"password wrong",
		"need verify: \n<body><img src=\"data:…\"/></body>",
		`<code>{"creditkey":"a","reviewurl":"https://xunlei.com.evil.example/"}</code>`,
		`<code>{"creditkey":"a","reviewurl":"javascript:alert(1)"}</code>`,
	} {
		if _, ok := reviewOf(errors.New(s)); ok {
			t.Errorf("%q asks for something", s)
		}
	}
}

func TestCaptchaTokenIn(t *testing.T) {
	for in, want := range map[string]string{
		"xlaccsdk01://xunlei.com/callback?state=harbor&captcha_token=ck0.t&expires_in=300": "ck0.t",
		"https://xunlei.com/callback?captcha_token=x":                                      "",
		"xlaccsdk01://xunlei.com/callback?state=harbor":                                    "",
	} {
		if got := captchaTokenIn(in); got != want {
			t.Errorf("%s: %q", in, got)
		}
	}
}

func TestSignInReviewed(t *testing.T) {
	shown, device := 0, ""
	show := func(r driveReview) (map[string]string, error) {
		shown++
		return map[string]string{"credit_key": "ck-new"}, nil
	}
	// Asks once, then for the number with its country.
	var names []string
	err := signInReviewed(map[string]any{"username": "13800000000", "password": "p", "credit_key": "", "device_id": ""}, func(m map[string]any) error {
		names = append(names, m["username"].(string))
		if device == "" {
			device = m["device_id"].(string)
		} else if m["device_id"] != device {
			t.Error("another device")
		}
		if m["credit_key"] != "ck-new" {
			return errors.New(thunderAsks)
		}
		if m["username"] != "+8613800000000" {
			return errors.New("invalid phone_number")
		}
		return nil
	}, show)
	if err != nil || shown != 1 || len(names) != 3 || len(device) != 32 {
		t.Fatal(err, shown, names, device)
	}
	// Asks again and again: it ends.
	shown = 0
	err = signInReviewed(map[string]any{"username": "a@b.c"}, func(map[string]any) error { return errors.New(thunderAsks) }, show)
	if err == nil || shown != 3 {
		t.Fatal(err, shown)
	}
	// A wrong password isn't tried twice; a closed page ends it.
	n := 0
	if err = signInReviewed(map[string]any{"username": "13800000000"}, func(map[string]any) error { n++; return errors.New("密码错误") }, show); err == nil || n != 1 {
		t.Fatal(err, n)
	}
	n = 0
	err = signInReviewed(map[string]any{}, func(map[string]any) error { n++; return errors.New(thunderAsks) }, func(driveReview) (map[string]string, error) { return nil, errReviewClosed })
	if !errors.Is(err, errReviewClosed) || n != 1 {
		t.Fatal(err, n)
	}
}
