package vfs

import (
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"reflect"
	"testing"
	"time"

	"github.com/hirochachacha/go-smb2"
)

type nullConn struct {
	net.Conn
	in []byte
}

func (c *nullConn) Write(p []byte) (int, error) { return len(p), nil }
func (c *nullConn) Close() error                { return nil }
func (c *nullConn) Read(p []byte) (int, error) {
	if len(c.in) == 0 {
		return 0, io.EOF
	}
	n := copy(p[:min(len(p), 7)], c.in) // in awkward pieces
	c.in = c.in[n:]
	return n, nil
}

func smbTestFrame(cmd uint16, id uint64, charge, credits int, status uint32, body int) []byte {
	b := make([]byte, 4+64+body)
	b[1], b[2], b[3] = byte((64+body)>>16), byte((64+body)>>8), byte(64+body)
	h := b[4:]
	copy(h, "\xfeSMB")
	binary.LittleEndian.PutUint16(h[6:], uint16(charge))
	binary.LittleEndian.PutUint32(h[8:], status)
	binary.LittleEndian.PutUint16(h[12:], cmd)
	binary.LittleEndian.PutUint16(h[14:], uint16(credits))
	binary.LittleEndian.PutUint64(h[24:], id)
	return b
}

type creditLab struct {
	*smbCredits
	t *testing.T
	c *nullConn
}

func newCreditLab(t *testing.T) *creditLab {
	c := &nullConn{}
	return &creditLab{newSMBCredits(c, smbBlindMax), t, c}
}

func (l *creditLab) send(cmd uint16, id uint64, charge int) {
	f := smbTestFrame(cmd, id, charge, charge, 0, 40)
	_, _ = l.Write(f[:4])
	_, _ = l.Write(f[4:])
}

func (l *creditLab) reply(cmd uint16, id uint64, granted int, status uint32) {
	l.c.in = smbTestFrame(cmd, id, 0, granted, status, 300)
	b := make([]byte, 64)
	for len(l.c.in) > 0 {
		if _, err := l.Read(b); err != nil {
			l.t.Fatal(err)
		}
	}
}

func (l *creditLab) want(have, spent int) {
	l.t.Helper()
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.have != have || l.spent != spent {
		l.t.Fatalf("have %d, spent %d; want %d, %d", l.have, l.spent, have, spent)
	}
}

func holdNow(s *smbCredits, n int) int {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Millisecond)
	defer cancel()
	got, err := s.hold(ctx, n)
	if err != nil {
		return -1
	}
	return got
}

// A server that lets a connection have 40 credits: signing in costs some, and
// what is held is never more than there is. go-smb2 counted 44 here.
func TestSMBCreditsCount(t *testing.T) {
	l := newCreditLab(t)
	l.send(0, 0, 1)
	l.want(0, 1)
	l.reply(0, 0, 1, 0)
	l.want(1, 0)
	l.send(1, 1, 1)
	l.reply(1, 1, 1, 0xc0000016)
	l.send(1, 2, 1)
	l.reply(1, 2, 40, 0)
	l.want(40, 0)

	if a, b := holdNow(l.smbCredits, 16), holdNow(l.smbCredits, 16); a != 16 || b != 16 {
		t.Fatalf("held %d, %d", a, b)
	}
	if n := holdNow(l.smbCredits, 16); n != -1 {
		t.Fatalf("a third read got %d of 8 credits: it would be a small one", n)
	}
	l.send(8, 3, 16)
	l.want(24, 16)
	// The credits may come back with a word that the answer takes a while.
	l.reply(8, 3, 16, smbPending)
	l.want(40, 16)
	if n := holdNow(l.smbCredits, 16); n != 16 {
		t.Fatalf("%d after the server gave new ones", n)
	}
	l.release(16, true)
	l.reply(8, 3, 0, 0)
	l.release(16, true)
	l.want(40, 0)
	l.release(16, true)
	if l.held != 0 {
		t.Fatalf("still held: %d", l.held)
	}
}

func TestSMBCreditsQueue(t *testing.T) {
	l := newCreditLab(t)
	l.have = 20
	if n := holdNow(l.smbCredits, 16); n != 16 {
		t.Fatal(n)
	}
	// In order: a small one doesn't pass the read before it.
	turn := make(chan int, 2)
	ask := func(n int) {
		got, _ := l.hold(context.Background(), n)
		turn <- got
	}
	go ask(16)
	time.Sleep(20 * time.Millisecond)
	go ask(1)
	time.Sleep(20 * time.Millisecond)
	if len(turn) != 0 {
		t.Fatal("passed the queue")
	}
	l.release(16, true)
	if n := <-turn + <-turn; n != 17 {
		t.Fatal(n)
	}
	l.release(17, true)

	// Never more than 5: a smaller request, alone.
	l.have = 5
	if n := holdNow(l.smbCredits, 16); n != 5 {
		t.Fatalf("%d of 5", n)
	}
	// One that gives up leaves nothing behind; the end of the connection
	// wakes the others.
	if n := holdNow(l.smbCredits, 16); n != -1 || len(l.queue) != 0 {
		t.Fatalf("%d, %d waiting", n, len(l.queue))
	}
	err := make(chan error, 1)
	go func() { _, e := l.hold(context.Background(), 16); err <- e }()
	time.Sleep(20 * time.Millisecond)
	_ = l.Close()
	if e := <-err; !errors.Is(e, net.ErrClosed) {
		t.Fatal(e)
	}
}

// Encrypted: the headers can't be read, so what was given last holds, and
// grows slowly up to what the server is known to stand.
func TestSMBCreditsBlind(t *testing.T) {
	l := newCreditLab(t)
	l.have, l.limit = 32, 34
	f := smbTestFrame(8, 9, 16, 16, 0, 40)
	copy(f[4:], "\xfdSMB")
	_, _ = l.Write(f)
	l.want(32, 0)
	for range 5 {
		n := holdNow(l.smbCredits, 16)
		l.release(n, true)
	}
	if r := l.room(); r != 34 {
		t.Fatalf("room %d", r)
	}
	_ = holdNow(l.smbCredits, 16)
	_ = holdNow(l.smbCredits, 16)
	l.lost("k")
	if n := blindLimit("k"); n != smbBlindMax {
		t.Fatalf("one loss, which any network has, left %d", n)
	}
	l.lost("k") // the previews' file on the same connection
	if n := blindLimit("k"); n != smbBlindMax {
		t.Fatalf("one loss told twice left %d", n)
	}
	l.mourned = false // the next connection goes the same way
	l.lost("k")
	if n := blindLimit("k"); n != 16 {
		t.Fatalf("the next session starts with %d", n)
	}
}

// A server that requires signing: its word that an answer takes a while may
// come unsigned, an answer may not.
func TestSMBCreditsSigning(t *testing.T) {
	l := newCreditLab(t)
	l.send(0, 0, 1)
	f := smbTestFrame(0, 0, 0, 1, 0, 300)
	f[4+64+2] = 3
	l.c.in = f
	b := make([]byte, 64)
	for len(l.c.in) > 0 {
		_, _ = l.Read(b)
	}
	if !l.signs {
		t.Fatal("not noticed")
	}
	l.reply(1, 1, 30, 0xc0000016)
	l.send(8, 2, 16)
	l.reply(8, 2, 16, smbPending)
	defer func() {
		// Signed in as a guest there are no signatures.
		g := newCreditLab(t)
		g.c.in = f
		for len(g.c.in) > 0 {
			_, _ = g.Read(b)
		}
		setup := smbTestFrame(1, 1, 0, 30, 0, 40)
		setup[4+64+2] = smbGuest
		g.c.in = setup
		for len(g.c.in) > 0 {
			_, _ = g.Read(b)
		}
		g.reply(3, 2, 1, 0) // fails when the connection is closed
		if g.signs || g.forged {
			t.Fatal("a guest's answers were taken for forged")
		}
	}()
	l.c.in = smbTestFrame(8, 2, 0, 0, 0, 300)
	var err error
	for len(l.c.in) > 0 && err == nil {
		_, err = l.Read(b)
	}
	if !errors.Is(err, errUnsigned) || !isTransportErr(err) {
		t.Fatalf("an unsigned answer passed: %v", err)
	}
}

// takeInterim reaches into go-smb2: this fails when a new version of it has
// the switch elsewhere, or no longer needs it.
func TestSMBTakeInterimField(t *testing.T) {
	typ := reflect.TypeOf(smb2.Session{})
	for _, name := range []string{"s", "conn"} {
		f, ok := typ.FieldByName(name)
		if !ok || f.Type.Kind() != reflect.Pointer {
			t.Fatalf("no field %s", name)
		}
		typ = f.Type.Elem()
	}
	if f, ok := typ.FieldByName("requireSigning"); !ok || f.Type.Kind() != reflect.Bool {
		t.Fatal("no requireSigning")
	}
}
