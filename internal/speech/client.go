package speech

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"math"
	"os"
	"os/exec"
	"sync"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/sysproc"
)

// WorkerFlag starts the program as the worker.
const WorkerFlag = "--speech-worker"

const (
	frameSound = 0 // samples
	frameStart = 1 // a new place in the film: its time
	frameEnd   = 2 // the sound ends here
)

// Words is one stretch of speech: its tokens (a leading space or ▁ begins a
// word) and when each is said, in seconds from Start.
type Words struct {
	Start  float64   `json:"start"`
	End    float64   `json:"end"`
	Lang   string    `json:"lang,omitempty"`
	Event  string    `json:"event,omitempty"`
	Tokens []string  `json:"tokens"`
	At     []float64 `json:"at"`
}

// Message is what the worker says.
type Message struct {
	Ready bool `json:"ready,omitempty"`
	// Run is what At was given: which stretch of sound this is about.
	Run   int    `json:"run,omitempty"`
	Error string `json:"error,omitempty"`
	Words *Words `json:"words,omitempty"`
	// Heard is the time up to which everything said has been written down;
	// Ended: that is the end of the sound given.
	Heard float64 `json:"heard,omitempty"`
	Ended bool    `json:"ended,omitempty"`
}

// Client is a running worker. It ends with the player.
type Client struct {
	cmd  *exec.Cmd
	in   io.WriteCloser
	mu   sync.Mutex
	once sync.Once
}

// Start runs the worker; heard gets its messages, one after the other, and
// a last one with an Error when it ends without being closed.
func Start(dir, lang string, heard func(Message)) (*Client, error) {
	exe, err := os.Executable()
	if err != nil {
		return nil, err
	}
	cmd := exec.Command(exe, WorkerFlag, dir, lang)
	sysproc.Background(cmd, true, sysproc.BelowNormalPriority)
	cmd = sysproc.Tied(cmd)
	in, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := sysproc.StartTied(cmd); err != nil {
		return nil, err
	}
	c := &Client{cmd: cmd, in: in}
	go func() {
		sc := bufio.NewScanner(out)
		sc.Buffer(nil, 1<<20)
		failed := false
		for sc.Scan() {
			var m Message
			if json.Unmarshal(sc.Bytes(), &m) == nil {
				failed = failed || m.Error != ""
				heard(m)
			}
		}
		err := cmd.Wait()
		c.mu.Lock()
		closed := c.in == nil
		c.mu.Unlock()
		if !closed && !failed {
			if err == nil {
				err = errors.New("the engine ended")
			}
			heard(Message{Error: err.Error()})
		}
	}()
	return c, nil
}

func (c *Client) frame(kind byte, body []byte) error {
	c.mu.Lock()
	in := c.in
	c.mu.Unlock()
	if in == nil {
		return os.ErrClosed
	}
	head := binary.LittleEndian.AppendUint32([]byte{kind}, uint32(len(body)))
	_, err := in.Write(append(head, body...))
	return err
}

// At says the sound that follows begins at t seconds of the film. What is
// said about it carries run.
func (c *Client) At(t float64, run int) error {
	return c.frame(frameStart, binary.LittleEndian.AppendUint64(binary.LittleEndian.AppendUint64(nil, math.Float64bits(t)), uint64(run)))
}

// Sound gives samples. It waits while the worker has enough to do.
func (c *Client) Sound(pcm []byte) error { return c.frame(frameSound, pcm) }

// End: no more sound follows from this place.
func (c *Client) End() error { return c.frame(frameEnd, nil) }

// Close ends the worker.
func (c *Client) Close() {
	c.once.Do(func() {
		c.mu.Lock()
		in := c.in
		c.in = nil
		c.mu.Unlock()
		_ = in.Close()
		sysproc.KillTied(c.cmd)
	})
}
