//go:build !ios

package speech

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"os"
	"path/filepath"
	"strings"
	"unsafe"

	"github.com/ebitengine/purego"
)

// The worker process: sound comes in on standard input (client.go frames
// it), what was said goes out on standard output, a JSON object a line.

type voiceConfig struct {
	model                            *byte
	threshold, minSilence, minSpeech float32
	window                           int32
	maxSpeech                        float32
	_                                int32
	rate, threads                    int32
	provider                         *byte
	debug                            int32
	_                                int32
	_                                [128]byte // the other detector, unused
}

// recognizerConfig is SherpaOnnxOfflineRecognizerConfig of sherpa-onnx 2.0
// as far as SenseVoice's part; everything after it stays zero, which is
// each field's default.
type recognizerConfig struct {
	rate, dim    int32
	transducer   [3]*byte
	paraformer   *byte
	nemo         *byte
	whisper      [4]*byte
	whisperInts  [4]int32
	tdnn         *byte
	tokens       *byte
	threads      int32
	debug        int32
	provider     *byte
	modelType    *byte
	modelingUnit *byte
	bpeVocab     *byte
	telespeech   *byte
	senseModel   *byte
	senseLang    *byte
	senseITN     int32
	_            int32
	_            [4096]byte
}

type speechSegment struct {
	start   int64
	samples *float32
	n       int32
}

type recognizerResult struct {
	text       *byte
	timestamps *float32
	count      int32
	_          int32
	tokens     *byte
	tokensArr  **byte
	json       *byte
	lang       *byte
	emotion    *byte
	event      *byte
}

type engine struct {
	createRecognizer func(*recognizerConfig) uintptr
	createStream     func(uintptr) uintptr
	acceptStream     func(uintptr, int32, *float32, int32)
	decode           func(uintptr, uintptr)
	result           func(uintptr) *recognizerResult
	destroyResult    func(*recognizerResult)
	destroyStream    func(uintptr)
	setConfig        func(uintptr, *recognizerConfig)
	createVoice      func(*voiceConfig, float32) uintptr
	accept           func(uintptr, *float32, int32)
	empty            func(uintptr) int32
	detected         func(uintptr) int32
	front            func(uintptr) *speechSegment
	destroySegment   func(*speechSegment)
	pop              func(uintptr)
	reset            func(uintptr)
	flush            func(uintptr)

	recognizer, voice uintptr
	lang              string         // what the engine is told
	heard             map[string]int // how often each language was
	fixed             bool           // the user said which
	config            *recognizerConfig
	keep              []any
}

func cString(s string) *byte { return unsafe.SliceData(append([]byte(s), 0)) }

func goString(p *byte) string {
	if p == nil {
		return ""
	}
	n := 0
	for *(*byte)(unsafe.Add(unsafe.Pointer(p), n)) != 0 {
		n++
	}
	return string(unsafe.Slice(p, n))
}

func openEngine(dir, lang string) (e *engine, err error) {
	h, err := load(dir)
	if err != nil {
		return nil, err
	}
	e = &engine{}
	defer func() { // another version of the engine, without one of these
		if r := recover(); r != nil {
			e, err = nil, fmt.Errorf("%v", r)
		}
	}()
	for name, fn := range map[string]any{
		"SherpaOnnxCreateOfflineRecognizer":             &e.createRecognizer,
		"SherpaOnnxCreateOfflineStream":                 &e.createStream,
		"SherpaOnnxAcceptWaveformOffline":               &e.acceptStream,
		"SherpaOnnxDecodeOfflineStream":                 &e.decode,
		"SherpaOnnxGetOfflineStreamResult":              &e.result,
		"SherpaOnnxDestroyOfflineRecognizerResult":      &e.destroyResult,
		"SherpaOnnxDestroyOfflineStream":                &e.destroyStream,
		"SherpaOnnxOfflineRecognizerSetConfig":          &e.setConfig,
		"SherpaOnnxCreateVoiceActivityDetector":         &e.createVoice,
		"SherpaOnnxVoiceActivityDetectorAcceptWaveform": &e.accept,
		"SherpaOnnxVoiceActivityDetectorEmpty":          &e.empty,
		"SherpaOnnxVoiceActivityDetectorDetected":       &e.detected,
		"SherpaOnnxVoiceActivityDetectorFront":          &e.front,
		"SherpaOnnxDestroySpeechSegment":                &e.destroySegment,
		"SherpaOnnxVoiceActivityDetectorPop":            &e.pop,
		"SherpaOnnxVoiceActivityDetectorReset":          &e.reset,
		"SherpaOnnxVoiceActivityDetectorFlush":          &e.flush,
	} {
		purego.RegisterLibFunc(fn, h, name)
	}
	e.heard = map[string]int{}
	if e.fixed = lang != ""; !e.fixed {
		lang = "auto"
	}
	e.lang = lang
	rc := &recognizerConfig{rate: Rate, dim: 80, tokens: cString(filepath.Join(dir, tokensFile)), threads: 1, provider: cString("cpu"),
		senseModel: cString(filepath.Join(dir, modelFile)), senseLang: cString(lang), senseITN: 1}
	vc := &voiceConfig{model: cString(filepath.Join(dir, voiceFile)), threshold: 0.4, minSilence: 0.35, minSpeech: 0.25, window: window, maxSpeech: 15,
		rate: Rate, threads: 1, provider: cString("cpu")}
	e.config, e.keep = rc, []any{vc}
	if e.recognizer = e.createRecognizer(rc); e.recognizer == 0 {
		return nil, os.ErrInvalid
	}
	if e.voice = e.createVoice(vc, 60); e.voice == 0 {
		return nil, os.ErrInvalid
	}
	return e, nil
}

// window is how many samples the voice detector looks at at once.
const window = 512

const (
	padBefore = Rate * 3 / 10 // the detector hears a voice a little late
	padAfter  = Rate / 5
	keepSound = Rate * 40
)

// RunWorker is the process: args are the extension's folder and the
// language ("" to find out).
func RunWorker(args []string) int {
	if len(args) < 1 {
		return 2
	}
	lang := ""
	if len(args) > 1 {
		lang = args[1]
	}
	out := bufio.NewWriter(os.Stdout)
	enc := json.NewEncoder(out)
	run := 0
	say := func(m Message) bool { m.Run = run; return enc.Encode(m) == nil && out.Flush() == nil }
	e, err := openEngine(args[0], lang)
	if err != nil {
		say(Message{Error: err.Error()})
		return 1
	}
	if !say(Message{Ready: true}) {
		return 0
	}
	in := bufio.NewReaderSize(os.Stdin, 1<<18)
	var (
		base  float64   // the time of the stream's first sample
		total int64     // samples since then
		sound []float32 // the last of them, ending at total
		rest  []float32 // not yet a whole window
		told  int64
		tail  int64 // how far words were already written down
	)
	drain := func() bool {
		for e.empty(e.voice) == 0 {
			seg := e.front(e.voice)
			from, n := seg.start, int64(seg.n)
			e.destroySegment(seg)
			e.pop(e.voice)
			first := total - int64(len(sound))
			a, b := max(first, from-padBefore, tail), min(total, from+n+padAfter)
			tail = from + n
			if b-a < Rate/5 {
				continue
			}
			w := e.write(sound[a-first : b-first])
			w.Start, w.End = base+float64(a)/Rate, base+float64(b)/Rate
			if len(w.Tokens) > 0 && !say(Message{Words: w}) {
				return false
			}
		}
		return true
	}
	feed := func(s []float32) bool {
		rest = append(rest, s...)
		for len(rest) >= window {
			w := rest[:window]
			sound = append(sound, w...)
			total += window
			if len(sound) > keepSound*2 {
				sound = append(sound[:0], sound[len(sound)-keepSound:]...)
			}
			e.accept(e.voice, &w[0], window)
			rest = rest[window:]
			if !drain() {
				return false
			}
		}
		rest = append([]float32(nil), rest...)
		// Heard to the end so far, unless someone is speaking.
		if e.detected(e.voice) == 0 && total-told >= Rate {
			told = total
			return say(Message{Heard: base + float64(total)/Rate})
		}
		return true
	}
	head := make([]byte, 5)
	for {
		if _, err := io.ReadFull(in, head); err != nil {
			return 0
		}
		body := make([]byte, min(binary.LittleEndian.Uint32(head[1:]), 1<<22))
		if _, err := io.ReadFull(in, body); err != nil {
			return 0
		}
		ok := true
		switch head[0] {
		case frameSound:
			s := make([]float32, len(body)/2)
			for i := range s {
				s[i] = float32(int16(binary.LittleEndian.Uint16(body[i*2:]))) / 32768
			}
			ok = feed(s)
		case frameStart:
			e.reset(e.voice)
			base, total, told, tail = math.Float64frombits(binary.LittleEndian.Uint64(body)), 0, 0, 0
			sound, rest = sound[:0], nil
			run = int(binary.LittleEndian.Uint64(body[8:]))
		case frameEnd:
			// A little silence, so that the last window is whole.
			if ok = feed(make([]float32, window)); ok {
				e.flush(e.voice)
				ok = drain() && say(Message{Heard: base + float64(total)/Rate, Ended: true})
			}
		}
		if !ok {
			return 0
		}
	}
}

// write recognises one stretch of speech.
func (e *engine) write(s []float32) *Words {
	st := e.createStream(e.recognizer)
	defer e.destroyStream(st)
	e.acceptStream(st, Rate, &s[0], int32(len(s)))
	e.decode(e.recognizer, st)
	r := e.result(st)
	if r == nil {
		return &Words{}
	}
	defer e.destroyResult(r)
	w := &Words{Lang: strings.Trim(goString(r.lang), "<|>"), Event: strings.Trim(goString(r.event), "<|>")}
	if r.count > 0 && r.tokensArr != nil && r.timestamps != nil {
		toks, at := unsafe.Slice(r.tokensArr, r.count), unsafe.Slice(r.timestamps, r.count)
		for i, t := range toks {
			w.Tokens = append(w.Tokens, goString(t))
			w.At = append(w.At, math.Round(float64(at[i])*100)/100)
		}
	}
	e.settle(w)
	return w
}

// settle: a film is mostly in one language. Once that is clear, a short cry
// or a mumble is no longer taken for another one; a longer stretch may still
// turn it.
func (e *engine) settle(w *Words) {
	if e.fixed || w.Lang == "" || len(w.Tokens) < 5 {
		return
	}
	e.heard[w.Lang]++
	n, top := 0, ""
	for l, c := range e.heard {
		if n += c; top == "" || c > e.heard[top] {
			top = l
		}
	}
	lang := "auto"
	if n >= 5 && e.heard[top]*10 >= n*8 {
		lang = top
	}
	if lang != e.lang {
		e.lang = lang
		e.config.senseLang = cString(lang)
		e.setConfig(e.recognizer, e.config)
	}
}
