//go:build linux

package winx

import (
	"io"
	"log"
	"net"
	"os"
	"strings"

	"github.com/jezek/xgb"
)

func init() { xgb.Logger = log.New(io.Discard, "", 0) } // errors of windows that are gone

// DialX connects to the X server. As Xlib does, it also tries the socket
// without a file, all there is where /tmp/.X11-unix can't be written.
func DialX() (*xgb.Conn, error) {
	c, err := xgb.NewConn()
	if err == nil {
		return c, nil
	}
	n, local := strings.CutPrefix(os.Getenv("DISPLAY"), ":")
	if !local {
		return nil, err
	}
	n, _, _ = strings.Cut(n, ".")
	nc, aerr := net.Dial("unix", "@/tmp/.X11-unix/X"+n)
	if aerr != nil {
		return nil, err
	}
	if c, aerr = xgb.NewConnNet(nc); aerr != nil {
		nc.Close()
		return nil, aerr
	}
	return c, nil
}
