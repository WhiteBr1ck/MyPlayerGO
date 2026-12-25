# iOS: where the work stands

Kept current so that it can go on in a new session. Rules: [DESIGN.md](DESIGN.md).

## Decisions and reasons

| Decision | Why |
| --- | --- |
| Our own Xcode project with Xcode's synchronized folders | mygo's iOS host is built with `swiftc` around a web page and has no project; we need SwiftPM packages, signing, a scheme for tests. New files belong to the app without touching the project file, so several people can work at once. |
| The Go backend is a C archive (`ios/backend`), a Go module of its own with `replace github.com/egoist/mygo => ./mygo` | The whole of `internal/service` compiles unchanged: the stand-in turns mygo's events into callbacks and makes windows and dialogs do nothing. No change for Windows and macOS. A module below the repository's path may import `internal/…`. |
| Shared Go code: a few tiny changes (a build tag in `winx_darwin.go`, the block cache's size became a variable), the rest are files with `_ios.go` or a build tag | `GOOS=ios` also takes `_darwin.go` files; AppKit isn't there. |
| `mpv.Controller` stays, connected to the Swift player by an in-process pipe that speaks mpv's IPC (`internal/mpv/host_ios.go`) | History, progress on servers, skipping intros, live comments, subtitle translation, live reconnects and downloads all talk to the controller. This way they work as they are. |
| Swift calls are generated from the Go types (`tools/genswift`) | 170 calls, 120 types, checked by both compilers. |
| Files of shares (SMB, NFS, SFTP, FTP, WebDAV): bytes straight from Go into the engine's `IOReader`, no HTTP | One copy less, real cancelling, read-ahead in Go (measured 880 MB/s with 5 ms per block of latency), shared block cache and disk cache. |
| WebDAV through Go as well, not as an address | Its sign-in, redirects to cloud drives, self-signed certificates and user agent rules are in the Go client; and the disk cache works. |
| Emby, Jellyfin, Plex: the address goes to the engine with its headers | They answer ranges; the engine's own reader is made for that. Only with 忽略证书错误 on do the bytes go through Go, which knows that server's rule. |
| The gateway serves pictures and subtitle files only | Never the film. |
| After a return from the background the gateway is checked and opened again on its address, the engine reloads at the position if the clock doesn't go on | iOS ends the sockets of suspended apps (AetherEngine #1372, #1373). |
| AetherEngine 7.85.0, exact, unpatched; trait `DolbyVisionFelCurves` | See `Packages/PlayerEngine/API.md`. |
| libass in a dynamic framework with FreeType, HarfBuzz and FriBidi | FriBidi is LGPL. |
| Passwords stay in the backend's data file, inside the app's sandbox with iOS's data protection | As on the desktop, but encrypted by the system while the phone is locked after a restart, and no other app can read it. A Keychain key around the file is open. |
| 网盘 left out | It runs OpenList as a program; iOS starts none. |

## Done, and how it was tested

(kept below, newest last)

- Backend in the app, typed calls, events: unit tests.
- SMB, WebDAV, NFS, SFTP, FTP: listed, read and played in the simulator, about 1.1 s from the tap to a moving picture (1080p H.264, servers on this Mac).
- Seeks: 20 in the app at most 0.05 s; 200 per container in the engine's tests, 0 wrong.
- A server that vanishes while playing: an error in plain words after 39 s (SMB tries again for a while by itself), playing goes on after 重试 once it is back.
- Dolby Vision Profile 5, 7 MEL, 7 FEL, 8.1, 8.4, HDR10+, HLG: named correctly in the simulator. How they look: 待真机.
- libass: drawings, movement, karaoke; 20 ms a frame for 30 turning, blurred lines in a debug build.
- Sources: adding by hand, testing, browsing: UI tests.
- Unsigned IPA: arm64, checked by `scripts/build-ipa.sh`.
- 50 films opened and closed through the whole chain: 192 MB after ten, 194 MB after fifty, no reader left behind.
- Emby 4.10 and Jellyfin 12: details of every film of the lab read.
- Disk cache (2 GB by default), read-ahead, the next film's start read in the last minute: Go tests; by hand.
- Downloads, going on in the background with iOS's own progress (`BGContinuedProcessingTask`): the queue is tested by the desktop's tests, the background part is 待真机.
- Design kit, shell, settings; player; library: see the reports in the commits.

## Review of the core (22 December), worked in

A fresh reviewer found 12 things; all are fixed. What was tested:

- A film no longer gets the position of the one before it, a closed one doesn't start, songs aren't skipped, 重试 and 从头播放 start at the right place: `ios/Tests/SwitchingTests.swift`, 11 tests, with the fake and the real engine.
- Dead connections after a change of network or a suspension are dropped: a waiting read goes on within 0.25 s on SMB, WebDAV, SFTP and NFS (`internal/vfs/hostdrop_lab_test.go`; before: 30 s, or for ever). FTP isn't in that test.
- A cache file whose map was lost is used again: Go test.
- By reading and compiling only, 待真机: files from the Files app opened again later, downloads going on after iOS stopped them, the hint at the local network permission, Plex sign-in after leaving the app, no playing on by itself after locking, no iCloud backup of downloads, a device id of its own at Jellyfin and Emby (the desktop versions share one name per system, so two PCs of one account may sign each other out: not touched).
- After the changes: whole chain, 50 films opened and closed (277 MB after ten, 292 MB after fifty, in one process with the HDR tests before it), all Go tests, `go vet` for the three desktop targets.

Left as it is: without a change of network a silent SFTP server can hold a read for longer than the 30 s watchdog, because closing waits for the server (`sftpConn.Close`, shared code).

## Second round on player, shell, sources, downloads, settings (22 December), done

A fresh reviewer went through every screen and through what was built but never tried.

- Tried and working in the simulator: keyboard (except Esc), pinch, hold and slide for speed, changing channels, rewinding live TV, a channel that drops, screenshot with its permission, shuffle and repeat, 弹幕, an online subtitle, translation, a link by hand, turning with a card open, a second film while one is minimised, downloads over a restart. 30 minutes with 278 random moves: memory steady around 640 MB (before the last fixes).
- Only partly shown: two-finger tap, sleep timer, brightness and volume swipes, a file from another app.
- Not proven: Esc (the test tool doesn't deliver it), pointer, VoiceOver's reading order; the audit finds three elements without a name in the player.
- The picture can be fitted or filled, nothing else (no stretching, no forced ratio).
- ASS: long lines without spaces wrap (libunibreak), spoken lines only.
- Subtitle translation: a line whose words change under the same id is drawn anew, the card says when it is done, no empty frames at a refresh.

## Library, second round (22 December, evening)

A second author went through home, library, pages and search, tried what was only built, and repaired it. New: `MediaProbe` in the package and `FileDetails` in the app: a file's page says what the file is (Dolby Vision with profile and layer, HDR10+, Atmos, DTS:X, every track), read from its first bytes in some 10 to 60 ms over SMB, 0.6 s for a disc image; kept in the caches folder; never beside a film that opens or buffers.

Good to know:

- A server that is away: `ScanAllSources` returns nothing for it and says so only in the server's status. `LibraryStore` keeps its films, over a start too. THE DESKTOP EMPTIES ITS LIBRARY (and its cache) IN THIS CASE.
- Emby doesn't send the folder of a disc (404) and calls an image `video/iso`; the app asks for `stream.iso`, then it plays as a disc.
- In menus a `Picker` makes two rows of a two-line label: `MenuOption` instead. Pickers of photos and files hung on a `Section` of a form never open: hang them on a row.
- SwiftUI's navigation controller ignores the style of its bar for the status bar: `lightStatusBar()` teaches it UIKit's rule.
- 移除匹配 writes the file's own name down as the user's own data: nothing else keeps the automatic matching away.
- `LibraryTests/testDownloadButton` takes four to eight minutes: the backend tries that long before it gives up.

## Before the first phone (22 December, late)

- The owner tests on the iPhone: only what gets in the way of that is repaired now, the rest is under Open.
- Films get there over the cable: `scripts/copy-films.sh`. Folders in the app's documents are offered in 添加媒体来源; tested in the simulator with playing, a restart and a new installation (`SourcesTests/testFilmsFromTheCable`). `devicectl` itself has never run against a phone.
- `scripts/install-iphone.sh` says which commit it builds, and which changes aren't committed.
- Search has a row of scopes of its own: the system's lies on the results when the word wasn't typed (iOS 27.2).
- The test lab ends with the session that started it: `testlab/lab.sh start` again.

### The full run of 23 December (tests and texts only changed after it)

- Unit tests 74 of 74. Engine package 52 of 52 (before a change to local files). Go: all tests, `go vet` for the three desktop targets, and the shared Go code hasn't changed since. The iOS-only Go tests pass but for `TestManualCheckOnlyReports`, which looks for a Windows or Mac installer.
- Interface: live TV 7, player 23, sources, launch and local accounts 5, iPad keyboard 3: all passed. Library 26 of 30; of the four, `testTracksChosenBeforePlaying` passed twice when repeated, the audit lacked its folder and passed with it, `testMatchFilmRestored` had another test between it and the one it follows (renamed), `testMatchShowByHand` see below.
- Accounts: `testlab/sync-test.sh` on WebDAV, all checks right.

## First test on the iPhone 17 Pro Max, iOS 27.2 (23 December)

- Installed over the cable with `install-iphone.sh`, films with `copy-films.sh`. The owner played H.264, HEVC 4K60, Dolby Vision 5, 8.1 and 7 FEL, HDR10+ and HLG and reported no fault with them.
- Picture in picture closed at once: the engine's switch for background playback is for the small window too, and 后台播放声音 is off by default. Now it is on while the window is (`allowBackground`). Back in the app the picture returns to its place if leaving had made it small. `PlayerExtrasTests/testPictureInPicture`, iPad simulator only.

### The owner's list after the first round (23 December), done

- Tabs without names, a tab 文件 for file servers, folders and downloads, our own app icon, picture in picture on leaving off by default, no switch for less motion, the search field of a folder stays, the gauge's needle upright.
- Sync never ran on the phone: an installation ended the app while a cloud account was being added, which left it without the server its folder is on. `HostRestoreSyncServer` takes the server from the other account, at the start and when the account is chosen. `AccountTests/testPhoneAddsAsNew` covers the way there.
- Turning, the flight between player and bar, closing the bar: `BarTests`. While the phone turned, positions that trembled by parts of a point were written into the state and the player was laid out again for seconds: geometry goes in whole points now.
- In landscape the test tool reads the screen slowly (seconds); without it there is no pause.
- Wireless: `devicectl` reaches the phone over the same Wi-Fi without the cable once it was paired.

### The owner's second list (23 December)

Seen in the simulator; what only the phone can show is marked.

- Pages: 主页 shows one media library with a switch, and a hero that goes round; 我的 has history, favourites, downloads (with what loads now) and pinned folders, in an order of one's own; 媒体库 has every server and folder.
- UIKit now: the tabs, the iPad's sidebar and the bar of the small player (`ShellTabs`), the lists (`KitList`), the hero (`HeroStage`). The pages inside a tab are still SwiftUI's `NavigationStack`.
- A row is held and moved (`KitList.carry`). Until 23 December it couldn't be: a plain `UICollectionView` has no gesture for it, only `UICollectionViewController` brings one. `BarTests/testDragRowAndAddSheet`.
- Icons: outlined, filled only for what is chosen or on. The outline of the house is cut from the filled one, without the door.
- Folders: size, length and date; formats behind 设置 › 外观 › 文件列表显示画质标签, off by default. The search field is a part of the page.
- Player: made small it pauses (or goes on, or closes: a setting); ring on its button, speed at the upper right, Apple's turning icon, no glass under the title; another episode takes the page's place.
- Settings: the tab bar may stay while scrolling.
- 待真机: the volume line with the phone's buttons, the network speed over a real network, the hero's motion, turning, the title over a bright picture.

Good to know about `UITabBarController` (iOS 27.2): every tab at the root needs a view controller, a group too, or `setTabs` throws; a group shows its own controller and not the one of the tab chosen in it, so `GroupHost` holds the pages of the servers and folders; choosing a tab that was just removed throws; a tab that is touched again asks `shouldSelectTab` and does nothing by itself when its controller isn't a `UINavigationController`; content of the accessory keeps the safe area of the screen's edge when the bar is small, so `MiniBar` ignores it.

### The owner's third list (23 December)

`UITests/WishTests` goes through it.

- The line of time: letting go gives the player back at once. It used to wait for the engine's jump, on a slow net for many seconds, with the buttons and the ring hidden (`PlayerUI.landing` is where the line stands meanwhile). The still shows once there is one, never as a black box; one that is still being read is given up when the finger lets go.
- Waiting: the ring stands alone in the middle of the screen, the play button goes. Jumps count as waiting too.
- The net's speed is an island of its own and stays at 0. It is the mean of 3 s, of 12 s while the film waits: whole blocks are counted, and on a slow net one takes seconds. Only for films that don't lie on the phone, and with 播放时显示网速 on.
- The chapter's name has no bed any more: in the glass style the bed lay over the words. A tap on the time at the end changes between what is left and the whole length.
- Gestures: a page of their own with a picture of the player (`GestureSettings`, `Gestures` in `Preferences`): double tap and slide for each part of the screen, seeking, holding, two fingers, how wide and how fast. As they come: left brightness, right volume, double tap pauses everywhere, holding is 2x (3x until the list below).
- Home: the hero has the media server's suggestions, without what is being watched; without a media server films of the folders, others each day.
- Pages measure themselves from the whole screen (`GeometryProxy.pageSize`): their pictures changed height as the small player came and went.
- 我的 (`KitBoard`, UIKit): pinned folders first, then history, favourites and downloads as shelves. The pins are the desktop's sidebar pins (`SavePins`) and go along with the account; the phone's own from before are taken over once.
- People: a file's actor opens a page too. Every media server is asked for the name, and the matched files are on it. A server's film opened from the history opens its page on the server, not the one for files.
- Another episode comes into the open page (`Router.now`, `Exchange`): the picture stays, the words slide, the page goes to its top.

### Three features of the desktop, and six faults the owner found (23 December)

- 观影票根 and 票夹 (`Features/Tickets`): a pass near the end of a film or on leaving it, painted as the desktop paints it, with stars, a line of one's own, colours, sharing. `TicketTests`.
- 服务器测速 (`SpeedTestSheet`), and the home in three styles (`Preferences.homeStyle`).
- Speed: 2x at most for films, 3x for music. Beyond 2 AVPlayer shows keyframes alone on the phone; the engine's authors stop at 2 for that reason, and we went past them. The simulator never showed it. A stored 3x becomes 2x.
- The small player goes with a swipe to either side.
- The page first: files in folders, 继续观看 and the history open their page; the mark on the picture plays. `PageFirstTests`.
- Subtitle files a media server has beside a film: `internal/vfs/hostsubs.go`, for iOS alone, through the gateway (`/host/sub/`), so that the token stays inside. On the film's page and in the player. Not VobSub, which is two files. The desktop has nothing for it.
- 媒体信息 without playing: in the menus of files, films, history and pages (`MediaInfoSheet`).
- The home halted for up to 0.6 s (simulator) when the hero or a new row came back into view: SwiftUI's lazy stack made them anew each time. The home and a server's page are `KitBoard` now; its rows live as long as the page, are made ahead while nothing moves, and every height is known before. `-meter -roll` lets the app roll its home by itself and writes `Documents/meter.txt`: old and new in turns, twice each, in the simulator: 22 and 20 late frames, 4.1 and 3.4 s together, the worst 0.6 s, before; 1 and 6, 0.03 and 0.2 s together, the worst 33 ms, after.
- Good to know about `UICollectionView` (iOS 27.2): cells that tell their own height while the page moves can end in "stuck in a recursive layout loop", which ends the app (87 and 87.33 in turns). Content of a cell near the screen's edge moves out of the safe area by itself: `ignoresSafeArea`.
- 待真机: 2x and the smoothness of the home on the phone, the swipe.

### The owner's list of 24 December

- The hero of the home and of a server melts into the page, light or dark: the picture goes out of focus by and by (`Haze`) and over into the page's own ground (`HeroCell.melt`); words and buttons take the page's colours, and white or grey lettering is turned round on a light page (`Lettering`).
- Pictures of our own matching: a wide card has the film's lettering on it, as media servers have it in theirs (`Artwork.logo`); one of quite another shape than its place stands whole on itself out of focus (`RemoteImage.adapts`); the hero fetches the large picture.
- Folders: the page's ground is there before its content (`wholePage`), it used to open from the middle; the search field is a real one of the system in the page (`PageSearch`; in the navigation bar it slid in without its bed, which came at the end like a flash); holding a folder or a film offers 测速.
- Soft edges at the top and bottom of every list of ours (`softEdges`): SwiftUI's `scrollEdgeEffectStyle` doesn't reach them.
- The small player's bed goes together with its content (`MiniPlace.leave`).
- The test films on the phone are gone. `devicectl device copy to … --remove-existing-content` empties the app's whole container and not the folder named: never use it on a phone.
- Waiting: the home and a server's page show the places of what comes, in the same board and with the same sizes as the real rows (`BoardRow(waiting:)`, `HeroBones`), and the content fades in there. The layout inside that fade must not be animated: cards and the hero's picture grew out of a corner. Seen frame by frame with a hanging Jellyfin, with and without 继续观看, light and dark.
- Found on the way: after folding or turning the hero could be blank (the cell that came had been placed far away and nobody placed it again); cards beside a bar at the side lay over the one before them, because `ignoresSafeArea` doesn't hold in a hosted cell (`ShelfView` puts them at the cell's corner).
- The HDR mark: plain words below the buttons at the upper right, for 2.6 s.
- Many requests to one Jellyfin or Emby at the same time share one sign-in: each new sign-in ended the token of the one before. Since v0.1.0 that is main's own (`mbSignIn`).

## iPhone Duo (24 December)

`UITests/DuoTests` opens, folds and turns the simulator by itself: it offers the input service that the simulated hinge listens to, as Device Hub does. Only on a simulator of that model, elsewhere the tests are skipped.

- What was wrong before: closing the phone on a table with the player open never came to an end (a layout that moved what it was measured by), cards wider than the outer screen, music cut off on it, the inner screen kept on its side after a film had been turned.
- `requestGeometryUpdate` on the outer screen also holds the inner one, however the phone is held then (iOS 27.2). There the supported orientations alone turn the film.
- The home and a server's page (`KitBoard`, `HeroStage`): the picture goes under the side bar, the words and the dots keep to the half before the fold, tiles stand in even columns. Their words are laid out again when the page's shape changes (`HeroStage.Look`); before, turning any phone left them with the old margins.
- Seen in `DuoTests`: the player, its cards, music, the home, a server's page, folders and a sheet in every pose; the wall, a film, live TV, 我的, settings and matching closed, open, like a book and upright, in English and dark.
- 待真机: Split View on both sides, Picture in Picture docked above, the inner camera while it is on, how folding feels while a film plays.

## The code of v0.1.0

- Sign-in: main's is kept. It lacks one case: everybody who waited for a sign-in that failed tries again for himself, one after the other (12 requests, 12 wrong passwords, 12 timeouts). On iOS they take its answer (`internal/vfs/hostlogin.go`, two lines in `mbSignIn`); on the desktop nothing is changed.
- Gone, because main has it: our `embyid_*.go` and the older `hostlogin.go`.
- A server's home comes in parts (`MediaServers.refresh`, `fill`, `refreshContinue`): the top, then the newest of the other libraries and the sizes; after playing only 继续观看 and 接下来. `Tests/ServerTests.testHomeComesWhole`.
- The server hears of a pause, of going on and of the end at once; the device is called iPhone or iPad with an id of its own (`UITests/LibraryTests.testServerHearsOfPause`, against Jellyfin's own `/Sessions`). Streams carry the app's name (`HostMedia.headers`).
- Subtitles beside a film on a server: the app's own way stays (`HostSideSubtitles`); main's `addServerSubs` belongs to `PlayMedia`, which iOS doesn't use. Downloads take main's.
- The backend's playlist isn't used, the queue is the app's; `HostSetQueue` tells it only whether something follows, for skipping the credits.
- New in the app: 自定义数据源, 自动播放下一个, 歌曲播完后, comments from ASS files and from files next to the film; 移除匹配 is the backend's `MetaCancel`.
- A whole show matched by hand made its page wait for every episode, one after the other. The page goes after the first, the others follow, four at a time.
- Not in the app: volume leveling, A-B loop, the player's keys, the subtitle sync (its engine is a program of its own), the desktop's playlist card, the agent's remote control.

- The release is stripped of its debug map: it named every folder of the Mac it was built on, with the account's name. `scripts/build-ipa.sh` now refuses an app with the home folder or that name in it. The Go part has the app's own version (`MARKETING_VERSION`).

## 抽片 and the film's page (24 December, the owner's wishes)

- 抽片 (`Features/Home/FilmPull.swift`): pulling the home down draws a strip of film with posters of the library out of the top; let go, it runs and stops at one, unseen ones first: play, its page, or again. The pull refreshes, too. The strip is moved by a display link; `KitBoard.film` hands it the finger. VoiceOver has both as actions of the page. `LookTests.testFilmPull`.
- The film's page begins at the leading edge, on a phone, too; only an album stands in the middle under its cover (`DetailLayout.centered`). 播放 and the round buttons stand in one line (`ActionRow`), 从头播放 is in the menu. Version, sound and subtitles are icons in the badges' line (`SpecRow`), filled once something was chosen. The ratings are under the title, each behind a mark drawn in one tone (`ScoreMark`). Facts two by two. Media information is one panel of four lines however many tracks there are; a press shows them all (`MediaInfoSection`). `LookTests.testDetailPage`.
- Ratings are the server's or the match's own and the critics'. IMDb's (from its daily file) and Bangumi's were tried and left out.
- 播放 stands still from the first moment: the places of picture, title, facts and ratings are kept while a match is looked for (`awaitsArt`, `LookTests.testPlayStandsStill`). The page follows only whether matching runs (`MetaStore.isRunning`), not each film that is matched: drawn anew, an open menu lost the finger.
- Lettering: a title in words isn't replaced by its lettering any more while one looks at it. The place stays empty for up to 2.5 s; after that the words come and stay for this visit (`TitleLogo`).

## 欢迎引导 (24 December)

`Features/Guide`, after the desktop's `Onboarding.tsx`: 欢迎, 外观, 账户, 添加媒体服务器, 准备就绪. `UITests/GuideTests`, `testlab/guide-test.sh` for signing in to a cloud account.

- It comes while the backend says `onboarding: pending`. Versions before it left "pending" behind on every phone: who has data and never saw the guide is marked done (`Guide.begin`); one that was broken off comes again (`guideBegan` in UserDefaults).
- The app's own pages are made behind the last step, so that no empty home shows; until then only the guide exists.
- The steps lie in a scroll view of UIKit (`GuidePager`): SwiftUI's paging one stands between two pages after the phone was turned (iOS 27.2).
- Good to know: for some tenths of a second around the end of a sheet the simulator's screen shows nothing new though the app goes on drawing; a movement begun then is lost. What was added in a sheet comes 0.4 s after `onDismiss`.
- A server that was added doesn't lead on by itself, as on the desktop: another one can follow. An account does.
- 待真机: how the swipe feels, the moment after a sheet, VoiceOver's reading order.

## On main for v0.2.0 (25 December)

- `ios/backend/mygo/nowplaying.go` stands in for mygo's media controls, which main uses on Windows; `winx_ios.go` got `SmoothPage`. `golang.org/x/net` came in with main's proxy package.
- Main's network proxy setting: iOS has no page for it and follows the phone. `start.go` takes back what a desktop's configuration brought along, the import too.
- Traditional Chinese: a PC of the same account can set it. The app's screens are in Simplified Chinese then (`Language.Code(setting:)`), and the setting stays the PC's; film data and the backend's own messages are in Traditional.
- 翻译字幕 goes into the interface's language until another is chosen, as in main.
- Pictures are in `Listing.images`, never among the entries (`ServerTests.testPicturesStayOut`). Not in the app: pictures, stills, live subtitles, lyrics, the desktop's page of extensions.
- Data of v0.1.0 (schema 19) opened by this version in a simulator: servers, history, watched, matches, the translation's data and the moved download folder are all there, schema 20.

- FTP after a change of network or a suspension: the pool kept its idle, closed connections, and a folder that got two of them said that the connection failed. They leave the pool at once now (`hostdrop.go`, `TestDropConnectionsFTP`).
- `LookTests.testPlayStandsStill`, `LibraryTests.testOtherAddresses` and `testMatchShowByHand` need Bangumi: while it doesn't answer, a file's search ends after some 17 s without a match, as in v0.1.0. The unit tests take the lab's SMB away for a while: never run them beside the UI tests.

## Caught up with 0.2.0 (`ios-v0.2.1`, 25 December)

- Traditional Chinese (Taiwan) is the third column of every table: the desktop's words come from `zh-TW.ts` by `gen-strings.mjs`, the app's own are in its files. The phone's language decides at the first start (`zh-Hant`, `zh-TW`, `zh-HK`), and the backend hears it before it makes the first settings (`i18n.HostTag`), so that subtitles and film data start in Traditional, too.
- Pictures (`Features/Pictures`): in a folder after its films, as lines or close together. The viewer is UIKit: it grows out of the small copy, pages, zooms to eight points a pixel, turns, shares; iOS decodes from the whole file (`HostPicture` says where to read it), HDR stays HDR. Small copies of the usual formats are the backend's, of the others (HEIC, AVIF, RAW …) iOS's own from the whole file. JPEG XR isn't read.
- Stills: a row below the people on every film's page, found as on the desktop.
- Lyrics (`Features/Player/Lyrics.swift`): in the cover's place while there are some, the cover small beside the title; the button beside AirPlay is the setting 显示歌词. The lines move one after the other as on the desktop, without its blur.
- Not taken over: the record player look of the music screen, the screen's brightness beside a picture.
- `UITests/CatchUpTests`. 待真机: HDR photos, how the viewer feels under the finger, very large photos.

## On 0.2.1 of the desktop (26 December)

- The user's own refresh (home, library) reads servers that aren't due yet (`LibraryStore.scan(byUser:)`, `RescanAllSources`); a launch leaves them out. Limits for requests, the time of the next reading and the order of the desktop's sidebar have no page here; the phone keeps them (`ServerTests.testKeepsWhatAPCSet`).
- SMB: main counts a server's credits, and takes an encrypted connection that is lost again and again for a server that stands fewer. The phone ends its connections itself after a change of network: once is no sign (`TestDropConnectionsKeepsSpeed`).
- `PlaybackProofTests.testPlaysWhileBrowsing`: folders read while a large film plays and is moved about in.

## Open

- `LiveTests/testPlays` on a phone waits up to four minutes and fails in about one of three runs since the tabs are UIKit's (never in six runs before): the fading of the list's refresh ring under the open player doesn't end, and XCTest waits for it. The app is idle meanwhile (seen with `lldb` and `sample`), nothing of it shows.
- Six of the `LiveTests` are written for a phone and fail on the iPad, before the new tabs too.
- In the small window the software player draws ASS lines with their codes (engine); films that AVPlayer plays have them cleaned by the engine.
- A film whose sound ends before its picture doesn't go on when it is opened or continued after that point: the engine's audio bridge gets no packet (`muxerFailed`, AE#396), then the software player stands still at the first frame without an error. Seen on the iPhone (23 December) with `音频/TrueHD Atmos 7.1.mkv`, whose sound is only 6.4 s of 60; `DTS-HD MA 7.1` (37.5 s) and `DTS X 7.1.4` (6.4 s) are made the same way. Copies with sound to the end: `phone/音频` in the lab.
- When the account's file in the cloud was lost and written anew, the phone says 账户密码 未设置: it has to be set again. `AccountTests/testPages` expects an account with a password and fails after that scene.

- Emby and Jellyfin over HTTP: the engine goes on trying for 64 s when a server answers 429.
- 加入媒体库 of Jellyfin and Emby is the day in Greenwich: `dateOnly` in `internal/vfs/emby_detail.go` cuts the server's UTC time (shared with the desktop). On iOS `ServerFacts` could write `item.dateCreated` as a local day instead.
- A Keychain key around the backend's data.
- Not looked at: the small iPhone lying down, large text on the iPad, the pointer, single frames of the transitions; TVmaze when matching by hand.
- Shared with the desktop and still wrong there: who waited for a sign-in that failed tries again, one after the other.
- Infuse has and we don't: Trakt, widgets, Spotlight and Shortcuts, collections and people for files, a choice of posters, trailers.
