package service

import (
	"context"
	"crypto/md5"
	"encoding/hex"
	"encoding/json"
	"errors"
	"html"
	"maps"
	"net/url"
	"os"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/drives"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// 迅雷 (and PikPak, on the same accounts' system) may want a sign-in
// confirmed: by a text message, or by a slider. OpenList's drivers put what
// that takes into the text of their error, for the user to carry it to the
// drive's page and the answer back by hand. Here the page opens in a window
// and the answer is taken from it.

// driveReview is what a driver's error asks for.
type driveReview struct {
	// Panel is the data of 迅雷's page for a text message; its answer is
	// the driver's credit_key.
	Panel map[string]string
	// URL is a page that ends with an address holding captcha_token.
	URL string
}

// thunderPanel is the page the 迅雷 app shows for it. It asks the app for the
// data and gives it the answer through XLJSWebViewBridge.
var thunderPanel = "https://i.xunlei.com/xlcaptcha/android.html"

var (
	reviewJSON = regexp.MustCompile(`(?s)<code>\s*(\{.*?\})\s*</code>`)
	reviewLink = regexp.MustCompile(`need verify: <a [^>]*href="(https://[^"]+)"`)
)

// reviewOf reads a driver's error. ok false: it asks for nothing.
func reviewOf(err error) (r driveReview, ok bool) {
	if err == nil {
		return r, false
	}
	s := err.Error()
	if m := reviewJSON.FindStringSubmatch(s); m != nil {
		raw := m[1]
		if json.Unmarshal([]byte(raw), &r.Panel) != nil {
			_ = json.Unmarshal([]byte(html.UnescapeString(raw)), &r.Panel)
		}
		if u, err := url.Parse(r.Panel["reviewurl"]); err == nil && r.Panel["creditkey"] != "" && ofThunder(u) {
			return r, true
		}
		return driveReview{}, false
	}
	if m := reviewLink.FindStringSubmatch(s); m != nil {
		return driveReview{URL: html.UnescapeString(m[1])}, true
	}
	return r, false
}

func ofThunder(u *url.URL) bool {
	h := strings.ToLower(u.Hostname())
	return (u.Scheme == "https" || u.Scheme == "http") && (h == "xunlei.com" || strings.HasSuffix(h, ".xunlei.com"))
}

// panelBridge stands in for the 迅雷 app in its page.
func panelBridge(data map[string]string) string {
	b, _ := json.Marshal(data)
	return `if (window === top) window.XLJSWebViewBridge = { sendMessage(name, value, cb) {
	if (name === 'nativeGetUserDeviceInfo') { if (cb) setTimeout(() => window[cb](` + string(b) + `)); return; }
	if (name !== 'nativeRecvOperationResult') return;
	try {
		const r = typeof value === 'string' ? JSON.parse(value) : value, d = typeof r.roData === 'string' ? JSON.parse(r.roData) : r.roData;
		window.__mpgReview = String(r.roErrorCode) === '0' && d && d.creditkey ? { key: String(d.creditkey) } : { off: true };
	} catch (e) { window.__mpgReview = { off: true }; }
} };`
}

const panelAnswer = `JSON.stringify(window.__mpgReview || {})`

var errReviewClosed = errors.New("the verification was closed")

// reviews is the verification under way: one at a time.
var reviews struct {
	sync.Mutex
	cancel context.CancelFunc
}

// DriveReviewCancel ends a verification: the sheet it belongs to has closed.
func (a *AppAPI) DriveReviewCancel() {
	reviews.Lock()
	defer reviews.Unlock()
	if reviews.cancel != nil {
		reviews.cancel()
	}
}

// showReview opens the page of r and returns what to give the driver.
func (a *AppAPI) showReview(ctx context.Context, kind string, r driveReview) (map[string]string, error) {
	ctx, cancel := context.WithTimeout(ctx, driveSignInLimit)
	defer cancel()
	reviews.Lock()
	if reviews.cancel != nil {
		reviews.cancel()
	}
	reviews.cancel = cancel
	reviews.Unlock()

	at, preload := r.URL, ""
	if r.Panel != nil {
		at, preload = thunderPanel, panelBridge(r.Panel)
		if t := os.Getenv("MPG_DRIVES_LOGIN"); t != "" && os.Getenv("MPG_DEBUG_DIR") != "" {
			at = t // tests: a page of their own
		}
	}
	a.mu.Lock()
	parent := a.mainWin
	a.mu.Unlock()
	win := mygo.NewWindow(mygo.WindowOptions{
		Title: i18n.T("drive.review.title"), URL: at, Width: 460, Height: 620, MinWidth: 360, MinHeight: 420,
		Parent: parent, DisableMinimize: true,
		Page: mygo.PageOptions{Session: mygo.NewEphemeralSession(), Untrusted: true, PreloadScript: preload},
	})
	defer win.Destroy()
	answer := make(chan map[string]string, 1)
	win.Page().OnWillNavigate(func(e *mygo.NavigateEvent) {
		if t := captchaTokenIn(e.URL); t != "" {
			e.PreventDefault()
			select {
			case answer <- map[string]string{"captcha_token": t}:
			default:
			}
			return
		}
		if u := e.URL; !strings.HasPrefix(u, "https://") && !strings.HasPrefix(u, "http://127.0.0.1:") && !strings.HasPrefix(u, "about:") {
			e.PreventDefault()
		}
	})
	win.OnClosed(cancel)
	DriveSignInEvent.Broadcast(DriveSignIn{Kind: kind, Phase: "page"})
	defer DriveSignInEvent.Broadcast(DriveSignIn{Kind: kind, Phase: "opening"})
	for {
		select {
		case got := <-answer:
			return got, nil
		case <-ctx.Done():
			return nil, errReviewClosed
		case <-time.After(drivePoll):
		}
		if r.Panel == nil {
			continue
		}
		var st struct {
			Key string `json:"key"`
			Off bool   `json:"off"`
		}
		evalJSON(win, panelAnswer, &st)
		if st.Key != "" {
			return map[string]string{"credit_key": st.Key}, nil
		}
		if st.Off {
			return nil, errReviewClosed
		}
	}
}

// captchaTokenIn is the token in the address a verification ends with
// (xlaccsdk01://…/callback?captcha_token=…), "" for any other address.
func captchaTokenIn(addr string) string {
	u, err := url.Parse(addr)
	if err != nil || !strings.HasPrefix(u.Scheme, "xlaccsdk") {
		return ""
	}
	return u.Query().Get("captcha_token")
}

var phoneCN = regexp.MustCompile(`^1\d{10}$`)

// signInReviewed connects a drive whose driver may want the sign-in
// confirmed. try is a sign-in with these fields, show a verification.
func signInReviewed(add map[string]any, try func(map[string]any) error, show func(driveReview) (map[string]string, error)) error {
	add = maps.Clone(add)
	name, _ := add["username"].(string)
	name = strings.TrimSpace(name)
	if _, has := add["credit_key"]; has || add["device_id"] != nil {
		pw, _ := add["password"].(string)
		if id, _ := add["device_id"].(string); id == "" {
			// The driver's own choice, kept when the name changes below: a
			// confirmation is for one device.
			sum := md5.Sum([]byte(name + pw))
			add["device_id"] = hex.EncodeToString(sum[:])
		}
	}
	err := try(add)
	for round := 0; round < 3; round++ {
		r, asked := reviewOf(err)
		if !asked {
			// After the text message 迅雷 wants the number with its country.
			if err != nil && round > 0 && phoneCN.MatchString(name) && !errors.Is(err, drives.ErrSignIn) {
				name = "+86" + name
				add["username"] = name
				err = try(add)
				continue
			}
			return err
		}
		got, serr := show(r)
		if serr != nil {
			return serr
		}
		for k, v := range got {
			add[k] = v
		}
		err = try(add)
	}
	return err
}

func reviewError(err error) error {
	if errors.Is(err, errReviewClosed) {
		return &vfs.UserError{Message: i18n.T("drive.err.review")}
	}
	if _, asked := reviewOf(err); asked {
		return &vfs.UserError{Message: i18n.T("drive.err.reviewAgain")}
	}
	return err
}
