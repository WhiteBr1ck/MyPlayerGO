package service

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/egoist/mygo"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/i18n"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subsync"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subtrans"
)

// 字幕自动对轴 (the ext-subtitle-sync extension) moves the selected subtitle to
// fit the selected sound track. The LAPSE engine listens for speech and lines
// the subtitle up with it; what it writes is a copy, shown instead of the
// original. LAPSE reads local files only: of any other film the player first
// writes the sound to a temporary file (mpv.ExtractSound), which takes as long
// as reading the whole film does.

// SubSyncState is what the player shows of it (event myplayergo:sub-sync).
type SubSyncState struct {
	// Phase: "" | running | done | unchanged | error.
	Phase string `json:"phase"`
	Error string `json:"error,omitempty"`
	// Step of running: "reading" (the film, over the network), "listening".
	Step string `json:"step,omitempty"`
	// Percent of the step.
	Percent int `json:"percent,omitempty"`
	// Bytes to be read over the network first, 0 for a local film.
	Bytes int64 `json:"bytes,omitempty"`
}

var SubSyncEvent = mygo.NewEvent[SubSyncState]("myplayergo:sub-sync")

type subSyncJob struct {
	cancel                context.CancelFunc
	path                  string
	source                mpv.SubSource
	subID, audioID, delay int
	output                string
}

type subSyncSession struct {
	sync.Mutex
	job   *subSyncJob
	state SubSyncState
}

func (a *AppAPI) SubSyncGet() SubSyncState {
	a.subSync.Lock()
	st := a.subSync.state
	a.subSync.Unlock()
	if st.Phase != "running" && !subSyncLocal(a.mpv.CurrentRequest().Path) {
		if raw, err := a.mpv.RawCommand("get_property", "file-size"); err == nil {
			_ = json.Unmarshal(raw, &st.Bytes)
		}
	}
	return st
}

// subSyncLocal: the engine can read the film at path itself.
func subSyncLocal(path string) bool {
	info, err := os.Stat(path)
	return err == nil && info.Mode().IsRegular()
}

// subSyncable: a film in one file. A disc's title is not.
func subSyncable(path string) bool {
	if strings.EqualFold(filepath.Ext(path), ".iso") {
		return false
	}
	return subSyncLocal(path) || strings.HasPrefix(path, "http://") || strings.HasPrefix(path, "https://")
}

func (a *AppAPI) emitSubSync(state SubSyncState) {
	for _, w := range a.extWindows() {
		_ = SubSyncEvent.Emit(w, state)
	}
}

func (a *AppAPI) SubSyncStart(extend bool) error {
	if !extOn(a.store.Snapshot().Extensions, subsync.ID) || !a.extInstalled(subsync.ID) {
		return i18n.Error("subsync.ext")
	}
	snap, req := a.mpv.Snapshot(), a.mpv.CurrentRequest()
	if !snap.Running || snap.Loading || snap.Duration <= 0 || req.Live || !subSyncable(req.Path) {
		return i18n.Error("subsync.film")
	}
	src, ok := a.mpv.SubtitleSource()
	if !ok || src.Image || (src.File == "" && src.Nth == 0) || isSpeechSub(src.File) {
		return i18n.Error("subsync.subtitle")
	}
	audio, ok := subSyncAudio(snap)
	if !ok {
		return i18n.Error("subsync.audio")
	}
	a.subSync.Lock()
	if a.subSync.state.Phase == "running" {
		a.subSync.Unlock()
		return nil
	}
	if old := a.subSync.job; old != nil && old.output != "" && src.File == old.output {
		a.subSync.Unlock()
		return i18n.Error("subsync.restoreFirst")
	}
	// A large film over a slow line takes its time; the user can stop it.
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Hour)
	job := &subSyncJob{cancel: cancel, path: snap.Path, source: src, subID: snap.SubID, audioID: snap.AudioID, delay: snap.SubDelayMs}
	state := SubSyncState{Phase: "running"}
	a.subSync.job, a.subSync.state = job, state
	a.subSync.Unlock()
	subChoiceTouched() // the synced one is shown in its place
	a.emitSubSync(state)
	go a.runSubSync(ctx, job, req, audio, snap.Duration, extend)
	return nil
}

// subSyncSound is the sound track to listen to: mpv's number for it, its place
// among the film's own (from 0) and its channels.
type subSyncSound struct{ aid, index, channels int }

func subSyncAudio(snap mpv.LiveSnapshot) (subSyncSound, bool) {
	index := 0
	for _, track := range snap.Tracks {
		if track.Type != "audio" {
			continue
		}
		if track.ID == snap.AudioID {
			return subSyncSound{track.ID, index, track.ChannelCount}, !track.External
		}
		if !track.External {
			index++
		}
	}
	return subSyncSound{}, false
}

// subSyncStep shows how far a run is, unless it was stopped.
func (a *AppAPI) subSyncStep(job *subSyncJob, step string, share float64) {
	st := SubSyncState{Phase: "running", Step: step, Percent: int(share * 100)}
	a.subSync.Lock()
	tell := a.subSync.job == job && a.subSync.state != st
	if tell {
		a.subSync.state = st
	}
	a.subSync.Unlock()
	if tell {
		a.emitSubSync(st)
	}
}

func (a *AppAPI) runSubSync(ctx context.Context, job *subSyncJob, req mpv.PlayRequest, audio subSyncSound, duration float64, extend bool) {
	defer job.cancel()
	output, err := a.writeSyncedSubtitle(ctx, job, req, audio, duration, extend)
	state := SubSyncState{Phase: "done"}
	if err != nil {
		switch {
		case errors.Is(err, subsync.ErrUnsure):
			err = i18n.Error("subsync.unsure")
		case errors.Is(err, subsync.ErrTooShort):
			err = i18n.Error("subsync.short")
		case errors.Is(err, context.DeadlineExceeded):
			err = i18n.Error("subsync.timeout")
		}
		state = SubSyncState{Phase: "error", Error: err.Error()}
	} else if output == "" {
		state.Phase = "unchanged"
	}

	a.subSync.Lock()
	active := a.subSync.job == job
	if active {
		if snap := a.mpv.Snapshot(); !snap.Running || snap.Path != job.path || snap.SubID != job.subID || snap.AudioID != job.audioID {
			state = SubSyncState{}
		}
		if state.Phase == "done" {
			if _, err := a.mpv.ShowSubtitleFile(output, i18n.T("subsync.title"), false); err != nil {
				state = SubSyncState{Phase: "error", Error: err.Error()}
			} else {
				job.output = output
				_ = a.MpvSetSubDelay(0)
			}
		}
		a.subSync.state = state
	}
	a.subSync.Unlock()
	if active {
		a.emitSubSync(state)
	}
}

// writeSyncedSubtitle returns the copy that fits the sound, or "" when the
// subtitle already does. Copies are kept in subtitle-sync\ of the data folder
// by what they were made of, so the same one again takes no time.
func (a *AppAPI) writeSyncedSubtitle(ctx context.Context, job *subSyncJob, req mpv.PlayRequest, audio subSyncSound, duration float64, extend bool) (string, error) {
	text, ext, err := a.subSyncText(ctx, req, job.source)
	if err != nil {
		return "", err
	}
	if extend && ext != ".srt" {
		return "", i18n.Error("subsync.srt")
	}
	film := req.Path
	if req.DisplayPath != "" {
		film = req.DisplayPath
	}
	sum := sha1.Sum(fmt.Appendf(nil, "%s\n%.0f\n%d\n%t\n%s", store.StripMediaToken(film), duration, audio.index, extend, text))
	root := filepath.Join(a.store.DataDir, "subtitle-sync")
	keep := filepath.Join(root, hex.EncodeToString(sum[:10])+ext)
	if _, err := os.Stat(keep); err == nil {
		now := time.Now()
		_ = os.Chtimes(keep, now, now)
		return keep, nil
	}

	// What a crash left behind: the sound of a film can be 700 MB.
	old, _ := filepath.Glob(filepath.Join(os.TempDir(), "myplayergo-sync-*"))
	for _, dir := range old {
		if fi, err := os.Stat(dir); err == nil && time.Since(fi.ModTime()) > 24*time.Hour {
			_ = os.RemoveAll(dir)
		}
	}
	tmp, err := os.MkdirTemp("", "myplayergo-sync-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(tmp)
	input, output := filepath.Join(tmp, "source"+ext), filepath.Join(tmp, "synced"+ext)
	if err := os.WriteFile(input, []byte(text), 0o600); err != nil {
		return "", err
	}
	engine := subsync.Dir(a.store.DataDir)
	listen := func(share float64) { a.subSyncStep(job, "listening", share) }
	err = subsync.ErrMedia
	var result subsync.Result
	if subSyncLocal(req.Path) {
		listen(0)
		result, err = subsync.Align(ctx, engine, req.Path, input, output, audio.index, listen)
	}
	// Another film's sound, and a local one the engine can't decode.
	if errors.Is(err, subsync.ErrMedia) {
		sound := filepath.Join(tmp, "sound.wav")
		read := func(share float64) { a.subSyncStep(job, "reading", share) }
		read(0)
		if err := a.mpv.ExtractSound(ctx, req.Path, audio.aid, audio.channels, duration, sound, read); err != nil {
			return "", err
		}
		listen(0)
		result, err = subsync.Align(ctx, engine, sound, input, output, 0, listen)
	}
	if err != nil {
		return "", err
	}
	if !result.Written {
		if !extend {
			return "", nil
		}
		output = input
	}
	if extend {
		if err := subsync.ExtendSRT(output, 1200); err != nil {
			return "", err
		}
	}
	made, err := os.ReadFile(output)
	if err != nil {
		return "", err
	}
	if err := os.MkdirAll(root, 0o755); err != nil {
		return "", err
	}
	tidySynced(root)
	return keep, os.WriteFile(keep, made, 0o644)
}

// subSyncText is the selected subtitle as text and the extension of its format.
func (a *AppAPI) subSyncText(ctx context.Context, req mpv.PlayRequest, src mpv.SubSource) (text, ext string, err error) {
	if src.File == "" {
		cues, err := a.subTransCues(ctx, req, src)
		if err != nil {
			if ctx.Err() == nil {
				err = i18n.Error("subsync.inside")
			}
			return "", "", err
		}
		return subtrans.SRT(cues, nil, false), ".srt", nil
	}
	text, err = mpv.SubtitleText(src.File)
	if err != nil {
		return "", "", i18n.Error("subsync.subtitle")
	}
	// An address may not say what it holds.
	head := strings.TrimSpace(strings.TrimPrefix(text[:min(len(text), 4096)], "\uFEFF"))
	switch {
	case strings.HasPrefix(head, "WEBVTT"):
		ext = ".vtt"
	case strings.Contains(head, "[Script Info]"):
		ext = ".ass"
	case strings.Contains(head, "-->"):
		ext = ".srt"
	default:
		return "", "", i18n.Error("subsync.subtitle")
	}
	return text, ext, nil
}

// tidySynced drops copies not used for three months, and the oldest beyond 200.
func tidySynced(root string) {
	entries, _ := os.ReadDir(root)
	type kept struct {
		path string
		at   time.Time
	}
	var all []kept
	for _, e := range entries {
		if info, err := e.Info(); err == nil && !e.IsDir() {
			all = append(all, kept{filepath.Join(root, e.Name()), info.ModTime()})
		}
	}
	slices.SortFunc(all, func(x, y kept) int { return y.at.Compare(x.at) })
	for i, k := range all {
		if i >= 200 || time.Since(k.at) > 90*24*time.Hour {
			_ = os.Remove(k.path)
		}
	}
}

func (a *AppAPI) SubSyncCancel() {
	a.subSync.Lock()
	if a.subSync.state.Phase != "running" {
		a.subSync.Unlock()
		return
	}
	a.subSync.job.cancel()
	a.subSync.job, a.subSync.state = nil, SubSyncState{}
	a.subSync.Unlock()
	a.emitSubSync(SubSyncState{})
}

func (a *AppAPI) SubSyncRestore() error {
	a.subSync.Lock()
	defer a.subSync.Unlock()
	job := a.subSync.job
	if job == nil || job.output == "" || a.mpv.Snapshot().Path != job.path {
		return nil
	}
	subChoiceTouched()
	if err := a.mpv.SetTrack("sub", job.subID); err != nil {
		return err
	}
	a.mpv.DropSubtitleFile(job.output)
	_ = a.MpvSetSubDelay(job.delay)
	a.subSync.job, a.subSync.state = nil, SubSyncState{}
	return nil
}

func (a *AppAPI) subSyncObserve(snap mpv.LiveSnapshot) {
	a.subSync.Lock()
	job := a.subSync.job
	changed := job != nil && (!snap.Running || (snap.Path != "" && snap.Path != job.path) ||
		(a.subSync.state.Phase == "running" && (snap.SubID != job.subID || snap.AudioID != job.audioID)))
	if changed {
		job.cancel()
		a.subSync.job, a.subSync.state = nil, SubSyncState{}
	}
	a.subSync.Unlock()
	if changed {
		a.emitSubSync(SubSyncState{})
	}
}
