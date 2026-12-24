# PlayerEngine

The player behind a protocol of our own. The app imports `PlayerEngine` and never AetherEngine.

```swift
let engine: any PlaybackEngine = try AetherPlaybackEngine()   // one for the life of the app
let engine: any PlaybackEngine = FakePlaybackEngine()         // previews and UI tests: a clock, tracks, chapters, subtitles

var r = PlaybackRequest(source: .bytes(source, name: "Film.mkv"), title: "Film", startPosition: 347)
r.audio = .languages(["ja", "en"])
r.subtitle = .track(3)
do { try await engine.load(r) }
catch is CancellationError {}                 // another load or stop came in between: no failure
catch let failure as PlaybackFailure { … }    // also in engine.state; word failure.code
```

## Showing it

- `PlayerSurface(engine:)` is the picture. It is transparent until there is one, then it fades in: put the poster or black behind it.
- Everything is observed. `timeline` (time, five times a second), `subtitles` / `secondarySubtitles` and `statistics` (once a second) are objects of their own: read them only in the views that show them.
- `state` says what happens, `wantsToPlay` what the play button shows.
- `subtitles.visible` is what belongs on the screen now, with the delay counted in. `SubtitleContent` is `.text` (runs with styling), `.picture` (`rect(in:videoSize:)` says where) or, with `keepsASSMarkup`, `.ass` (the raw event; `plain` without a renderer), with `assHeader`, `engine.attachedFonts` and `engine.subtitleTime` for libass.
- Scrubbing: `beginScrub()`, `moveScrub(to:)`, `await endScrub(commit:)`. `ScrubStillView(engine:)` shows the still. `engine.thumbnails.still(at:)` gives one for any position.

## Types

| Type | What |
| --- | --- |
| `ByteSource`, `DiscFolder` | What the app implements over the backend. Rules are at the protocol. `FileByteSource`, `LocalDiscFolder` for local files. |
| `MediaSource`, `PlaybackRequest` | What to open and how. |
| `PlaybackEngine` | The player. |
| `MediaProbe` | What a file is, without playing it: `try await MediaProbe.details(of: source)` gives `MediaDetails`. |
| `PlaybackState`, `PlaybackFailure` | What it does; why it failed. No text for users. |
| `MediaDetails` | What the file is. |
| `PlaybackStatistics` | What is really done with it. nil and `unknown` mean just that. |

## The app has to

- call `willBackground()` / `didForeground()` with the scene, and declare the `audio` background mode;
- leave `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` alone: the player publishes `nowPlaying` and takes the commands; `onRemoteCommand` sees each one first.

## Dual layer

`FELHandling.available` is what this build can do. `.dualLayer` is only in it when the build ran with `MPG_DUAL_LAYER=1` in its environment.

## Good to know

- All times (chapters, cues, stills, keyframes) are on the axis of `timeline.position`, which starts at 0 whatever timestamps the file has.
- `seek` returns when the picture is there: true, or false when another seek came first or it couldn't. `play()` and `seek` also work after the end and after a failure: the film is opened again.
- `title` of a track is the file's own, empty where it has none: the names AetherEngine makes up ("ENG (aac)", "Track 1 (ac3)") don't come through.
- Track ids are the same every time a file is opened. Ids of added subtitle files are not: remember their address or name.
- A new film starts at `PlaybackRequest.rate`. Volume, mute and aspect stay as they are.
- `rateRange` ends at 4 when AVPlayer plays the film, at 2 when it is decoded here, at 3 for sound alone.
- `removeSubtitle` only takes files, not tracks of the film.
- `reloadSubtitle` reads an added file again after it has changed (a translation that grows). Its old lines stay until the new ones are there, for 3 seconds at most; the track gets another id.
- `AetherPlaybackEngine.logHandler` gets the engine's log; `hideInLog(_:)` takes a password out of it.
- 10-bit AV1 fails in the simulator with `.simulatorCannotDecode`: it would crash it.
- A local film is read as bytes, not by its address: by its address the engine takes an MP4 with a disc's mark somewhere inside for a disc.
- `MediaProbe` reads a source for itself and closes it; it ends within a moment when its task is cancelled. Its `Limits` (96 MB, 12 s) end the reading, not the answer: what is known by then counts. It says Dolby Vision with profile and layer, HDR10+, Atmos and DTS:X; the level of Dolby Vision and interlacing only show in playback. Don't run it while a film opens or buffers.
- `stop()` closes the source. A `ByteSource` is for one `load`; `reload()` and everything the player does by itself reuse it.

## Tests

`Tests/make-clips.sh` makes the clips (once, 90 MB, outside the repository). Then `xcodebuild test -scheme PlayerEngine -destination 'platform=iOS Simulator,name=…'`. Without the clips the tests that need them are skipped.

## Changes

- First version.
- `SubtitleCue.start` and `end`, and `subtitleTime`, are on the axis of the position. They were on the file's own, which differs for TS.
- `setRemoteQueue` takes `@Sendable` closures.
- `seek` waits for the landing also while the film still loads.
- `MediaProbe`.
