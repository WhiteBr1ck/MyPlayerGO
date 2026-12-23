# MyPlayerGO on Linux

A first test version for x86-64: an AppImage and a .deb. Started, tested and
packaged in WSL 2; see "Not tested" for what that leaves open.

## Systems

Needs GTK 3 and **WebKitGTK 4.1 from the system**, glibc 2.35 or newer, and X11
or XWayland. The .deb asks for what it needs. The AppImage says what is missing,
in a window or on the terminal, and ends.

| Package | Tested on | Should run on |
| --- | --- | --- |
| .deb | Ubuntu 22.04, Debian 12 | later Ubuntu and Debian, Mint 21 and newer |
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

Put `runtime/mpv` and `runtime/mediainfo` (from `$BUILD_DIR/work/out`) beside a
plain `go build` to run it without packaging. Data is then in `data` beside the
program; a package keeps it in `$XDG_DATA_HOME/MyPlayerGO`
(`~/.local/share/MyPlayerGO`).

## How the picture gets into the window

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
- WebKitGTK keeps the mouse's back button from pages; GTK catches it for the
  library.

`runtime/mpv/mpv` is a small script: it tells the bundled libraries where the
system keeps fonts, video drivers and certificates.

## Not there

- HDR output: HDR and Dolby Vision are tone mapped. SDR to HDR, the HDR badge,
  RTX and NVIDIA interpolation are not offered.
- Updates are only announced, with the release page.
- Without a compositor (a bare i3 or Openbox) the overlay is not transparent:
  controls and cards cover the picture in black.
- Without a tray (GNOME without its AppIndicator extension), closing the window
  quits even with 关闭窗口时最小化到托盘 on.
- 蓝光菜单 has no Linux package: its entry says 待发布.
- 网盘 and 字幕自动对轴 have scripts for Linux; they are offered once their
  packages are in the catalogue. LAPSE needs glibc 2.35, OpenList 2.34.
- File types are registered by the .deb; the AppImage registers nothing.
- On a Wayland session without XWayland the app says so and ends.

## Not tested

- Real graphics drivers: AMD, Intel, NVIDIA; hardware Vulkan; VA-API.
  WSL has OpenGL through Direct3D 12 and Vulkan on the processor only.
- A desktop session: Mutter and KWin ran without a screen, on X11 and Wayland.
- Fractional scaling (200 % is tested), several screens, screens of different
  scale.
- Audible sound, passthrough, PipeWire itself (PulseAudio's interface is used).
- Blu-ray discs and menus, NFS, SFTP and FTP on Linux, the system proxy, signing
  in to a cloud drive.
- A data move and its restart from inside an AppImage.
- Fedora, Arch and openSUSE.

## Known

- In WSL, mpv crashes in Mesa's d3d12 driver as it ends. Playback is over by
  then; with Mesa's other drivers it ends cleanly. WSL keeps a dump of about
  600 MB of each crash in `%TEMP%\wsl-crashes`.
