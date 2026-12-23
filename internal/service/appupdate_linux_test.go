//go:build linux

package service

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo"
)

// A new version is announced with its release page. Nothing is downloaded,
// by an automatic check with 自动下载更新 on either.
func TestUpdateIsOnlyAnnounced(t *testing.T) {
	var hits atomic.Int32
	mux := http.NewServeMux()
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	mux.HandleFunc("/latest", func(w http.ResponseWriter, _ *http.Request) {
		fmt.Fprintf(w, `{"tag_name":"v9.0.0","body":"notes","html_url":"%s/page","assets":[{"name":"MyPlayerGO-9.0.0-linux-x64.AppImage","browser_download_url":"%s/pkg","size":3},{"name":"MyPlayerGO-9.0.0-windows-x64-setup.exe","browser_download_url":"%s/pkg","size":3}]}`, srv.URL, srv.URL, srv.URL)
	})
	mux.HandleFunc("/pkg", func(http.ResponseWriter, *http.Request) { hits.Add(1) })
	t.Setenv("MPG_UPDATE_FEED", srv.URL+"/latest")
	old := buildinfo.Version
	buildinfo.Version = "0.0.3"
	t.Cleanup(func() { buildinfo.Version = old })

	u := &updater{api: newTestAPI(t), hc: srv.Client(), dir: t.TempDir()}
	for _, manual := range []bool{true, false} {
		u.st = UpdateState{Phase: "idle", Current: buildinfo.Version}
		if st := u.check(manual); st.Phase != "available" || st.Version != "9.0.0" || st.Installable || st.PageURL != srv.URL+"/page" {
			t.Fatalf("manual %v: %+v", manual, st)
		}
		time.Sleep(200 * time.Millisecond)
		if n := hits.Load(); n != 0 || u.phaseNow() != "available" {
			t.Fatalf("manual %v: %d downloads, phase %s", manual, n, u.phaseNow())
		}
	}
}
