# MyPlayerGO on Linux

For x86-64: an AppImage and a .deb. Built, tested and packaged in WSL 2; see
"Not tested" for what that leaves open.

## Systems

Needs GTK 3 and **WebKitGTK 4.1 from the system**, glibc 2.35 or newer, and X11
or XWayland. The .deb asks for what it needs. The AppImage says what is missing,
in a window or on the terminal, and ends.

| Package | Tested on | Should run on |
| --- | --- | --- |
| .deb | Ubuntu 22.04, Debian 12 and 13 | later Ubuntu and Debian, Mint 21 and newer |
| AppImage | Ubuntu 24.04 | also Fedora, Arch, openSUSE Tumbleweed with WebKitGTK 4.1 installed |

WebKitGTK is not in the AppImage: it starts helper programs from a path
compiled into it, has to match the system's graphics drivers, and gets its
security fixes from the distribution.

## Building

On Linux, with Go (go.mod), Node, Python 3, curl, git and dpkg-deb:

```sh
export BUILD_DIR=/some/folder           # about 6 GB, on a Linux file system
./build/mpv/linux/build-mpv.sh          # mpv and MediaInfo, once per version
./scripts/build-linux.sh                # dist/MyPlayerGO-<version>-linux-x64.*
```

`build-mpv.sh` brings its own compilers and libraries: conda-forge packages
pinned by URL and SHA-256 in the two lock files, made for glibc 2.28. Everything
else is pinned by SHA-256 or commit. mpv, FFmpeg and libbluray have the versions
of the macOS build. `build-linux.sh` fails when a bundled file needs more than
glibc 2.35, GLIBCXX 3.4.30 or CXXABI 1.3.13.

`MYPLAYERGO_BINARY=<file> ./scripts/build-linux.sh` packages a program built
elsewhere, for a TMDB key that stays there; its header has the command. The
program has to be of the same commit and version, for x86-64, without the
builder's paths, and with the frontend in it. `myplayergo --version` prints the
version and whether it has a key.

Put `runtime/mpv` and `runtime/mediainfo` (from `$BUILD_DIR/work/out`) beside a
plain `go build` to run it without packaging. Data is then in `data` beside the
program; a package keeps it in `$XDG_DATA_HOME/MyPlayerGO`
(`~/.local/share/MyPlayerGO`).

## How the picture gets into the window

Two ways, chosen at the start (`hdrDesktop` in `cmd/myplayergo/platform_linux.go`):
X11 everywhere, and Wayland itself where a screen is in HDR mode.

### X11

`internal/winx/videohost_linux.go`: a child X11 window of the player window,
which a separate mpv process draws into (`--wid`), as on Windows. Its input shape
is empty, so the mouse reaches the page under it. The controls over the picture
are the same transparent overlay window as on Windows.

- The app sets `GDK_BACKEND=x11`. Wayland lets no other program draw into a
  window and tells no window positions, which the overlay needs.
- The window is made over a connection of its own in Go (github.com/jezek/xgb):
  with Xlib, a call to a window just closed would end the whole process.
- mpv gets `--no-config`: the user's own scripts and keys stay out of the player.
- Output: Vulkan, then OpenGL, then plain X11, whichever works first
  (`internal/mpv/platform_linux.go`). mpv skips Vulkan on the processor.
  conda-forge's libplacebo has no OpenGL, so it is built here.
- Decoding: `--hwdec=auto` (Vulkan, VA-API, NVDEC).
- mygo turns WebKitGTK's accelerated renderer off (blank windows on NVIDIA). The
  app turns it on, passing frames in memory (`cmd/myplayergo/platform_linux.go`):
  without it frosted panels don't blur, and versions before 2.52 never clear a
  transparent page, so faded controls stayed over the picture. From 2.52 on, a
  machine without a graphics device keeps it off and gets the solid look of
  关闭模糊. `WEBKIT_DISABLE_DMABUF_RENDERER=1` turns it off anywhere.
- The overlay window never takes the keyboard when a card opens: the player page
  handles the keys, as on Windows. Window managers are told so before each time
  it appears.
- WebKitGTK keeps the mouse's back and forward buttons from pages; GTK catches
  them and hands them to the page, for the library and the player's shortcuts.

`runtime/mpv/mpv` is a small script: it tells the bundled libraries where the
system keeps fonts, video drivers, keyboard layouts and certificates.

### HDR: Wayland

X11 and XWayland carry no HDR. The app asks the compositor about its screens
over color-management-v1 (KDE Plasma 6, GNOME 48 and newer). With one in HDR
mode, and on a Wayland desktop without X11, GTK runs on Wayland and the player
is one window: the page, see-through over the picture as on macOS
(`unified=1`), and mpv's surface under it.

- A Wayland surface can only be part of another of the same connection, and mpv
  is another process. So `internal/wlhost` is a small Wayland server in the app:
  mpv connects to it, and its requests go on over GTK's connection, one for one,
  the events back. Buffers pass as file descriptors, uncopied; what mpv says of
  its colours (PQ, BT.2020, the film's or the screen's brightness) passes as it
  is. mpv, Mesa, GTK and WebKitGTK are not patched.
- The server makes mpv's window itself (xdg_wm_base): a subsurface under the
  page, of the size the page leaves. mpv gets no input.
- It mends what differs from a window of mpv's own: it holds back the screens
  the surface is on until its first frame, repeats the size with a new scale,
  keeps the surface in an unseen one while the window is hidden, and completes
  the description of SDR screens where the compositor leaves out their
  brightness (Mutter 48).
- A protocol error of mpv's would end the app too: the connection is shared.
  Sizes a compositor would refuse are dropped.
- `protocol_linux.go` is made by `internal/wlhost/gen` from the protocol files.
- `MYPLAYERGO_HDR=0` keeps X11, `MYPLAYERGO_HDR=1` takes Wayland whatever the
  screen says, and tells on the terminal why it can't. HDR turned on or off while
  the app runs changes the picture at once on Wayland; from X11 it takes a restart.

## Windows

`internal/winx/round_linux.go`: 12 px corners, a hairline and a shadow. GTK draws
the frame as for GNOME's apps, in a margin that window managers leave out of the
window's place and size and that lets the mouse through, but for its inner 10 px,
which resize. The page is cut to the corners as GTK paints it; it stays opaque
and its text as sharp as before.

- Square, without a shadow: maximised, tiled, full screen, and without a
  compositor. KWin and Xfce don't tell X11 windows that they are tiled; the app
  sees it by their place.
- KWin offers to draw title bars on Wayland, and mygo leaves the buttons to it.
  Ours has its own (`ownbuttons_linux.go`).
- The title buttons go on with the page's round buttons: the same line, 34 px
  circles in steps of 41, the outermost as far from the top as from the side
  (`TitleButtonsCSS`, `Header` in `MainApp.tsx`). Buttons on the left, where the
  desktop has them, get a strip of the sidebar.
- mygo saves an X11 window's size with the shadow: it is taken off again. The two
  ways keep places of their own.

## Updates

`internal/update/apply_linux.go`. The AppImage updates itself like the Windows
install: it downloads `MyPlayerGO-<version>-linux-x64.AppImage`, checks the
SHA-256, puts it in its own place by renaming, and starts it once the old one has
ended. It keeps its name and folder. Where it can't write to its folder, and for
the .deb, updates are only announced, with the release page.

## Not there

- HDR output on X11: HDR and Dolby Vision are tone mapped, and SDR to HDR and the
  HDR badge are not offered there. RTX and NVIDIA interpolation: nowhere.
- PrtSc and combinations with the Super key can't be shortcuts: the desktop has
  them.
- Without a compositor (a bare i3 or Openbox) the overlay is not transparent:
  controls and cards cover the picture in black.
- Without a tray (GNOME without its AppIndicator extension), closing the window
  quits even with 关闭窗口时最小化到托盘 on.
- 蓝光菜单, 网盘 and 字幕自动对轴 have Linux packages of their own (`linux-amd64` in
  the catalogue). LAPSE needs glibc 2.35, OpenList 2.34. 蓝光菜单 is the same two jars as
  on Windows beside Temurin's JRE 17 for Linux x64, unpacked as `jre`:
  `go run ./build/tools/extpack -out dist/extensions -only ext-bdj-menu -platform linux-amd64 -bdj <folder>`
  (on Linux, for the files' modes).
- File types are registered by the .deb; the AppImage registers nothing.
- On a Wayland session without XWayland and without colour management the app says
  so and ends.
- On Wayland no window can be put back where it was, or kept on top: compositors
  don't let programs.

## Not tested

- An HDR screen: the compositors' own HDR modes ran without one. What arrives at
  the panel, its brightness, 10 bit over the cable and NVIDIA's driver are open.
- Real graphics drivers: AMD, Intel, NVIDIA; hardware Vulkan; VA-API.
  WSL has OpenGL through Direct3D 12 and Vulkan on the processor only.
- A desktop session: Mutter and KWin ran without a screen, on X11 and Wayland.
- Fractional scaling on X11 (200 % is tested; 150 % on Wayland), several screens.
- Audible sound, passthrough, PipeWire itself (PulseAudio's interface is used).
- Pressed Blu-ray discs. A BD-J menu made for the test works; HDMV menus with
  buttons need a disc.
- NFS, SFTP and FTP on Linux, the system proxy, signing
  in to a cloud drive.
- Fedora, Arch and openSUSE.

## Known

- In WSL, mpv crashes in Mesa's d3d12 driver as it ends. Playback is over by
  then; with Mesa's other drivers it ends cleanly. WSL keeps a dump of about
  600 MB of each crash in `%TEMP%\wsl-crashes`.
