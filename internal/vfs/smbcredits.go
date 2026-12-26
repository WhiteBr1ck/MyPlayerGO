package vfs

import (
	"context"
	"encoding/binary"
	"errors"
	"net"
	"reflect"
	"sync"
	"time"
	"unsafe"

	"github.com/hirochachacha/go-smb2"
)

// SMB2 credits: a server lets a connection have so many, a request costs one
// for each 64 KB it is about, and a client that spends more than it was given
// is cut off. go-smb2's own count runs ahead of the server's: signing in,
// mounting and closing files cost credits it never takes off, and a request
// that fails gives its credits back twice. As long as the server is generous
// that goes unseen. One that allows a connection only about a hundred cut it
// off several times a second while a film was read ahead: 2 MB/s from a
// server that gives 120. And with too few credits left go-smb2 makes the read
// smaller, down to 64 KB all over the file, a seek each on a hard disk.
//
// So the credits are counted here, from the headers that pass, and whoever
// wants to send something waits until there are credits for all of it, in
// order (hold).

const (
	smbCredit = 64 << 10 // what one credit pays for
	// smbMaxBalance is what go-smb2 may ask for: 16 reads of 1 MB, twice.
	smbMaxBalance = 512
	// An encrypted session hides its headers: this many are used at most.
	smbBlindMax = 128
)

type smbCredits struct {
	net.Conn

	mu     sync.Mutex
	have   int // given and not spent
	spent  int // of requests without their last reply
	held   int // promised to holders
	blind  bool
	limit  int // blind: what the server is known to stand
	gone   bool
	queue  []*creditWait
	charge map[uint64]int

	out, in smbFrames

	// From the server's answer to the first request.
	readSize int
	signs    bool // it wants everything signed
	forged   bool // an answer wasn't
	mourned  bool // lost was told: two files on it are one loss
}

type creditWait struct {
	n    int
	got  int
	done chan struct{}
}

func newSMBCredits(c net.Conn, limit int) *smbCredits {
	s := &smbCredits{Conn: c, have: 1, limit: limit, charge: map[uint64]int{}, readSize: smbCredit}
	s.out.seen, s.in.seen = s.sent, s.received
	return s
}

func (s *smbCredits) Write(p []byte) (int, error) {
	s.mu.Lock()
	s.out.feed(p) // before the reply can come
	s.mu.Unlock()
	n, err := s.Conn.Write(p)
	if err != nil {
		s.end()
	}
	return n, err
}

func (s *smbCredits) Read(p []byte) (int, error) {
	n, err := s.Conn.Read(p)
	s.mu.Lock()
	s.in.feed(p[:max(n, 0)])
	s.wake()
	forged := s.forged
	s.mu.Unlock()
	if forged {
		_ = s.Close()
		return 0, errUnsigned
	}
	if err != nil {
		s.end()
	}
	return n, err
}

func (s *smbCredits) Close() error {
	s.end()
	return s.Conn.Close()
}

func (s *smbCredits) end() {
	s.mu.Lock()
	s.gone = true
	s.wake()
	s.mu.Unlock()
}

// smbFrames follows one direction of the connection and shows the start of
// every message.
type smbFrames struct {
	pre  [4]byte
	npre int
	left int // of the message
	head [104]byte
	n    int
	seen func(head []byte)
}

func (f *smbFrames) feed(p []byte) {
	for len(p) > 0 {
		if f.npre < 4 {
			c := copy(f.pre[f.npre:], p)
			f.npre += c
			p = p[c:]
			if f.npre == 4 {
				f.left, f.n = int(f.pre[1])<<16|int(f.pre[2])<<8|int(f.pre[3]), 0
				if f.left == 0 {
					f.npre = 0
				}
			}
			continue
		}
		c := min(len(p), f.left)
		if f.n < len(f.head) {
			f.n += copy(f.head[f.n:], p[:c])
		}
		f.left -= c
		p = p[c:]
		if f.left == 0 {
			f.npre = 0
			f.seen(f.head[:f.n])
		}
	}
}

const (
	smbNegotiate = 0
	smbSetup     = 1
	smbCancel    = 12
	smbPending   = 0x103
	smbSigned    = 8
	smbGuest     = 1 // of a session
	smbNull      = 2
)

var errUnsigned = errors.New("smb: connection closed: the server requires signing and sent an unsigned answer")

func smbHeader(h []byte) bool { return len(h) >= 64 && string(h[:4]) == "\xfeSMB" }

// sent: a request goes out. mu held, as in received.
func (s *smbCredits) sent(h []byte) {
	if !smbHeader(h) {
		s.blind = true
		return
	}
	if binary.LittleEndian.Uint16(h[12:]) == smbCancel {
		return
	}
	n := max(1, int(binary.LittleEndian.Uint16(h[6:])))
	s.charge[binary.LittleEndian.Uint64(h[24:])] = n
	s.have -= n
	s.spent += n
}

func (s *smbCredits) received(h []byte) {
	if !smbHeader(h) {
		s.blind = true
		return
	}
	s.have += int(binary.LittleEndian.Uint16(h[14:]))
	cmd := binary.LittleEndian.Uint16(h[12:])
	if binary.LittleEndian.Uint32(h[8:]) != smbPending {
		id := binary.LittleEndian.Uint64(h[24:])
		if s.signs && cmd > smbSetup && id != 1<<64-1 && binary.LittleEndian.Uint32(h[16:])&smbSigned == 0 {
			s.forged = true
		}
		s.spent -= s.charge[id]
		delete(s.charge, id)
	}
	// A guest has no key: nothing can be signed, and go-smb2 knows it too.
	if cmd == smbSetup && binary.LittleEndian.Uint32(h[8:]) == 0 && len(h) >= 68 && binary.LittleEndian.Uint16(h[64+2:])&(smbGuest|smbNull) != 0 {
		s.signs = false
	}
	if cmd == smbNegotiate && len(h) >= 100 {
		s.signs = binary.LittleEndian.Uint16(h[64+2:])&2 != 0
		// Reads of more than 64 KB need SMB 2.1 and the server's consent.
		if size := binary.LittleEndian.Uint32(h[64+32:]); binary.LittleEndian.Uint32(h[64+24:])&4 != 0 && size > smbCredit {
			s.readSize = int(min(size, chunkSize))
		}
	}
}

// room is how many credits nobody has spoken for. mu held.
func (s *smbCredits) room() int {
	all := min(s.have+s.spent, smbMaxBalance) // go-smb2 takes no more
	if s.blind {
		all = min(all, s.limit)
	}
	return all - s.held
}

func (s *smbCredits) wake() {
	for len(s.queue) > 0 {
		w := s.queue[0]
		n := w.n
		if !s.gone {
			if r := s.room(); r < n {
				if s.held > 0 {
					return
				}
				n = max(1, r) // it never has more: a smaller request, alone
			}
		}
		s.held += n
		w.got = n
		s.queue = s.queue[1:]
		close(w.done)
	}
}

// hold waits for n credits and returns how many there are: fewer only when
// the server gives no more. Requests that cost no more than that may be sent,
// one after the other, until release.
func (s *smbCredits) hold(ctx context.Context, n int) (got int, err error) {
	w := &creditWait{n: n, done: make(chan struct{})}
	s.mu.Lock()
	s.queue = append(s.queue, w)
	s.wake()
	s.mu.Unlock()
	select {
	case <-w.done:
	case <-ctx.Done():
		s.mu.Lock()
		for i, q := range s.queue {
			if q == w {
				s.queue = append(s.queue[:i], s.queue[i+1:]...)
				s.wake()
				s.mu.Unlock()
				return 0, ctx.Err()
			}
		}
		s.mu.Unlock()
		s.release(w.got, false)
		return 0, ctx.Err()
	}
	s.mu.Lock()
	gone := s.gone
	s.mu.Unlock()
	if gone {
		s.release(w.got, false)
		return 0, net.ErrClosed
	}
	return w.got, nil
}

// release ends a hold; ok says its requests were answered.
func (s *smbCredits) release(n int, ok bool) {
	s.mu.Lock()
	s.held -= n
	if s.blind && ok && s.have+s.spent < s.limit {
		s.have++ // what the replies grant isn't seen: a little more each time
	}
	s.wake()
	s.mu.Unlock()
}

// takeInterim lets sess take a server's word that an answer will take a while
// (STATUS_PENDING) without a signature, as [MS-SMB2] 3.2.5.1.3 has it. Where
// signing is required go-smb2 v1.1.0 takes such a word for a forgery and
// fails the request: every read a disk was slow about failed, waited and
// opened the file anew. Its check of the signatures there are stays, and
// that every real answer has one is seen to by received. The switch is a
// private field; without it all is as before.
func takeInterim(sess *smb2.Session) (done bool) {
	defer func() { _ = recover() }()
	f := reflect.ValueOf(sess).Elem().FieldByName("s").Elem().FieldByName("conn").Elem().FieldByName("requireSigning")
	if f.Kind() != reflect.Bool {
		return false
	}
	*(*bool)(unsafe.Pointer(f.UnsafeAddr())) = false
	return true
}

// blindLimits remembers, for servers with encrypted sessions, how many
// credits at a time ended one, and when one was lost last.
var blindLimits = struct {
	sync.Mutex
	m    map[string]int
	lost map[string]time.Time
}{m: map[string]int{}, lost: map[string]time.Time{}}

// smbLossGap: a server that is asked too much ends session after session. One
// alone is the network's doing (a phone changing it, a NAS going to sleep).
const smbLossGap = 20 * time.Second

func blindLimit(key string) int {
	blindLimits.Lock()
	defer blindLimits.Unlock()
	if n := blindLimits.m[key]; n > 0 {
		return n
	}
	return smbBlindMax
}

// lost notes that the session ended while it was in use.
func (s *smbCredits) lost(key string) {
	s.mu.Lock()
	n, blind, again := s.held-chunkSize/smbCredit, s.blind, s.mourned
	s.mourned = true
	s.mu.Unlock()
	if !blind || again {
		return
	}
	blindLimits.Lock()
	defer blindLimits.Unlock()
	last := blindLimits.lost[key]
	blindLimits.lost[key] = time.Now()
	if time.Since(last) > smbLossGap {
		return
	}
	if old := blindLimits.m[key]; old == 0 || n < old {
		blindLimits.m[key] = max(n, chunkSize/smbCredit)
	}
}
