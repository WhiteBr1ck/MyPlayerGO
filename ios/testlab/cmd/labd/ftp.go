package main

import (
	"bufio"
	"fmt"
	"io"
	"net"
	"os"
	"path"
	"strconv"
	"strings"
	"time"
)

// serveFTP is a small FTP server: MLSD, LIST, SIZE, MDTM, REST, RETR, STOR,
// DELE, RNFR/RNTO, MKD, RMD, passive only (EPSV, PASV), one account.
func serveFTP(g *gate, root *os.Root) error {
	go func() {
		for {
			c, _ := g.Accept()
			go (&ftpSession{g: g, root: root, c: c}).serve()
		}
	}()
	return nil
}

type ftpSession struct {
	g    *gate
	root *os.Root
	c    net.Conn
	data net.Listener
	cwd  string
}

func (s *ftpSession) reply(format string, a ...any) { _, _ = fmt.Fprintf(s.c, format+"\r\n", a...) }

// at is a command's path below root ("." for the root).
func (s *ftpSession) at(p string) string {
	if !strings.HasPrefix(p, "/") {
		p = s.cwd + "/" + p
	}
	if p = strings.TrimPrefix(path.Clean("/"+p), "/"); p == "" {
		return "."
	}
	return p
}

func (s *ftpSession) accept() net.Conn {
	if s.data == nil {
		return nil
	}
	_ = s.data.(*net.TCPListener).SetDeadline(time.Now().Add(10 * time.Second))
	dc, err := s.data.Accept()
	_ = s.data.Close()
	s.data = nil
	if err != nil {
		return nil
	}
	return s.g.wrap(dc)
}

func (s *ftpSession) serve() {
	defer s.c.Close()
	defer func() {
		if s.data != nil {
			_ = s.data.Close()
		}
	}()
	s.cwd = "/"
	r := bufio.NewReader(s.c)
	var (
		rest   int64
		name   string
		rnfr   string
		logged bool
	)
	s.reply("220 lab")
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return
		}
		cmd, arg, _ := strings.Cut(strings.TrimRight(line, "\r\n"), " ")
		cmd = strings.ToUpper(cmd)
		if !logged {
			switch cmd {
			case "USER", "PASS", "QUIT", "FEAT", "OPTS":
			default:
				s.reply("530 log in first")
				continue
			}
		}
		switch cmd {
		case "USER":
			name = arg
			s.reply("331 password please")
		case "PASS":
			if logged = name == user && arg == pass; logged {
				s.reply("230 logged in")
			} else {
				s.reply("530 login incorrect")
			}
		case "FEAT":
			s.reply("211-Features:\r\n MLST type*;size*;modify*;\r\n SIZE\r\n MDTM\r\n REST STREAM\r\n UTF8\r\n EPSV\r\n211 End")
		case "SYST":
			s.reply("215 UNIX Type: L8")
		case "TYPE", "OPTS", "NOOP", "MODE", "STRU":
			s.reply("200 ok")
		case "ABOR":
			s.reply("226 ok")
		case "PWD":
			s.reply("257 \"%s\"", s.cwd)
		case "CDUP":
			s.cwd = path.Dir(s.cwd)
			s.reply("250 ok")
		case "CWD":
			p := s.at(arg)
			if fi, err := s.root.Stat(p); err == nil && fi.IsDir() {
				s.cwd = path.Clean("/" + p)
				s.reply("250 ok")
			} else {
				s.reply("550 no such folder")
			}
		case "EPSV", "PASV":
			if s.data != nil {
				_ = s.data.Close()
			}
			ln, err := listenLoopback("127.0.0.1:0")
			if err != nil {
				s.data = nil
				s.reply("425 can't open")
				continue
			}
			s.data = ln
			port := ln.Addr().(*net.TCPAddr).Port
			if cmd == "EPSV" {
				s.reply("229 Entering Extended Passive Mode (|||%d|)", port)
			} else {
				s.reply("227 Entering Passive Mode (127,0,0,1,%d,%d)", port/256, port%256)
			}
		case "MLSD", "LIST", "NLST":
			if strings.HasPrefix(arg, "-") { // LIST -a
				_, arg, _ = strings.Cut(arg, " ")
			}
			l, err := listDir(s.root, s.at(arg))
			if err != nil {
				s.reply("550 not a folder")
				continue
			}
			s.reply("150 listing")
			dc := s.accept()
			if dc == nil {
				s.reply("425 no data connection")
				continue
			}
			w := bufio.NewWriter(dc)
			for _, fi := range l {
				kind, mode := "file", "-rw-r--r--"
				if fi.IsDir() {
					kind, mode = "dir", "drwxr-xr-x"
				}
				switch cmd {
				case "MLSD":
					fmt.Fprintf(w, "type=%s;size=%d;modify=%s; %s\r\n", kind, fi.Size(), stamp(fi.ModTime()), fi.Name())
				case "LIST":
					fmt.Fprintf(w, "%s 1 test test %d %s %s\r\n", mode, fi.Size(), fi.ModTime().Format("Jan _2  2006"), fi.Name())
				default:
					fmt.Fprintf(w, "%s\r\n", fi.Name())
				}
			}
			_ = w.Flush()
			_ = dc.Close()
			s.reply("226 done")
		case "MLST":
			fi, err := s.root.Stat(s.at(arg))
			if err != nil {
				s.reply("550 no such file")
				continue
			}
			kind := "file"
			if fi.IsDir() {
				kind = "dir"
			}
			s.reply("250-Listing\r\n type=%s;size=%d;modify=%s; %s\r\n250 End", kind, fi.Size(), stamp(fi.ModTime()), arg)
		case "SIZE", "MDTM":
			fi, err := s.root.Stat(s.at(arg))
			switch {
			case err != nil || fi.IsDir():
				s.reply("550 not a file")
			case cmd == "SIZE":
				s.reply("213 %d", fi.Size())
			default:
				s.reply("213 %s", stamp(fi.ModTime()))
			}
		case "REST":
			rest, _ = strconv.ParseInt(arg, 10, 64)
			s.reply("350 restarting at %d", rest)
		case "RETR":
			from := rest
			rest = 0
			f, err := s.root.Open(s.at(arg))
			if err != nil {
				s.reply("550 no such file")
				continue
			}
			s.reply("150 sending")
			dc := s.accept()
			if dc == nil {
				_ = f.Close()
				s.reply("425 no data connection")
				continue
			}
			_, _ = f.Seek(from, io.SeekStart)
			_, err = io.CopyBuffer(struct{ io.Writer }{dc}, struct{ io.Reader }{f}, make([]byte, 256<<10))
			_ = f.Close()
			_ = dc.Close()
			if err != nil {
				s.reply("426 transfer aborted")
			} else {
				s.reply("226 done")
			}
		case "STOR":
			f, err := s.root.Create(s.at(arg))
			if err != nil {
				s.reply("553 can't store here")
				continue
			}
			s.reply("150 receiving")
			dc := s.accept()
			if dc == nil {
				_ = f.Close()
				s.reply("425 no data connection")
				continue
			}
			_, err = io.Copy(f, dc)
			_ = f.Close()
			_ = dc.Close()
			if err != nil {
				s.reply("426 transfer aborted")
			} else {
				s.reply("226 stored")
			}
		case "DELE", "RMD":
			if err := s.root.Remove(s.at(arg)); err != nil {
				s.reply("550 can't delete")
			} else {
				s.reply("250 deleted")
			}
		case "MKD":
			if err := s.root.Mkdir(s.at(arg), 0o755); err != nil {
				s.reply("550 can't create folder")
			} else {
				s.reply("257 \"%s\" created", path.Clean("/"+s.at(arg)))
			}
		case "RNFR":
			rnfr = s.at(arg)
			if _, err := s.root.Stat(rnfr); err != nil {
				rnfr = ""
				s.reply("550 no such file")
			} else {
				s.reply("350 ready for RNTO")
			}
		case "RNTO":
			from, to := rnfr, s.at(arg)
			rnfr = ""
			if _, err := s.root.Stat(to); from == "" || err == nil || s.root.Rename(from, to) != nil {
				s.reply("550 can't rename")
			} else {
				s.reply("250 renamed")
			}
		case "QUIT":
			s.reply("221 bye")
			return
		default:
			s.reply("502 not implemented")
		}
	}
}
