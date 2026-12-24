package main

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"

	"github.com/pkg/sftp"
	"golang.org/x/crypto/ssh"
)

// serveSFTP serves root as /media, to the password and to the keys in
// keys/ (made by lab.sh). The host key stays the same between runs.
func serveSFTP(g *gate, root *os.Root, keys string) error {
	b, err := os.ReadFile(filepath.Join(keys, "sftp_host_key"))
	if err != nil {
		return err
	}
	hostKey, err := ssh.ParsePrivateKey(b)
	if err != nil {
		return err
	}
	allowed := map[string]bool{}
	pubs, _ := filepath.Glob(filepath.Join(keys, "sftp_user*.pub"))
	for _, p := range pubs {
		b, err := os.ReadFile(p)
		if err != nil {
			return err
		}
		k, _, _, _, err := ssh.ParseAuthorizedKey(b)
		if err != nil {
			return fmt.Errorf("%s: %w", p, err)
		}
		allowed[string(k.Marshal())] = true
	}
	denied := errors.New("denied")
	cfg := &ssh.ServerConfig{
		PasswordCallback: func(m ssh.ConnMetadata, p []byte) (*ssh.Permissions, error) {
			if m.User() == user && string(p) == pass {
				return nil, nil
			}
			return nil, denied
		},
		PublicKeyCallback: func(m ssh.ConnMetadata, k ssh.PublicKey) (*ssh.Permissions, error) {
			if m.User() == user && allowed[string(k.Marshal())] {
				return nil, nil
			}
			return nil, denied
		},
	}
	cfg.AddHostKey(hostKey)
	log.Printf("sftp host key %s, %d user keys", ssh.FingerprintSHA256(hostKey.PublicKey()), len(allowed))
	h := sftpFS{root}
	go func() {
		for {
			c, _ := g.Accept()
			go serveSSH(c, cfg, sftp.Handlers{FileGet: h, FilePut: h, FileCmd: h, FileList: h})
		}
	}()
	return nil
}

func serveSSH(c net.Conn, cfg *ssh.ServerConfig, h sftp.Handlers) {
	defer c.Close()
	_, chans, reqs, err := ssh.NewServerConn(c, cfg)
	if err != nil {
		return
	}
	go ssh.DiscardRequests(reqs)
	for nc := range chans {
		if nc.ChannelType() != "session" {
			_ = nc.Reject(ssh.UnknownChannelType, "no")
			continue
		}
		ch, in, err := nc.Accept()
		if err != nil {
			continue
		}
		go func() {
			for req := range in {
				ok := req.Type == "subsystem" && len(req.Payload) >= 4 && string(req.Payload[4:]) == "sftp"
				_ = req.Reply(ok, nil)
				if ok {
					go func() {
						srv := sftp.NewRequestServer(ch, h)
						_ = srv.Serve()
						_ = srv.Close()
					}()
				}
			}
		}()
	}
}

// sftpFS is a folder as /media; / holds nothing else.
type sftpFS struct{ root *os.Root }

const sftpTop = "media"

func (s sftpFS) at(p string) (string, error) {
	p = strings.TrimPrefix(path.Clean("/"+p), "/")
	if p == sftpTop {
		return ".", nil
	}
	if rel, ok := strings.CutPrefix(p, sftpTop+"/"); ok {
		return rel, nil
	}
	return "", os.ErrNotExist
}

func (s sftpFS) Fileread(r *sftp.Request) (io.ReaderAt, error) {
	p, err := s.at(r.Filepath)
	if err != nil {
		return nil, err
	}
	return s.root.Open(p)
}

func (s sftpFS) Filewrite(r *sftp.Request) (io.WriterAt, error) {
	p, err := s.at(r.Filepath)
	if err != nil {
		return nil, err
	}
	flags := os.O_WRONLY
	f := r.Pflags()
	if f.Creat {
		flags |= os.O_CREATE
	}
	if f.Trunc {
		flags |= os.O_TRUNC
	}
	if f.Excl {
		flags |= os.O_EXCL
	}
	return s.root.OpenFile(p, flags, 0o644)
}

func (s sftpFS) Filecmd(r *sftp.Request) error {
	p, err := s.at(r.Filepath)
	if err != nil {
		return err
	}
	switch r.Method {
	case "Setstat":
		if r.AttrFlags().Size {
			f, err := s.root.OpenFile(p, os.O_WRONLY, 0)
			if err != nil {
				return err
			}
			defer f.Close()
			return f.Truncate(int64(r.Attributes().Size))
		}
		return nil
	case "Rename", "PosixRename":
		to, err := s.at(r.Target)
		if err != nil {
			return err
		}
		if _, err := s.root.Stat(to); err == nil && r.Method == "Rename" {
			return os.ErrExist
		}
		return s.root.Rename(p, to)
	case "Rmdir", "Remove":
		return s.root.Remove(p)
	case "Mkdir":
		return s.root.Mkdir(p, 0o755)
	}
	return sftp.ErrSSHFxOpUnsupported
}

type infoList []fs.FileInfo

func (l infoList) ListAt(out []fs.FileInfo, off int64) (int, error) {
	if off >= int64(len(l)) {
		return 0, io.EOF
	}
	n := copy(out, l[off:])
	if n < len(out) {
		return n, io.EOF
	}
	return n, nil
}

type topInfo struct {
	fs.FileInfo
	name string
}

func (t topInfo) Name() string { return t.name }

func (s sftpFS) Filelist(r *sftp.Request) (sftp.ListerAt, error) {
	if path.Clean("/"+r.Filepath) == "/" {
		fi, err := s.root.Stat(".")
		if err != nil {
			return nil, err
		}
		if r.Method == "List" {
			return infoList{topInfo{fi, sftpTop}}, nil
		}
		return infoList{topInfo{fi, "/"}}, nil
	}
	p, err := s.at(r.Filepath)
	if err != nil {
		return nil, err
	}
	switch r.Method {
	case "List":
		return listDir(s.root, p)
	case "Stat", "Lstat":
		fi, err := s.root.Stat(p)
		if err != nil {
			return nil, err
		}
		return infoList{fi}, nil
	}
	return nil, sftp.ErrSSHFxOpUnsupported
}

func listDir(root *os.Root, p string) (infoList, error) {
	f, err := root.Open(p)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	l, err := f.Readdir(-1)
	if err != nil {
		return nil, err
	}
	return l, nil
}

var stamp = func(t time.Time) string { return t.UTC().Format("20060102150405") }
