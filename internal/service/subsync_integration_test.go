//go:build windows

package service

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/WhiteBr1ck/MyPlayerGO/internal/fonts"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/mpv"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/store"
	"github.com/WhiteBr1ck/MyPlayerGO/internal/subsync"
)

func TestSubSyncPlayerIntegration(t *testing.T) {
	portable := os.Getenv("MPG_SUBSYNC_PORTABLE")
	fixture := os.Getenv("MPG_SUBSYNC_FIXTURE")
	if portable == "" || fixture == "" {
		t.Skip("run scripts/test-subtitle-sync.ps1 -WithLapse -WithPlayer with the portable build and mpv")
	}
	data := filepath.Join(t.TempDir(), "data")
	dir := subsync.Dir(data)
	if err := os.CopyFS(dir, os.DirFS(os.Getenv("MPG_SUBSYNC_ENGINE"))); err != nil {
		t.Fatal(err)
	}
	st := store.NewManagerAt(portable, data)
	controller := mpv.NewController(portable, st, fonts.NewIndexer(filepath.Join(data, "fonts")))
	app := &AppAPI{store: st, mpv: controller}
	app.syncExtensions()
	input := filepath.Join(fixture, "中文字幕.srt")
	for _, tc := range []struct {
		name, media       string
		embedded, network bool
	}{
		{"external SRT", "Speech fixture.wav", false, false},
		{"embedded SRT and selected second audio track", "Bilingual track fixture.mkv", true, false},
		// Its own subtitle has no index (ffmpeg writes none), so a file is used.
		{"a film on the network", "Bilingual track fixture.mkv", false, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			media := filepath.Join(fixture, tc.media)
			if tc.network {
				web := httptest.NewServer(http.FileServer(http.Dir(fixture)))
				defer web.Close()
				media = web.URL + "/" + url.PathEscape(tc.media)
			}
			controller.MuteNextLaunch(true)
			if _, err := controller.Launch(mpv.PlayRequest{Path: media}, 0); err != nil {
				t.Fatal(err)
			}
			defer controller.Stop()
			wait := func(description string, ok func() bool) {
				t.Helper()
				deadline := time.Now().Add(8 * time.Second)
				for !ok() {
					if time.Now().After(deadline) {
						t.Fatalf("timed out waiting for %s; state: %+v", description, app.SubSyncGet())
					}
					time.Sleep(30 * time.Millisecond)
				}
			}
			wait("audio track", func() bool {
				s := controller.Snapshot()
				return s.Running && !s.Loading && s.Duration > 0 && s.AudioID > 0
			})
			if tc.embedded || tc.network {
				var audioID, subID int
				for _, track := range controller.Snapshot().Tracks {
					if track.Type == "audio" && track.Lang == os.Getenv("MPG_SUBSYNC_AUDIO_LANGUAGE") {
						audioID = track.ID
					}
					if track.Type == "sub" {
						subID = track.ID
					}
				}
				if audioID == 0 || subID == 0 {
					t.Fatal("missing reference audio track or embedded subtitle")
				}
				if err := controller.SetTrack("audio", audioID); err != nil {
					t.Fatal(err)
				}
				if tc.network {
					_, err := controller.ShowSubtitleFile(input, "Original", false)
					subID = 0
					if err != nil {
						t.Fatal(err)
					}
				} else if err := controller.SetTrack("sub", subID); err != nil {
					t.Fatal(err)
				}
				wait("reference audio track selected", func() bool { return controller.Snapshot().AudioID == audioID })
			} else if _, err := controller.ShowSubtitleFile(input, "Original", false); err != nil {
				t.Fatal(err)
			}
			original := func() bool {
				src, ok := controller.SubtitleSource()
				if tc.embedded {
					return ok && src.File == "" && src.Nth == 1
				}
				return ok && src.File == input
			}
			wait("original subtitle", original)
			if err := app.SubSyncStart(true); err != nil {
				t.Fatal(err)
			}
			wait("finished subtitle sync", func() bool { return app.SubSyncGet().Phase != "running" })
			if state := app.SubSyncGet(); state.Phase != "done" {
				t.Fatalf("unexpected completion: %+v", state)
			}
			wait("synced subtitle selected", func() bool {
				src, ok := controller.SubtitleSource()
				return ok && filepath.Dir(src.File) == filepath.Join(data, "subtitle-sync")
			})
			if err := app.SubSyncRestore(); err != nil {
				t.Fatal(err)
			}
			wait("original subtitle restored", original)
		})
	}
}
