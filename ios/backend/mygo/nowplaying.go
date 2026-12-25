package mygo

import "time"

// The system's media controls. The iOS app has its own (the player's
// MPNowPlayingInfoCenter), so these do nothing.

type NowPlayingModule struct{}

var NowPlaying = &NowPlayingModule{}

type MediaCommand uint32

const (
	MediaPlay MediaCommand = 1 << iota
	MediaPause
	MediaStop
	MediaNext
	MediaPrevious
	MediaSeek
)

type PlaybackState int

const (
	PlaybackPlaying PlaybackState = iota
	PlaybackPaused
	PlaybackStopped
)

type NowPlayingInfo struct {
	Title, Artist, Album string
	Artists              []string
	Artwork              []byte
	Duration, Position   time.Duration
	Rate                 float64
	State                PlaybackState
	Commands             MediaCommand
}

func (*NowPlayingModule) Set(NowPlayingInfo) {}
func (*NowPlayingModule) Clear()             {}

func (*NowPlayingModule) OnCommand(func(MediaCommand, time.Duration)) (off func()) {
	return func() {}
}
