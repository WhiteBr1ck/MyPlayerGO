package service

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"math"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/speech"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subtrans"
)

// 实时生成字幕 (the ext-speech-subtitles extension): a second, silent reader
// of the film gives its sound to the speech worker, some minutes ahead of
// the picture; what it writes down is shown as a subtitle file that grows.
// It follows a jump to a place not listened to yet, and what is written is
// kept, so that nothing is listened to twice. With 字幕翻译 installed the
// lines can be translated as they come.

const (
	speechAhead  = 600.0 // seconds listened to in advance
	speechRefill = 300.0 // and when that much is left, it goes on
	speechModel  = "sensevoice-2024-07-17"
	speechPrefix = "mpgsay-" // the folder's name, as subTransPrefix; mpv.madeOf knows both
)

// SpeechState is what the player's panel shows.
type SpeechState struct {
	// Phase: "" (off), "starting", "running", "paused" (another subtitle is
	// on), "done" (all written down), "error".
	Phase string `json:"phase"`
	Error string `json:"error,omitempty"`
	// Until is how far the film is written down from where it is now.
	Until float64 `json:"until"`
	// Lang is what is spoken: the user's choice, "" to find out.
	Lang string `json:"lang"`
	// Translate: as 字幕翻译 is set, into Into, with the original as well
	// (Both). CanTranslate: that extension is there.
	Translate    bool   `json:"translate"`
	CanTranslate bool   `json:"canTranslate"`
	Into         string `json:"into"`
	Both         bool   `json:"both"`
	// Problem is why lines stay untranslated.
	Problem string `json:"problem,omitempty"`
}

var SpeechEvent = mygo.NewEvent[SpeechState]("myplayergo:speech")

// span is a stretch of the film, in seconds.
type span [2]float64

// speechNotes are what is written down of a film, as kept on disk.
type speechNotes struct {
	Spans []span        `json:"spans"`
	Lines []speech.Line `json:"lines"`
	// Tr are translations by engine and line.
	Tr  map[string]map[string]string `json:"tr,omitempty"`
	Dur float64                      `json:"dur"`
}

type speechRun struct {
	cancel    context.CancelFunc
	film      string
	audioID   int
	out, keep string
	title     string
	duration  float64

	mu    sync.Mutex
	notes speechNotes
	tr    map[string]string // translations by line
	dirty bool              // the file on screen lacks something
	aside bool              // another subtitle is on, or none
	saved time.Time
}

// need: see speechNotes.need.
func (r *speechRun) need(pos float64) (float64, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.notes.need(pos, r.duration)
}

var speeches = struct {
	sync.Mutex
	run *speechRun
	st  SpeechState
}{}

func (a *AppAPI) speechFill(st SpeechState) SpeechState {
	s := a.store.Snapshot()
	st.Lang, st.Translate = s.Settings.SpeechLang, s.Settings.SpeechTranslate
	st.CanTranslate = extOn(s.Extensions, extSubTrans) && a.extInstalled(extSubTrans)
	st.Into, st.Both = transLang(s.Settings).Code, s.Settings.SubTransBoth
	return st
}

// SpeechGet is the panel's state now.
func (a *AppAPI) SpeechGet() SpeechState {
	speeches.Lock()
	defer speeches.Unlock()
	return a.speechFill(speeches.st)
}

func (a *AppAPI) speechSet(r *speechRun, fn func(*SpeechState)) {
	speeches.Lock()
	if speeches.run != r {
		speeches.Unlock()
		return
	}
	was := speeches.st
	fn(&speeches.st)
	st, same := a.speechFill(speeches.st), was == speeches.st
	speeches.Unlock()
	if !same {
		a.emitSpeech(st)
	}
}

func (a *AppAPI) emitSpeech(st SpeechState) {
	for _, w := range a.extWindows() {
		_ = SpeechEvent.Emit(w, st)
	}
}

// SpeechOptions changes what is spoken and the language it is translated
// into ("": it isn't), with the original as well or not; a run that is on
// goes on with them. Language and original are 字幕翻译's own settings.
func (a *AppAPI) SpeechOptions(lang, into string, both bool) (SpeechState, error) {
	if !slices.Contains(speech.Languages, lang) {
		lang = ""
	}
	if err := a.store.Update(func(st *store.State) {
		st.Settings.SpeechLang, st.Settings.SpeechTranslate = lang, into != ""
		if into != "" {
			st.Settings.SubTransLang, st.Settings.SubTransBoth = subtrans.LanguageOf(into).Code, both
		}
	}); err != nil {
		return a.SpeechGet(), err
	}
	speeches.Lock()
	on := speeches.run != nil && speeches.st.Phase != "error"
	speeches.Unlock()
	if on {
		return a.SpeechStart()
	}
	return a.SpeechGet(), nil
}

// SpeechStop ends it; the lines written so far stay selectable.
func (a *AppAPI) SpeechStop() SpeechState {
	speeches.Lock()
	if speeches.run != nil {
		speeches.run.cancel()
	}
	speeches.run, speeches.st = nil, SpeechState{}
	speeches.Unlock()
	st := a.SpeechGet()
	a.emitSpeech(st)
	return st
}

// speechObserve ends a run when another file or sound track plays.
func (a *AppAPI) speechObserve(s mpv.LiveSnapshot) {
	speeches.Lock()
	r := speeches.run
	speeches.Unlock()
	if r != nil && (!s.Running || s.Path != "" && s.Path != r.film || !s.Loading && s.AudioID > 0 && s.AudioID != r.audioID) {
		go a.SpeechStop()
	}
}

// SpeechStart writes down what is said in the film playing.
func (a *AppAPI) SpeechStart() (SpeechState, error) {
	fail := func(key string) (SpeechState, error) { return a.SpeechGet(), i18n.Error(key) }
	st := a.store.Snapshot()
	if !extOn(st.Extensions, speech.ID) || !a.extInstalled(speech.ID) {
		return fail("speech.ext")
	}
	snap, req := withAudio(a.mpv.Snapshot()), a.mpv.CurrentRequest()
	if !snap.Running || snap.Loading || snap.Duration <= 0 || snap.Audio || snap.Image || req.Live || !subSyncable(req.Path) {
		return fail("speech.film")
	}
	sound, ok := subSyncAudio(snap)
	if !ok {
		return fail("speech.audio")
	}
	translate := st.Settings.SpeechTranslate && extOn(st.Extensions, extSubTrans) && a.extInstalled(extSubTrans)
	var eng *subtrans.Engine
	if translate {
		var err error
		if eng, err = a.subEngine(st.Settings); err != nil {
			return a.SpeechGet(), err
		}
	}
	film := req.Path
	if req.DisplayPath != "" {
		film = req.DisplayPath
	}
	sum := sha1.Sum(fmt.Appendf(nil, "%s\n%s\n%.0f\n%d\n%s", speechModel, store.StripMediaToken(film), snap.Duration, sound.index, st.Settings.SpeechLang))
	key := hex.EncodeToString(sum[:10])
	title, mode, prefix := i18n.T("speech.title"), "", speechPrefix
	if translate {
		prefix = subTransPrefix + "say-" // 字幕翻译 leaves it alone
		title = i18n.T("speech.titleInto", i18n.T("subtr.lang."+eng.Lang.Code))
		mode = "-" + eng.Lang.Code
		if st.Settings.SubTransBoth {
			mode += "b"
		}
	}
	ctx, cancel := context.WithCancel(context.Background())
	r := &speechRun{cancel: cancel, film: snap.Path, audioID: snap.AudioID, duration: snap.Duration, title: title, tr: map[string]string{},
		out:  filepath.Join(os.TempDir(), "myplayergo-subs", prefix+key+mode, title+".srt"),
		keep: filepath.Join(a.store.DataDir, "speech", key+".json")}
	if b, err := os.ReadFile(r.keep); err == nil {
		_ = json.Unmarshal(b, &r.notes)
		r.dirty = len(r.notes.Lines) > 0
		if eng != nil && r.notes.Tr[eng.ID()] != nil {
			r.tr = r.notes.Tr[eng.ID()]
		}
		now := time.Now()
		_ = os.Chtimes(r.keep, now, now)
	}
	if eng != nil {
		if r.notes.Tr == nil {
			r.notes.Tr = map[string]map[string]string{}
		}
		r.notes.Tr[eng.ID()] = r.tr
	}
	speeches.Lock()
	old := speeches.run
	if old != nil {
		old.cancel()
	}
	speeches.run, speeches.st = r, SpeechState{Phase: "starting"}
	speeches.Unlock()
	a.SubTransStop() // one subtitle at a time
	if old != nil && old.out != r.out {
		a.mpv.DropSubtitleFile(old.out)
	}
	_ = os.MkdirAll(filepath.Dir(r.out), 0o755)
	go func() {
		defer cancel()
		go a.speechShow(ctx, r, eng, st.Settings.SubTransBoth)
		err := a.speechListen(ctx, r, req, sound, st.Settings.SpeechLang)
		r.save()
		if err != nil && ctx.Err() == nil {
			a.speechSet(r, func(s *SpeechState) { s.Phase, s.Error = "error", err.Error() })
			return
		}
		if ctx.Err() == nil {
			<-ctx.Done() // the file goes on being shown and translated
		}
	}()
	out := a.SpeechGet()
	a.emitSpeech(out)
	return out, nil
}

// need is the first place from pos on that isn't written down, false when
// there is none.
func (n *speechNotes) need(pos, dur float64) (float64, bool) {
	for _, s := range n.Spans {
		if s[0] <= pos+0.5 && s[1] > pos {
			pos = s[1]
		}
	}
	return pos, pos < dur-1
}

// add notes a stretch as written down.
func (n *speechNotes) add(a, b float64) {
	if b <= a {
		return
	}
	n.Spans = append(n.Spans, span{a, b})
	slices.SortFunc(n.Spans, func(x, y span) int {
		if x[0] < y[0] {
			return -1
		}
		return 1
	})
	out := n.Spans[:1]
	for _, s := range n.Spans[1:] {
		if last := &out[len(out)-1]; s[0] <= last[1]+0.5 {
			last[1] = max(last[1], s[1])
		} else {
			out = append(out, s)
		}
	}
	n.Spans = out
}

// put adds lines in their place; one heard twice, where two stretches
// meet, stays once.
func (n *speechNotes) put(lines []speech.Line) {
	for _, l := range lines {
		if slices.ContainsFunc(n.Lines, func(o speech.Line) bool {
			mid := (l.Start + l.End) / 2
			return o.Start <= mid && mid <= o.End || math.Abs(o.Start-l.Start) < 0.3
		}) {
			continue
		}
		i, _ := slices.BinarySearchFunc(n.Lines, l.Start, func(o speech.Line, t float64) int {
			if o.Start < t {
				return -1
			}
			return 1
		})
		n.Lines = slices.Insert(n.Lines, i, l)
	}
}

// save20 saves now and then.
func (r *speechRun) save20() {
	r.mu.Lock()
	due := time.Since(r.saved) > 20*time.Second
	r.mu.Unlock()
	if due {
		r.save()
	}
}

func (r *speechRun) save() {
	r.mu.Lock()
	r.saved = time.Now()
	r.notes.Dur = r.duration
	b, err := json.Marshal(r.notes)
	r.mu.Unlock()
	if err != nil {
		return
	}
	_ = os.MkdirAll(filepath.Dir(r.keep), 0o755)
	if os.WriteFile(r.keep+".tmp", b, 0o644) == nil {
		_ = os.Rename(r.keep+".tmp", r.keep)
	}
}

// speechWorker is the running engine with what it says.
type speechWorker struct {
	*speech.Client
	says chan speech.Message
}

func (a *AppAPI) speechWorker(ctx context.Context, lang string) (*speechWorker, error) {
	w := &speechWorker{says: make(chan speech.Message, 4096)}
	c, err := speech.Start(speech.Dir(a.store.DataDir), lang, func(m speech.Message) {
		select {
		case w.says <- m:
		case <-ctx.Done():
		}
	})
	if err != nil {
		return nil, i18n.Error("speech.engine")
	}
	w.Client = c
	select {
	case m := <-w.says:
		if m.Ready {
			context.AfterFunc(ctx, c.Close) // whoever still feeds it goes on
			return w, nil
		}
		log.Printf("speech: %s", m.Error)
	case <-time.After(60 * time.Second):
	case <-ctx.Done():
	}
	c.Close()
	return nil, i18n.Error("speech.engine")
}

// speechListen writes the film down where it is needed: from the playhead
// on, some minutes ahead, until the end; and again when the user goes to a
// place that isn't written down.
func (a *AppAPI) speechListen(ctx context.Context, r *speechRun, req mpv.PlayRequest, sound subSyncSound, lang string) error {
	tidySynced(filepath.Dir(r.keep))
	var w *speechWorker
	defer func() {
		if w != nil {
			w.Close()
		}
	}()
	worked, failed := time.Now(), 0
	for ctx.Err() == nil {
		pos := a.mpv.Snapshot().TimePos
		at, more := r.need(pos)
		a.speechTell(r, at, more)
		if !more || at-pos > speechRefill || r.isAside() {
			// Nothing to do for some minutes: the model's memory goes.
			if w != nil && (!more || time.Since(worked) > 20*time.Second) {
				w.Close()
				w = nil
			}
			select {
			case <-ctx.Done():
			case <-time.After(500 * time.Millisecond):
			}
			continue
		}
		if w == nil {
			var err error
			if w, err = a.speechWorker(ctx, lang); err != nil {
				return err
			}
		}
		got, err := a.speechStretch(ctx, r, w, req, sound, at)
		r.save()
		switch {
		case err != nil:
			return err
		case got:
			failed = 0
		default:
			// Nothing there: the sound ends before the picture. From a server
			// it may be a line that broke off: that is tried again.
			local := !strings.Contains(req.Path, "://")
			if failed++; failed > 3 || local {
				if !local && at < r.duration*0.9 {
					return i18n.Error("subsync.read")
				}
				r.mu.Lock()
				r.notes.add(at, r.duration)
				r.mu.Unlock()
				failed = 0
				continue
			}
			select {
			case <-ctx.Done():
			case <-time.After(time.Duration(failed) * time.Second):
			}
		}
		worked = time.Now()
	}
	return ctx.Err()
}

func (r *speechRun) isAside() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.aside
}

// speechTell shows how far it is.
func (a *AppAPI) speechTell(r *speechRun, until float64, more bool) {
	a.speechSet(r, func(s *SpeechState) {
		s.Until = math.Floor(min(until, r.duration))
		switch s.Phase = "running"; {
		case !more:
			s.Phase = "done"
		case r.isAside():
			s.Phase = "paused"
		}
	})
}

const speechBytes = speech.Rate * 2 // a second of sound

// speechStretch listens from at on, until enough is written down in
// advance, the film ends, or the playhead is somewhere else. got says
// whether anything was heard at all.
func (a *AppAPI) speechStretch(ctx context.Context, r *speechRun, w *speechWorker, req mpv.PlayRequest, sound subSyncSound, at float64) (got bool, err error) {
	src, err := a.mpv.SoundStream(req.Path, sound.aid, sound.channels, at)
	if err != nil {
		return false, err
	}
	run := int(speechRuns.Add(1))
	if err := w.At(at, run); err != nil {
		src.Close()
		return false, i18n.Error("speech.engine")
	}
	var given atomic.Int64 // bytes
	quit, fed := make(chan struct{}), make(chan struct{})
	go func() {
		defer close(fed)
		b := make([]byte, speechBytes/2)
		for {
			n, err := io.ReadFull(src, b)
			select {
			case <-quit:
				return
			default:
			}
			if n > 1 {
				if w.Sound(b[:n&^1]) != nil {
					return
				}
				given.Add(int64(n))
			}
			if err != nil {
				_ = w.End()
				return
			}
		}
	}()
	defer func() {
		close(quit)
		src.Close()
		<-fed
	}()
	tick := time.NewTicker(300 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return true, nil
		case m := <-w.says:
			if m.Error != "" {
				log.Printf("speech: %s", m.Error)
				return false, i18n.Error("speech.engine")
			}
			if m.Run != run {
				continue // of a place left behind
			}
			r.mu.Lock()
			if m.Words != nil {
				if lines := speech.Lines(*m.Words); len(lines) > 0 {
					r.notes.put(lines)
					r.dirty = true
				}
			}
			if m.Heard > at && given.Load() >= speechBytes/2 {
				got = true
				end := m.Heard
				if m.Ended && end > r.duration-15 {
					end = r.duration // the sound may be a little shorter
				}
				r.notes.add(at, end)
			}
			r.mu.Unlock()
			if m.Ended {
				return got, nil
			}
		case <-tick.C:
			pos := a.mpv.Snapshot().TimePos
			until, more := r.need(pos)
			a.speechTell(r, until, more)
			r.save20()
			front := at + float64(given.Load())/speechBytes
			if !more || r.isAside() || until-pos > speechAhead || until < at-1 || until > front+30 {
				return true, nil
			}
		}
	}
}

var speechRuns atomic.Int64

// speechShow keeps the file on screen up to date, and has the lines
// translated.
func (a *AppAPI) speechShow(ctx context.Context, r *speechRun, eng *subtrans.Engine, both bool) {
	tick := time.NewTicker(300 * time.Millisecond)
	defer tick.Stop()
	loaded, busy, off := false, false, 0
	var wrote, again time.Time
	shown := -1.0 // how far the file on screen goes from the playhead
	last := 0.0   // where the playhead was
	back := make(chan error, 1)
	for {
		select {
		case <-ctx.Done():
			return
		case err := <-back:
			busy = false
			problem := ""
			if err != nil && ctx.Err() == nil {
				problem = i18n.T("subtr.err.engine", err)
				again = time.Now().Add(30 * time.Second)
			}
			a.speechSet(r, func(s *SpeechState) { s.Problem = problem })
			continue
		case <-tick.C:
		}
		if loaded {
			// Another subtitle was chosen, or none: nothing is written down or
			// translated until this one is on again.
			src, ok := a.mpv.SubtitleSource()
			aside := !ok || !strings.EqualFold(src.File, r.out)
			if aside {
				if off++; off < 4 {
					continue // a file read again is off for a moment
				}
			} else {
				off = 0
			}
			r.mu.Lock()
			r.aside = aside
			r.mu.Unlock()
			if aside {
				continue
			}
		}
		pos := a.mpv.Snapshot().TimePos
		if pos < last-1 {
			shown = -1 // gone back: what is said there may not be in the file yet
		}
		last = pos
		ready, _ := r.need(pos)
		r.mu.Lock()
		lines := r.notes.Lines
		first, _ := slices.BinarySearchFunc(lines, pos, func(l speech.Line, p float64) int {
			if l.End <= p {
				return -1
			}
			return 1
		})
		if eng != nil {
			var todo []string
			for _, l := range lines[first:] {
				if wordless(l.Text) || r.tr[l.Text] != "" || spokenIn(l.Lang, eng.Lang.Code) {
					continue
				}
				ready = min(ready, l.Start)
				if len(todo) < eng.BatchSize() && !slices.Contains(todo, l.Text) {
					todo = append(todo, l.Text)
				}
			}
			if len(todo) > 0 && !busy && time.Now().After(again) {
				busy = true
				go func() { back <- a.speechTranslate(ctx, r, eng, todo) }()
			}
		}
		speaking := first < len(lines) && lines[first].Start <= pos+0.3
		due := r.dirty && len(lines) > 0 && (!loaded || shown < pos+8 && ready > shown || time.Since(wrote) > 12*time.Second && !speaking)
		if !due {
			r.mu.Unlock()
			continue
		}
		cues := make([]subtrans.Cue, len(lines))
		for i, l := range lines {
			cues[i] = subtrans.Cue{Start: l.Start, End: l.End, Text: l.Text}
			if i > 0 {
				cues[i-1].End = min(cues[i-1].End, l.Start) // one at a time
			}
		}
		text := subtrans.SRT(cues, r.tr, both || eng == nil)
		r.dirty = false
		r.mu.Unlock()
		err := os.WriteFile(r.out, []byte(text), 0o644)
		on := false
		if err == nil && ctx.Err() == nil {
			on, err = a.mpv.ShowSubtitleFile(r.out, r.title, loaded)
		}
		if err != nil || !on {
			// Switched to another subtitle: ready for when it is chosen again.
			r.mu.Lock()
			r.dirty = true
			r.mu.Unlock()
			wrote = time.Now()
			shown = math.Inf(1)
			continue
		}
		loaded, wrote, shown = true, time.Now(), ready
	}
}

// spokenIn: a line in the language lang needs no translation into code. The
// model writes Mandarin in simplified characters.
func spokenIn(lang, code string) bool {
	return lang != "" && (lang == code || lang == "zh" && code == "zh-CN")
}

func (a *AppAPI) speechTranslate(ctx context.Context, r *speechRun, eng *subtrans.Engine, lines []string) error {
	var res []string
	if err := subtrans.Retry(ctx, func() (err error) { res, err = eng.Translate(ctx, lines); return }); err != nil {
		return err
	}
	r.mu.Lock()
	for i, l := range lines {
		r.tr[l] = res[i]
	}
	r.dirty = true
	r.mu.Unlock()
	return nil
}
