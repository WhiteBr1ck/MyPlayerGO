package service

import (
	"context"
	"errors"
	"strings"
	"sync"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/drives"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/proxy"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
)

var usedProxy struct {
	sync.Mutex
	set       bool
	mode, url string
}

// useSettings puts in place what packages outside the store go by: the
// language and the proxy.
func useSettings(s store.SoftwareSettings) {
	i18n.SetLang(s.Language)
	u := &usedProxy
	u.Lock()
	changed := !u.set || u.mode != s.ProxyMode || u.url != s.ProxyURL
	again := changed && u.set
	u.set, u.mode, u.url = true, s.ProxyMode, s.ProxyURL
	u.Unlock()
	if !changed {
		return
	}
	proxy.Set(s.ProxyMode, s.ProxyURL)
	if m := drives.Default.Load(); m != nil && again {
		go m.Stop() // it was told its proxy at its start; the next request starts it anew
	}
}

// ProxySet keeps the setting 网络代理: "" (the system's), "off" or "custom"
// with an address. A custom one must answer; else nothing is kept and the
// text says why.
func (a *AppAPI) ProxySet(mode, address string) (string, error) {
	address = strings.TrimSpace(address)
	if mode == proxy.Custom {
		switch err := proxy.Check(context.Background(), address); {
		case errors.Is(err, proxy.ErrAddress):
			return i18n.T("svc.err.proxyAddress"), nil
		case err != nil:
			return i18n.T("svc.err.proxyDead"), nil
		}
	} else if mode != proxy.Off {
		mode = proxy.System
	}
	var s store.SoftwareSettings
	err := a.store.Update(func(st *store.State) {
		st.Settings.ProxyMode = mode
		if mode == proxy.Custom {
			st.Settings.ProxyURL = address
		}
		s = st.Settings
	})
	useSettings(s)
	a.settingsChanged("")
	return "", err
}
