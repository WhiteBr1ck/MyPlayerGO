package service

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"math"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/mediainfo"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/scrape"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/vfs"
)

// Emby / StrmAssistant / MediaInfo-Keeper sidecar JSON format ("<base>-mediainfo.json").
type sidecarMediaInfoEntry struct {
	MediaSourceInfo *sidecarMediaSource `json:"MediaSourceInfo"`
	Chapters        []sidecarChapter    `json:"Chapters,omitempty"`
}

type sidecarMediaSource struct {
	Container    string               `json:"Container,omitempty"`
	Size         int64                `json:"Size,omitempty"`
	RunTimeTicks int64                `json:"RunTimeTicks,omitempty"`
	Bitrate      int64                `json:"Bitrate,omitempty"`
	MediaStreams []sidecarMediaStream `json:"MediaStreams,omitempty"`
}

type sidecarMediaStream struct {
	Type             string  `json:"Type"`
	Index            int     `json:"Index"`
	Codec            string  `json:"Codec,omitempty"`
	Profile          string  `json:"Profile,omitempty"`
	Title            string  `json:"Title,omitempty"`
	DisplayTitle     string  `json:"DisplayTitle,omitempty"`
	Language         string  `json:"Language,omitempty"`
	Width            int     `json:"Width,omitempty"`
	Height           int     `json:"Height,omitempty"`
	AverageFrameRate float64 `json:"AverageFrameRate,omitempty"`
	RealFrameRate    float64 `json:"RealFrameRate,omitempty"`
	BitRate          int64   `json:"BitRate,omitempty"`
	BitDepth         int     `json:"BitDepth,omitempty"`
	PixelFormat      string  `json:"PixelFormat,omitempty"`
	ColorPrimaries   string  `json:"ColorPrimaries,omitempty"`
	ColorTransfer    string  `json:"ColorTransfer,omitempty"`
	ColorSpace       string  `json:"ColorSpace,omitempty"`
	VideoRange       string  `json:"VideoRange,omitempty"`
	VideoRangeType   string  `json:"VideoRangeType,omitempty"`
	AspectRatio      string  `json:"AspectRatio,omitempty"`
	ChannelLayout    string  `json:"ChannelLayout,omitempty"`
	Channels         int     `json:"Channels,omitempty"`
	SampleRate       int     `json:"SampleRate,omitempty"`
	IsDefault        bool    `json:"IsDefault,omitempty"`
	IsForced         bool    `json:"IsForced,omitempty"`
	IsExternal       bool    `json:"IsExternal,omitempty"`
}

type sidecarChapter struct {
	StartPositionTicks int64  `json:"StartPositionTicks"`
	Name               string `json:"Name"`
}

// cachedProbeEnvelope is stored in <DataDir>/mediainfo/<hash>.json.
type cachedProbeEnvelope struct {
	Version int             `json:"version"`
	Key     string          `json:"key"`
	Size    int64           `json:"size,omitempty"`
	ModTime int64           `json:"modTime,omitempty"`
	Probe   mpv.ProbeResult `json:"probe"`
}

func (a *AppAPI) mediaInfoPolicyFor(localPath string) (mode, jsonDir, rootFolder string) {
	if !onThisPC(localPath) {
		return store.MediaInfoModeCache, "", ""
	}
	lib, ok := a.libraryForLocalPath(localPath)
	if !ok {
		return store.MediaInfoModeCache, "", ""
	}
	var bestRoot string
	for _, root := range lib.Folders {
		if root != "" && localPathHere(root) && store.Within(localPath, root) && len(root) > len(bestRoot) {
			bestRoot = root
		}
	}
	return lib.Scan.MediaInfoMode, lib.Scan.MediaInfoDir, bestRoot
}

func mirroredSidecarDir(localPath, jsonDir, rootFolder string) string {
	if jsonDir == "" || rootFolder == "" || !onThisPC(jsonDir) {
		return ""
	}
	rel, err := filepath.Rel(rootFolder, filepath.Dir(localPath))
	if err != nil || strings.HasPrefix(rel, "..") {
		return ""
	}
	if rel == "." {
		return jsonDir
	}
	return filepath.Join(jsonDir, rel)
}

func sidecarReadCandidates(localPath, jsonDir, rootFolder string) []string {
	ext := filepath.Ext(localPath)
	base := strings.TrimSuffix(filepath.Base(localPath), ext)
	if base == "" {
		return nil
	}
	names := []string{base + "-mediainfo.json"}
	if stem, part := scrape.StripPartSuffix(base); part != "" && stem != "" {
		names = append(names,
			stem+"-mediainfo.json",
			stem+"-CD1-mediainfo.json",
			stem+"-cd1-mediainfo.json",
		)
	}
	var dirs []string
	if mdir := mirroredSidecarDir(localPath, jsonDir, rootFolder); mdir != "" {
		dirs = append(dirs, mdir)
	}
	dirs = append(dirs, filepath.Dir(localPath))
	out := make([]string, 0, len(dirs)*len(names))
	for _, d := range dirs {
		for _, n := range names {
			out = append(out, filepath.Join(d, n))
		}
	}
	return out
}

func sidecarWritePath(localPath, jsonDir, rootFolder string) string {
	ext := filepath.Ext(localPath)
	base := strings.TrimSuffix(filepath.Base(localPath), ext)
	if base == "" {
		return ""
	}
	dir := filepath.Dir(localPath)
	if mdir := mirroredSidecarDir(localPath, jsonDir, rootFolder); mdir != "" {
		dir = mdir
	}
	return filepath.Join(dir, base+"-mediainfo.json")
}

// probeSidecarMediaInfo reads "<base>-mediainfo.json" next to a local media
// or .strm file (or inside the library's optional JSON root directory) in <1ms
// without hitting remote cloud storage.
func probeSidecarMediaInfo(localPath, jsonDir, rootFolder string) (mpv.ProbeResult, bool) {
	if !onThisPC(localPath) {
		return mpv.ProbeResult{}, false
	}
	var raw []byte
	for _, p := range sidecarReadCandidates(localPath, jsonDir, rootFolder) {
		b, err := os.ReadFile(p)
		if err == nil && len(b) > 2 && len(b) <= 4<<20 {
			raw = b
			break
		}
	}
	if len(raw) == 0 {
		return mpv.ProbeResult{}, false
	}
	return parseSidecarMediaInfo(raw, localPath)
}

func parseSidecarMediaInfo(raw []byte, localPath string) (mpv.ProbeResult, bool) {
	var entry sidecarMediaInfoEntry
	if raw[0] == '[' {
		var list []sidecarMediaInfoEntry
		if json.Unmarshal(raw, &list) != nil || len(list) == 0 {
			return mpv.ProbeResult{}, false
		}
		entry = list[0]
	} else {
		if json.Unmarshal(raw, &entry) != nil {
			return mpv.ProbeResult{}, false
		}
	}
	ms := entry.MediaSourceInfo
	if ms == nil || (len(ms.MediaStreams) == 0 && ms.RunTimeTicks <= 0 && ms.Size <= 0) {
		return mpv.ProbeResult{}, false
	}

	res := mpv.ProbeResult{
		Format:      strings.ToUpper(strings.TrimSpace(ms.Container)),
		DurationSec: float64(ms.RunTimeTicks) / 1e7,
		SizeBytes:   ms.Size,
		BitrateMbps: float64(ms.Bitrate) / 1e6,
		Tracks:      make([]mpv.TrackInfo, 0, len(ms.MediaStreams)),
		Metadata:    map[string]string{},
	}
	for _, st := range ms.MediaStreams {
		kind := strings.ToLower(strings.TrimSpace(st.Type))
		switch kind {
		case "video":
			fps := st.AverageFrameRate
			if fps <= 0 {
				fps = st.RealFrameRate
			}
			t := mpv.TrackInfo{
				ID:           st.Index + 1,
				Type:         "video",
				Title:        st.Title,
				Lang:         cleanSidecarLang(st.Language),
				Codec:        strings.ToUpper(st.Codec),
				Profile:      st.Profile,
				Default:      st.IsDefault,
				Forced:       st.IsForced,
				External:     st.IsExternal,
				Width:        st.Width,
				Height:       st.Height,
				FPS:          fps,
				DemuxBitrate: float64(st.BitRate),
			}
			res.Tracks = append(res.Tracks, t)
			if res.Video == nil {
				hdr := sidecarHDRFormat(st)
				res.Video = &mpv.ProbeVideo{
					Codec:       strings.ToUpper(st.Codec),
					Profile:     st.Profile,
					Width:       st.Width,
					Height:      st.Height,
					FPS:         fps,
					PixelFormat: st.PixelFormat,
					Primaries:   st.ColorPrimaries,
					Transfer:    sidecarTransfer(st.ColorTransfer),
					Matrix:      st.ColorSpace,
					HdrFormat:   hdr,
					Aspect:      st.AspectRatio,
				}
			}
		case "audio":
			res.Tracks = append(res.Tracks, mpv.TrackInfo{
				ID:           st.Index + 1,
				Type:         "audio",
				Title:        st.Title,
				Lang:         cleanSidecarLang(st.Language),
				Codec:        strings.ToUpper(st.Codec),
				Profile:      st.Profile,
				Default:      st.IsDefault,
				Forced:       st.IsForced,
				External:     st.IsExternal,
				Channels:     st.ChannelLayout,
				ChannelCount: st.Channels,
				SampleRate:   st.SampleRate,
				DemuxBitrate: float64(st.BitRate),
			})
		case "subtitle":
			res.Tracks = append(res.Tracks, mpv.TrackInfo{
				ID:       st.Index + 1,
				Type:     "sub",
				Title:    st.Title,
				Lang:     cleanSidecarLang(st.Language),
				Codec:    strings.ToUpper(st.Codec),
				Default:  st.IsDefault,
				Forced:   st.IsForced,
				External: st.IsExternal,
			})
		}
	}
	if len(entry.Chapters) > 0 {
		res.Chapters = len(entry.Chapters)
		res.ChapterList = make([]mediainfo.Chapter, 0, len(entry.Chapters))
		for _, ch := range entry.Chapters {
			res.ChapterList = append(res.ChapterList, mediainfo.Chapter{
				Start: float64(ch.StartPositionTicks) / 1e7,
				Title: ch.Name,
			})
		}
	}
	res.Report = reportFromProbe(res, localPath, mpv.PlayRequest{Path: localPath})
	return res, true
}

func probeToSidecarJSON(res mpv.ProbeResult) ([]byte, error) {
	ms := &sidecarMediaSource{
		Container:    strings.ToLower(strings.TrimSpace(res.Format)),
		Size:         res.SizeBytes,
		RunTimeTicks: int64(math.Round(res.DurationSec * 1e7)),
		Bitrate:      int64(math.Round(res.BitrateMbps * 1e6)),
		MediaStreams: make([]sidecarMediaStream, 0, len(res.Tracks)),
	}
	idx := 0
	firstVideo := true
	for _, tr := range res.Tracks {
		if tr.External || tr.Made != "" || tr.Image {
			continue
		}
		switch tr.Type {
		case "video":
			st := sidecarMediaStream{
				Type:          "Video",
				Index:         idx,
				Codec:         strings.ToLower(tr.Codec),
				Profile:       tr.Profile,
				Title:         tr.Title,
				Language:      tr.Lang,
				Width:         tr.Width,
				Height:        tr.Height,
				RealFrameRate: tr.FPS,
				BitRate:       int64(math.Round(tr.DemuxBitrate)),
				IsDefault:     tr.Default,
				IsForced:      tr.Forced,
			}
			if firstVideo && res.Video != nil {
				firstVideo = false
				if st.Codec == "" {
					st.Codec = strings.ToLower(res.Video.Codec)
				}
				if st.Profile == "" {
					st.Profile = res.Video.Profile
				}
				if st.Width == 0 {
					st.Width = res.Video.Width
				}
				if st.Height == 0 {
					st.Height = res.Video.Height
				}
				if st.RealFrameRate <= 0 {
					st.RealFrameRate = res.Video.FPS
				}
				st.PixelFormat = res.Video.PixelFormat
				st.ColorPrimaries = res.Video.Primaries
				st.ColorTransfer = exportSidecarTransfer(res.Video.Transfer)
				st.ColorSpace = res.Video.Matrix
				st.AspectRatio = res.Video.Aspect
				st.VideoRange, st.VideoRangeType = exportSidecarHDR(res.Video.HdrFormat)
			}
			ms.MediaStreams = append(ms.MediaStreams, st)
			idx++
		case "audio":
			ms.MediaStreams = append(ms.MediaStreams, sidecarMediaStream{
				Type:          "Audio",
				Index:         idx,
				Codec:         strings.ToLower(tr.Codec),
				Profile:       tr.Profile,
				Title:         tr.Title,
				Language:      tr.Lang,
				ChannelLayout: tr.Channels,
				Channels:      tr.ChannelCount,
				SampleRate:    tr.SampleRate,
				BitRate:       int64(math.Round(tr.DemuxBitrate)),
				IsDefault:     tr.Default,
				IsForced:      tr.Forced,
			})
			idx++
		case "sub":
			ms.MediaStreams = append(ms.MediaStreams, sidecarMediaStream{
				Type:      "Subtitle",
				Index:     idx,
				Codec:     strings.ToLower(tr.Codec),
				Title:     tr.Title,
				Language:  tr.Lang,
				IsDefault: tr.Default,
				IsForced:  tr.Forced,
			})
			idx++
		}
	}
	if firstVideo && res.Video != nil && res.Video.Width > 0 {
		vr, vrt := exportSidecarHDR(res.Video.HdrFormat)
		ms.MediaStreams = append([]sidecarMediaStream{{
			Type:           "Video",
			Index:          0,
			Codec:          strings.ToLower(res.Video.Codec),
			Profile:        res.Video.Profile,
			Width:          res.Video.Width,
			Height:         res.Video.Height,
			RealFrameRate:  res.Video.FPS,
			PixelFormat:    res.Video.PixelFormat,
			ColorPrimaries: res.Video.Primaries,
			ColorTransfer:  exportSidecarTransfer(res.Video.Transfer),
			ColorSpace:     res.Video.Matrix,
			AspectRatio:    res.Video.Aspect,
			VideoRange:     vr,
			VideoRangeType: vrt,
			IsDefault:      true,
		}}, ms.MediaStreams...)
		for i := range ms.MediaStreams {
			ms.MediaStreams[i].Index = i
		}
	}
	entry := sidecarMediaInfoEntry{MediaSourceInfo: ms}
	if len(res.ChapterList) > 0 {
		entry.Chapters = make([]sidecarChapter, 0, len(res.ChapterList))
		for _, ch := range res.ChapterList {
			entry.Chapters = append(entry.Chapters, sidecarChapter{
				StartPositionTicks: int64(math.Round(ch.Start * 1e7)),
				Name:               ch.Title,
			})
		}
	}
	return json.MarshalIndent([]sidecarMediaInfoEntry{entry}, "", "  ")
}

func writeSidecarMediaInfo(targetPath string, res mpv.ProbeResult) error {
	if targetPath == "" {
		return nil
	}
	// Never overwrite existing Emby / StrmAssistant JSON files.
	if _, err := os.Stat(targetPath); err == nil {
		return nil
	}
	data, err := probeToSidecarJSON(res)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(targetPath), 0o755); err != nil {
		return err
	}
	tmp := targetPath + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return err
	}
	if err := os.Rename(tmp, targetPath); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func probeCacheKey(serverID, p string) string {
	sid := strings.TrimSpace(serverID)
	if sid == "" {
		sid = "local"
	}
	clean := strings.TrimSpace(p)
	if sid == "local" && onThisPC(clean) {
		clean = filepath.Clean(clean)
		if runtime.GOOS == "windows" {
			clean = strings.ToLower(clean)
		}
	}
	return sid + "|" + clean
}

func (a *AppAPI) probeCacheFile(serverID, p string) (string, string) {
	key := probeCacheKey(serverID, p)
	sum := sha256.Sum256([]byte(key))
	name := hex.EncodeToString(sum[:16]) + ".json"
	return filepath.Join(a.store.DataDir, "mediainfo", name), key
}

func localFileStamp(p string) (size, modTime int64, ok bool) {
	if !onThisPC(p) {
		return 0, 0, false
	}
	fi, err := os.Stat(p)
	if err != nil || fi.IsDir() {
		return 0, 0, false
	}
	return fi.Size(), fi.ModTime().UnixNano(), true
}

func (a *AppAPI) readProbeCache(serverID, p string) (mpv.ProbeResult, bool) {
	if a.store == nil || a.store.DataDir == "" || p == "" {
		return mpv.ProbeResult{}, false
	}
	file, key := a.probeCacheFile(serverID, p)
	raw, err := os.ReadFile(file)
	if err != nil || len(raw) == 0 {
		return mpv.ProbeResult{}, false
	}
	var env cachedProbeEnvelope
	if json.Unmarshal(raw, &env) != nil || env.Key != key {
		return mpv.ProbeResult{}, false
	}
	if size, mod, ok := localFileStamp(p); ok {
		if (env.Size != 0 && env.Size != size) || (env.ModTime != 0 && env.ModTime != mod) {
			return mpv.ProbeResult{}, false
		}
	}
	if !probeHasContent(env.Probe) {
		return mpv.ProbeResult{}, false
	}
	if env.Probe.Report == nil {
		env.Probe.Report = reportFromProbe(env.Probe, p, mpv.PlayRequest{Path: p})
	}
	return env.Probe, true
}

func (a *AppAPI) writeProbeCache(serverID, p string, res mpv.ProbeResult) {
	if a.store == nil || a.store.DataDir == "" || p == "" || !probeHasContent(res) {
		return
	}
	file, key := a.probeCacheFile(serverID, p)
	env := cachedProbeEnvelope{
		Version: 1,
		Key:     key,
		Probe:   res,
	}
	if size, mod, ok := localFileStamp(p); ok {
		env.Size, env.ModTime = size, mod
	}
	data, err := json.Marshal(env)
	if err != nil {
		return
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return
	}
	tmp := file + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return
	}
	if err := os.Rename(tmp, file); err != nil {
		_ = os.Remove(tmp)
	}
}

func probeHasContent(r mpv.ProbeResult) bool {
	return r.DurationSec > 0 || len(r.Tracks) > 0 || r.Video != nil
}

// lookupRememberedMediaInfo checks sidecar *-mediainfo.json (in optional JSON
// root or beside the file) and MyPlayerGO's internal persistent probe cache.
func (a *AppAPI) lookupRememberedMediaInfo(serverID, p string) (mpv.ProbeResult, bool) {
	if p == "" {
		return mpv.ProbeResult{}, false
	}
	isLocal := (serverID == "" || serverID == "local") && onThisPC(p)
	mode, jsonDir, rootFolder := store.MediaInfoModeCache, "", ""
	if isLocal {
		mode, jsonDir, rootFolder = a.mediaInfoPolicyFor(p)
		if mode == store.MediaInfoModeOff {
			return mpv.ProbeResult{}, false
		}
		if res, ok := probeSidecarMediaInfo(p, jsonDir, rootFolder); ok {
			return res, true
		}
	}
	return a.readProbeCache(serverID, p)
}

// rememberMediaInfo persists probed or played media info to the internal cache
// and, when configured for the library, writes an Emby/StrmAssistant-compatible
// *-mediainfo.json sidecar (without ever overwriting existing sidecars).
func (a *AppAPI) rememberMediaInfo(serverID, p string, res mpv.ProbeResult) {
	if p == "" || !probeHasContent(res) {
		return
	}
	isLocal := (serverID == "" || serverID == "local") && onThisPC(p)
	if isLocal {
		mode, jsonDir, rootFolder := a.mediaInfoPolicyFor(p)
		if mode == store.MediaInfoModeOff {
			return
		}
		a.writeProbeCache("local", p, res)
		if mode == store.MediaInfoModePersist {
			target := sidecarWritePath(p, jsonDir, rootFolder)
			_ = writeSidecarMediaInfo(target, res)
		}
		return
	}
	a.writeProbeCache(serverID, p, res)
}

// rememberPlaybackMediaInfo captures MediaInfo passively during normal mpv
// playback so STRM/local/NAS videos remember their streams, HDR, duration and
// chapters with zero extra network requests.
func (a *AppAPI) rememberPlaybackMediaInfo(req mpv.PlayRequest, s mpv.LiveSnapshot) {
	stablePath := req.DisplayPath
	if stablePath == "" {
		stablePath = req.Path
	}
	if stablePath == "" || s.Duration <= 0 {
		return
	}
	// Never persist transient gateway or unmapped http URLs unless tied to a server/local path.
	serverID := req.ServerID
	if serverID == "" && onThisPC(stablePath) {
		serverID = "local"
	}
	if serverID == "" && strings.HasPrefix(strings.ToLower(stablePath), "http") {
		return
	}
	res := probeFromLiveSnapshot(stablePath, s)
	if !probeHasContent(res) {
		return
	}
	a.rememberMediaInfo(serverID, stablePath, res)
}

func probeFromLiveSnapshot(displayPath string, s mpv.LiveSnapshot) mpv.ProbeResult {
	ext := strings.TrimPrefix(strings.ToUpper(filepath.Ext(displayPath)), ".")
	if ext == "STRM" {
		ext = ""
	}
	res := mpv.ProbeResult{
		Format:      ext,
		DurationSec: s.Duration,
		BitrateMbps: s.BitrateMbps,
		Tracks:      make([]mpv.TrackInfo, 0, len(s.Tracks)),
		Metadata:    map[string]string{},
	}
	if size, _, ok := localFileStamp(displayPath); ok && !vfs.IsStrmFile(displayPath) {
		res.SizeBytes = size
	}
	for _, tr := range s.Tracks {
		if tr.External || tr.Made != "" || tr.Image {
			continue
		}
		res.Tracks = append(res.Tracks, tr)
	}
	if s.VideoWidth > 0 && s.VideoHeight > 0 {
		hdr := s.HdrFormat
		if hdr == "" {
			hdr = "SDR"
		}
		res.Video = &mpv.ProbeVideo{
			Codec:       strings.ToUpper(s.VideoCodec),
			Width:       s.VideoWidth,
			Height:      s.VideoHeight,
			FPS:         s.FPS,
			Primaries:   s.Primaries,
			Transfer:    s.Transfer,
			HdrFormat:   hdr,
			DoviProfile: s.DoviProfile,
			DoviEL:      s.DoviEL,
			MaxCll:      s.MaxCll,
			MaxFall:     s.MaxFall,
		}
	}
	if len(s.Chapters) > 0 {
		res.Chapters = len(s.Chapters)
		res.ChapterList = make([]mediainfo.Chapter, 0, len(s.Chapters))
		for _, ch := range s.Chapters {
			res.ChapterList = append(res.ChapterList, mediainfo.Chapter{
				Start: ch.Time,
				Title: ch.Title,
			})
		}
	}
	res.Report = reportFromProbe(res, displayPath, mpv.PlayRequest{Path: displayPath})
	return res
}

func cleanSidecarLang(lang string) string {
	lang = strings.TrimSpace(lang)
	if strings.EqualFold(lang, "und") {
		return ""
	}
	return lang
}

func sidecarTransfer(tr string) string {
	switch strings.ToLower(strings.TrimSpace(tr)) {
	case "smpte2084", "pq":
		return "PQ"
	case "arib-std-b67", "hlg":
		return "HLG"
	default:
		return tr
	}
}

func exportSidecarTransfer(tr string) string {
	switch strings.ToUpper(strings.TrimSpace(tr)) {
	case "PQ":
		return "smpte2084"
	case "HLG":
		return "arib-std-b67"
	default:
		return tr
	}
}

func exportSidecarHDR(hdr string) (videoRange, videoRangeType string) {
	u := strings.ToUpper(strings.TrimSpace(hdr))
	switch {
	case strings.HasPrefix(u, "DV"), strings.Contains(u, "DOVI"):
		return "HDR", "DOVI"
	case strings.Contains(u, "HDR10+"), strings.Contains(u, "HDR10PLUS"):
		return "HDR", "HDR10Plus"
	case strings.Contains(u, "HLG"):
		return "HDR", "HLG"
	case strings.Contains(u, "HDR"):
		return "HDR", "HDR10"
	default:
		return "SDR", "SDR"
	}
}

func sidecarHDRFormat(st sidecarMediaStream) string {
	for _, raw := range []string{st.VideoRangeType, st.VideoRange} {
		v := strings.ToUpper(strings.TrimSpace(raw))
		switch {
		case strings.Contains(v, "DOVI"):
			return "DV"
		case strings.Contains(v, "HDR10PLUS"), strings.Contains(v, "HDR10+"):
			return "HDR10+"
		case strings.Contains(v, "HLG"):
			return "HLG"
		case strings.Contains(v, "HDR"):
			return "HDR10"
		}
	}
	switch strings.ToLower(strings.TrimSpace(st.ColorTransfer)) {
	case "smpte2084", "pq":
		return "HDR10"
	case "arib-std-b67", "hlg":
		return "HLG"
	}
	return "SDR"
}

// ProbeMediaFast reads local sidecar *-mediainfo.json or MyPlayerGO's remembered
// MediaInfo cache in <1ms without hitting remote cloud streams. For uncached
// .strm files or libraries in "restore" mode it returns empty without network I/O;
// for normal local files it falls back to ProbeMedia.
func (a *AppAPI) ProbeMediaFast(serverID, p string) (mpv.ProbeResult, error) {
	if res, ok := a.lookupRememberedMediaInfo(serverID, p); ok {
		return res, nil
	}
	if (serverID == "" || serverID == "local") && onThisPC(p) {
		mode, _, _ := a.mediaInfoPolicyFor(p)
		if mode == store.MediaInfoModeRestore || vfs.IsStrmFile(p) {
			return mpv.ProbeResult{}, nil
		}
	}
	return a.ProbeMedia(serverID, p)
}
