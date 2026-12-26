<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/logo-dark.png" />
    <img src="assets/brand/logo-light.png" width="72" height="72" alt="MyPlayerGO Logo" />
  </picture>
  <h1>MyPlayerGO</h1>
  <p><strong>An out-of-the-box desktop player and poster-wall media library, built with MyGO and mpv.</strong></p>
  <p>Local / SMB / WebDAV / NFS / SFTP / FTP / Jellyfin / Emby / Plex<br />Dual-Layer Dolby Vision, Blu-ray Menus, HDR Tone Mapping, Live HDR Analysis, Multi-Source Scraping, Offline Downloads, IPTV, Cloud Sync, AI API</p>

  <p>
    <a href="https://github.com/WhiteBr1ck/MyPlayerGO/releases"><img src="https://img.shields.io/github/v/release/WhiteBr1ck/MyPlayerGO?label=Release&color=2563eb" height="20" alt="Release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/github/license/WhiteBr1ck/MyPlayerGO?label=License&color=16a34a" height="20" alt="GPL-3.0 License" /></a>
    <img src="https://img.shields.io/badge/Core-mpv%20%2B%20libplacebo-0f172a" height="20" alt="mpv + libplacebo" />
    <a href="https://github.com/WhiteBr1ck/MyPlayerGO/issues/28"><img src="https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20iOS-475569" height="20" alt="Windows | macOS | Linux | iOS" /></a>
    <a href="https://t.me/myplayergo"><img src="https://img.shields.io/badge/Telegram-%40myplayergo-26A5E4?logo=telegram&logoColor=white" height="20" alt="Telegram Group" /></a>
    <a href="https://awesomemygo.dev/apps/myplayergo"><img src="https://awesomemygo.dev/badge.svg" height="20" alt="Listed on Awesome MyGo" /></a>
    <a href="https://afdian.com/a/whitebr1ck"><img src="https://img.shields.io/badge/Afdian-Sponsor-946ce6" height="20" alt="Sponsor on Afdian" /></a>
  </p>

  <p><strong><a href="https://myplayergo.whitebr1ck.com/en/">Website</a></strong> | <strong><a href="https://myplayergo.whitebr1ck.com/en/docs/install">Documentation</a></strong> | <strong><a href="https://myplayergo.whitebr1ck.com/en/#download">Download</a></strong></p>
  <p><a href="README.md">简体中文</a> | <strong>English</strong></p>
  <p>
    <a href="#features">Features</a> |
    <a href="#screenshots">Screenshots</a> |
    <a href="#visuals-and-interaction">Visuals</a> |
    <a href="#extensions">Extensions</a> |
    <a href="#ai-integration-off-by-default">AI API</a> |
    <a href="#installation-and-updates">Install</a> |
    <a href="#documentation">Documentation</a> |
    <a href="#changelog">Changelog</a>
  </p>
</div>

<p align="center">
  <img src="docs/images/hero-main.png" alt="MyPlayerGO main library view" width="100%" />
</p>

---

## Features

- **Playback**
  - **Video Formats**: MKV, MP4, M4V, MOV, TS, M2TS, AVI, WebM, FLV, WMV, and other common containers.
  - **Blu-ray Discs**: BDMV folders and ISO images across local disks, every network share (SMB, WebDAV, NFS, SFTP, FTP), and media servers (Jellyfin, Emby, Plex) support both direct main-feature playback and full interactive HDMV / BD-J menus (with the Blu-ray Menu extension), including multi-segment seamless branching discs and automatic direct-play handoff to keep Dolby Vision enhancement layers.
  - **HDR & Dolby Vision**: HDR10, HDR10+, HLG, and Dolby Vision (Profiles 4, 5, 7, and 8, including dual-layer Profile 7 FEL / MEL), with native HDR output on Windows and macOS XDR displays, and on Linux under Wayland with HDR turned on (KDE Plasma 6, GNOME 48 or later).
  - **Audio Formats**: Lossless and Hi-Res audio (FLAC, ALAC, WAV, AIFF, APE, WavPack, DSD DSF/DFF) plus MP3, AAC, Opus, Ogg, and WMA.
- **Network Protocols**: Local folders, SMB, WebDAV, NFS (built-in NFSv3 client—works on Windows Home with no OS setup), SFTP (password or private key), FTP / FTPS, and Jellyfin, Emby, and Plex media servers (with multi-version selection and progress sync).
- **Cloud Drives**: With the Cloud Drives extension, sign in to Quark, 115, Baidu, Aliyun Drive, Tianyi, 123, and UC, then browse, scrape, and play like a network share; More Drives adds OneDrive, China Mobile Cloud, Thunder, and others. Sign-ins stay on this computer and are never synced.
- **Poster Wall & Scraping**: Automatic artwork and metadata from TMDB, Bangumi, TVmaze, iTunes, and local NFO files (including romaji anime matching on TMDB), with manual rematch, lock, and match removal, and mirror addresses for TMDB and Bangumi. Global search supports Pinyin, Simplified/Traditional Chinese, typo tolerance, year, `SxxExx`, and online TMDB lookup.
- **Picture Enhancement**: Tunable HDR tone mapping; live HDR luminance stats with nit readouts right beside peak/min markers, CIE 1976 chromaticity scatter plot, luminance waveform, luminance false color, and gamut false color; optional Anime4K, SDR-to-HDR, NVIDIA RTX Video Super Resolution / RTX HDR, NVIDIA AI interpolation and XeSS interpolation.
- **Subtitles**: Internal and external ASS, SSA, SRT, VTT, PGS (SUP), and SUB+IDX, with automatic loading of sidecar subtitles next to videos on SMB, WebDAV, NFS, SFTP, and FTP shares; dual subtitles, style overrides, horizontal/vertical scaling, bitmap subtitle position protection, and HDR subtitle dimming. Load local `.ttf / .otf / .ttc / .otc` font folders directly for ASS rendering without installing fonts to the OS. Find subtitles online (Xunlei, ASSRT, OpenSubtitles) from a title's page or in the player, sync subtitles that are off with one click, or have them written live from the dialogue when there are none (extensions).
- **Pictures**: Open pictures from any folder in the player: JPEG, PNG, WebP, HEIC, AVIF and more, HDR ones included, with zoom, rotation, previous and next.
- **Music & Lyrics**: A record player or the album cover, with lyrics that scroll line by line, from the .lrc beside the song, its tags, or LRCLIB; give songs a heart and play them from the favourites page.
- **Live Comments (Danmaku)**: Matched automatically from your own danmu_api-compatible server; XML or ASS files named after the film load by themselves, others can be picked, with style, area, blocked words, and delay settings.
- **Playlist**: Open a file and see the other videos in its folder, the episodes of the season, or the songs of the album, one click away. Previous / next shortcuts, automatic next (off by default), and play-next queueing; music adds shuffle and repeat.
- **Volume Leveling**: Clearer dialogue without sudden loud effects, in two strengths; music is left alone.
- **A-B Loop & Sleep Timer**: Repeat a chosen stretch; close the player at a set time or once the film ends.
- **Custom shortcuts**: Every player action can get its own key, wheel direction, or middle or side mouse button.
- **Resume & Watched Marks**: Every title resumes where you left off. Finished films and episodes carry a watched mark on posters and lists, can be marked by hand, and stay in step with Jellyfin, Emby, and Plex.
- **Intro & Credits Skip**: Reads media server markers and chapter names to detect intros, recaps, credits, and previews, with one-click skip, auto-skip, and auto-play next episode.
- **Offline Downloads**: Download files, matching external subtitles, whole seasons, or entire folders (including Blu-ray discs) from SMB, WebDAV, NFS, SFTP, FTP, Jellyfin, Emby, and Plex, with resume, speed limits, and concurrency control. Downloaded titles play from disk while keeping original library progress, with optional pause-while-playing and delete-after-watching.
- **Live TV (IPTV)**: Remote or local M3U / M3U8 playlists and XMLTV EPG guides with channel groups, favorites, watch history, live Now / Up Next bars, custom User-Agent, and scheduled refresh.
- **Accounts & Cloud Sync**: Local multi-profile switching and cross-device cloud sync stored in any SMB, WebDAV, SFTP, NFS, or FTP folder to sync watch history, favorites, servers, and settings across Windows, macOS, Linux, and iOS devices.
- **AI Integration**: Turn it on and paste the generated prompt into Claude Code, Codex, Cursor, or any script to search your library, play titles, switch audio/subtitle tracks, scrape metadata, or query watch stats.
- **Network Proxy**: Follow the system's proxy or set your own (HTTP or SOCKS5); devices at home are always reached directly.
- **Standalone Player Mode**: Works cleanly without building a library. Associate video or audio files to double-click or drag-and-drop directly into a standalone player window without opening the library shell, with optional multi-window playback.
- **Ready Out of the Box**: Bundles mpv, libplacebo, and MediaInfo so 4K HDR, dual-layer Dolby Vision, and Blu-ray discs play immediately with zero config files or scripts. Includes a first-run setup guide and one-click in-app extensions.

---

## Screenshots

<table>
  <tr>
    <th width="50%">Library Home (Dark)</th>
    <th width="50%">Themes, Accent Colors & Settings (Light)</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-home-dark.png" alt="Dark library home" width="100%" />
      <p>Browse local folders, SMB, WebDAV, NFS, SFTP, FTP, Jellyfin, Emby, and Plex in one place, switch between 3 home layouts, and search globally.</p>
    </td>
    <td>
      <img src="docs/images/card-settings-light.png" alt="Light theme and settings" width="100%" />
      <p>Light, Dark, and System themes with custom accent colors; 12 settings categories with cross-category search and per-section reset.</p>
    </td>
  </tr>
  <tr>
    <th>Windowed Playback with Independent Bars</th>
    <th>Detail View, Multi-Source Metadata & MediaInfo</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-player-windowed.png" alt="Windowed player UI" width="100%" />
      <p>Top and bottom bars stay completely outside the video frame in windowed mode so neither picture nor subtitles are covered. Includes scrub thumbnails, network speed, chapters, and screenshots.</p>
    </td>
    <td>
      <img src="docs/images/card-detail-mediainfo.png" alt="Movie details and MediaInfo" width="100%" />
      <p>Fetches posters, logos, cast, and episode details automatically, with built-in MediaInfo inspection for full codec, Dolby Vision, and audio track specs.</p>
    </td>
  </tr>
  <tr>
    <th>HDR Tone Mapping & Enhancement</th>
    <th>Live HDR Analysis Overlays (Extension)</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-hdr-enhance.png" alt="HDR and enhancement panel" width="100%" />
      <p>Switch between 4 HDR tone-mapping looks, enable live split-screen comparison, or toggle Anime4K, SDR-to-HDR, and RTX upscaling.</p>
    </td>
    <td>
      <img src="docs/images/card-hdr-analysis.png" alt="Live HDR analysis overlays" width="100%" />
      <p>Real-time overlays for frame brightness stats (with peak/min nit labels), CIE 1976 gamut scatter plot, luminance waveform monitor, luminance false color, and gamut false color.</p>
    </td>
  </tr>
  <tr>
    <th>Live TV (M3U + XMLTV EPG)</th>
    <th>Offline Downloads & Multi-Protocol Cloud Sync</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/card-iptv.png" alt="IPTV channels and EPG" width="100%" />
      <p>Browse channels by group, pin favorites, and see live progress bars for the current program and what is up next.</p>
    </td>
    <td>
      <img src="docs/images/card-downloads-sync.png" alt="Offline downloads view" width="100%" />
      <p>Save remote movies and Blu-ray folders locally for offline playback; sync watch state and preferences across devices via your own SMB, WebDAV, SFTP, NFS, or FTP share.</p>
    </td>
  </tr>
  <tr>
    <th colspan="2">Interactive Blu-ray Menus Across All Protocols (HDMV / BD-J Extension)</th>
  </tr>
  <tr>
    <td colspan="2">
      <img src="docs/images/card-bluray-menu.png" alt="Interactive Blu-ray disc menu" width="100%" />
      <p>Open full HDMV and BD-J interactive menus for BDMV folders and ISO images from local disks, SMB, WebDAV, NFS, SFTP, FTP, or media servers—navigate titles, chapters, audio, subtitles, and extras by keyboard or mouse, or switch directly to the main feature with Dolby Vision enhancement layers intact.</p>
    </td>
  </tr>
</table>

---

## Visuals and Interaction

<table>
  <tr>
    <th width="50%">Progressive Blur</th>
    <th width="50%">Live On-Video Frosted Glass</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/visual-progressive-blur.png" alt="Progressive top bar blur" width="100%" />
      <p>Scrolling lists transition smoothly from sharp to blurred under the floating header with no hard divider line; opening dialogs gradually blurs the background inward so focus stays on the sheet.</p>
    </td>
    <td>
      <img src="docs/images/visual-island-glass.png" alt="Real-time frosted glass over video" width="100%" />
      <p>Fullscreen control islands, popovers, and stat cards blur the live playing video directly behind them, fade cleanly in and out, stay readable over bright scenes, and can be turned off in Settings.</p>
    </td>
  </tr>
  <tr>
    <th>Movie Tickets & Wallet (Optional)</th>
    <th>Independent Motion & Gliding Hover</th>
  </tr>
  <tr>
    <td>
      <img src="docs/images/visual-ticket-wallet.webp" alt="Movie ticket wallet animation" width="100%" />
      <p>Finishing a film or episode creates a keepsake ticket tinted from its poster, stamped with its title logo, source, video/audio specs, and a QR code, with ratings, short notes, and image export. Tickets stack by month in the Wallet: hovering gently parts neighboring passes, and clicking opens the full ticket and review card.</p>
    </td>
    <td>
      <img src="docs/images/visual-motion.webp" alt="Gliding tooltip and sidebar pill" width="100%" />
      <p>Animations and translucency work independently of Windows visual-effect settings. Tooltips show labels and shortcuts and glide smoothly between adjacent buttons instead of blinking out and back in; sidebar and tab highlights follow the pointer continuously.</p>
    </td>
  </tr>
</table>

---

## Extensions

| Extension | Category | Size | Description |
| --- | --- | --- | --- |
| Blu-ray Menu | Interaction | ~45 MB | Full interactive BDMV / ISO Blu-ray menus (includes libbluray BD-J and runtime) |
| Picture Enhancement | Quality | ~0.3 MB | Unlocks Anime4K, SDR-to-HDR, HDR-to-SDR tuning, and NVIDIA RTX / Intel upscaling |
| HDR Analysis | Pro | ~0.2 MB | Real-time luminance stats (with peak/min nit readouts), CIE 1976 gamut plot, waveform scope, luminance false color, and gamut false color |
| Cloud Drives | Interaction | ~60 MB | Sign in to Quark, 115, Baidu, Aliyun, Tianyi, 123, UC and other drives and play from them (holds the official OpenList, which runs on this computer only) |
| Auto-sync Subtitles | Interaction | ~11 MB | Corrects text subtitle timing from the dialogue, for local and network films (powered by LAPSE) |
| Live Subtitles | Interaction | ~200 MB | Writes subtitles from the dialogue in Mandarin, Cantonese, English, Japanese and Korean, on this computer (powered by SenseVoice); translates them together with Subtitle Translation |
| Subtitle Translation | Interaction | ~1 KB | Translates text subtitles into another language, with the original alongside if you like; uses Microsoft Translator or your own AI API |
| NVIDIA AI Interpolation | Quality | ~8 MB | Frame interpolation on RTX 40 / 50 cards, Windows only; about 179 MB more comes from NVIDIA after accepting its license |
| XeSS Interpolation | Quality | ~22 MB | Doubles the frame rate on most graphics cards, Windows only; turns itself off when the card or the memory isn't enough (powered by Intel XeSS) |

> Extensions install on demand from **Settings › Extensions**. Installed extensions update automatically in the background when a new version is out (waiting until playback ends if a video is playing), and auto-updates can be turned off in Settings. If a download fails, fetch the zip in your browser and choose **Install from File**.

Third-party plugins are added with **Install from File** too: shaders, HDR presets and theme colours. See the [plugin documentation](docs/plugins.en.md) to make one.

---

## Useless (But Cool)

<p align="center">
  <img src="docs/images/card-turntable.webp" alt="Vinyl turntable music stage" width="100%" />
</p>

<p align="center">
  <img src="docs/images/card-hdr-splash.webp" alt="HDR format splash badge" width="100%" />
</p>

- **Vinyl Turntable Music Stage**: Audio playback automatically switches to a record player view with cover art spinning on the center label, a tonearm that drops on play and lifts on pause, and lossless / Hi-Res format badges beside it.
- **HDR Format Opening Badge**: Starting an HDR film briefly glides its format badge (Dolby Vision / HDR10+ / HDR10 / HLG) into the top-right corner, carrying cleanly across windowed and fullscreen switches. Can be disabled in Settings.

---

## AI Integration (Off by Default)

Enable **Settings › AI Integration** and click **Copy Prompt** to hand control to Claude Code, Codex, Cursor, or your own scripts—search your library, start playback, switch audio/subtitle tracks, trigger scraping, tune IPTV, or inspect ticket stats without installing plugins or configuring MCP.

The API listens on localhost only, never exposes server passwords or secrets by default, and supports read-only mode. Destructive actions (clearing history, resetting settings, full library rescrape) require manual confirmation in the app window. See [AI Integration Guide](docs/agent-api.md) for the full endpoint reference.

---

## Differences Between Versions

The library, network shares, media servers, scraping, subtitles, danmaku, downloads, and cloud sync are on every platform. This table lists only what differs.

| | Windows | macOS | Linux | iOS |
| --- | --- | --- | --- | --- |
| Packages | Installer, portable | dmg (Apple silicon, Intel) | deb, AppImage | Unsigned IPA, to sign yourself |
| Requires | 64-bit Windows 10 or later | macOS 14 or later | glibc 2.35 or later, x86-64 | iOS 26 or later, iPhone and iPad |
| Updates | Installer: automatic; portable: announced | Automatic | AppImage: automatic; deb: announced | Download and install new versions yourself |
| HDR output | Yes | Yes | On Wayland with KDE Plasma 6 or GNOME 48 and later | Yes |
| Dolby Vision | Profiles 4 / 5 / 7 / 8, dual-layer FEL | As on Windows | As on Windows | Profiles 5 / 7 / 8, FEL played as 8.1 |
| Adjustable tone mapping | Yes | Yes | Yes | Done by the system |
| Anime4K | Yes | Yes | Yes | – |
| HDR analysis | Yes | Yes | Yes | – |
| Third-party plugins | Yes | Yes | Yes | – |
| RTX Super Resolution / RTX HDR, Intel super resolution | Yes | – | – | – |
| NVIDIA AI frame interpolation | RTX 40 / 50 series | – | – | – |
| XeSS interpolation | 2x, most cards | – | – | – |
| Interpolation on any GPU | About 2x or 4x | Up to the refresh rate | Up to the refresh rate | – |
| Audio passthrough | AC3, E-AC3, DTS, DTS-HD, TrueHD | AC3, E-AC3, DTS | AC3, E-AC3, DTS, DTS-HD, TrueHD | –, E-AC3 Atmos goes out through the system |
| Blu-ray menus | Yes | Yes | Yes | – |
| Cloud drives | Yes | Yes | Yes | – |
| Automatic subtitle sync | Yes | Yes | Yes | – |
| Live subtitles | Yes | Yes | Yes | – |
| Picture viewer | Yes, JPEG XR too | Yes | Yes | Yes |
| Stills | Yes | Yes | Yes | Yes |
| Hover preview | Yes | Yes | Yes | – |
| Keep on top | Yes | Yes | – | – |
| Interface languages | Simplified and Traditional Chinese, English | As on Windows | As on Windows | As on Windows |
| Volume leveling, A-B loop | Yes | Yes | Yes | – |
| Custom shortcuts | Yes | Yes | Yes | – |
| AI integration | Yes | Yes | Yes | – |
| Film draw (a random film) | – | – | – | Pull the home page down |

---

## Installation and Updates

### Windows

Download `MyPlayerGO-<version>-windows-x64-setup.exe` from the [website](https://myplayergo.whitebr1ck.com/en/#download) or [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) and finish the three-step installer (Options, Installing, Done). It installs per-user by default with no admin prompt, offers optional video/audio file associations, and launches a short first-run setup guide for appearance, account, and media servers.

Prefer not to install? Get the portable `MyPlayerGO-<version>-windows-x64-portable.zip`: extract it to any writable folder (not Program Files) and open `MyPlayerGO.exe`. Settings and history stay in the `data` folder beside it. The portable version announces new versions but doesn't update itself: quit it and extract the new archive over the old folder, and `data` is left alone. It can't run at the same time as an installed copy. It adds an icon to the Start menu so that the system's media controls know its name; delete it if you don't want it.

### macOS

Download `MyPlayerGO-<version>-macos-arm64.dmg` (Apple silicon) or `MyPlayerGO-<version>-macos-x64.dmg` (Intel) from the [website](https://myplayergo.whitebr1ck.com/en/#download) or [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases) and drag **MyPlayerGO.app** into **Applications**. macOS 14 or later is required.

> macOS builds are not Apple-notarized yet: if first launch is blocked, open **System Settings › Privacy & Security** and click **Open Anyway**. If macOS reports the app as damaged, run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/MyPlayerGO.app
> ```
> Future updates install automatically inside the app.

### Linux

Download from the [website](https://myplayergo.whitebr1ck.com/en/#download) or [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases), for 64-bit Intel / AMD processors:

- **Ubuntu 22.04, Debian 12, Linux Mint 21, and later**: get `MyPlayerGO-<version>-linux-x64.deb` and install it with `sudo apt install ./MyPlayerGO-<version>-linux-x64.deb`, which brings what it needs.
- **Fedora, Arch, openSUSE Tumbleweed, and others**: get `MyPlayerGO-<version>-linux-x64.AppImage`, allow it to run in the file's properties, and open it. It needs WebKitGTK 4.1 from the system (`webkit2gtk4.1` on Fedora, `webkit2gtk-4.1` on Arch) and says so when it's missing.

### iOS

Download `MyPlayerGO-<version>-ios-arm64-unsigned.ipa` from the [website](https://myplayergo.whitebr1ck.com/#download) or [Releases](https://github.com/WhiteBr1ck/MyPlayerGO/releases). It needs iOS 26 or later. The package is unsigned: sign and install it with your own Apple ID and a sideloading tool, and again every 7 days with a free Apple ID.

### Updates

- Windows and macOS installs and the Linux AppImage check for updates every 3 days by default (adjustable or off in **Settings › About**) and verify file integrity automatically.
- Clicking **Check for Updates** shows the new version and bilingual release notes first, then downloads and restarts to install once you click **Download and Install**.
- The Linux .deb only announces new versions: click through to the download page and install the new .deb with the same command. Settings and history stay.

---

## Documentation

The full guides are in the **[documentation](https://myplayergo.whitebr1ck.com/en/docs/install)**.

| Topic | Pages |
| --- | --- |
| Getting started | [Install](https://myplayergo.whitebr1ck.com/en/docs/install), [First launch](https://myplayergo.whitebr1ck.com/en/docs/first-launch), [Setup](https://myplayergo.whitebr1ck.com/en/docs/setup), [Interface](https://myplayergo.whitebr1ck.com/en/docs/interface) |
| Adding media | [Local files](https://myplayergo.whitebr1ck.com/en/docs/local), [NAS and network shares](https://myplayergo.whitebr1ck.com/en/docs/network), [Jellyfin / Emby / Plex](https://myplayergo.whitebr1ck.com/en/docs/media-servers), [Cloud drives](https://myplayergo.whitebr1ck.com/en/docs/drives), [Live TV](https://myplayergo.whitebr1ck.com/en/docs/iptv) |
| Library | [Poster wall and scraping](https://myplayergo.whitebr1ck.com/en/docs/library), [Search](https://myplayergo.whitebr1ck.com/en/docs/search), [History](https://myplayergo.whitebr1ck.com/en/docs/history), [Cinema tickets](https://myplayergo.whitebr1ck.com/en/docs/tickets) |
| Playback | [Shortcuts](https://myplayergo.whitebr1ck.com/en/docs/shortcuts), [HDR and Dolby Vision](https://myplayergo.whitebr1ck.com/en/docs/hdr), [Subtitles](https://myplayergo.whitebr1ck.com/en/docs/subtitles), [Audio](https://myplayergo.whitebr1ck.com/en/docs/audio), [Danmaku](https://myplayergo.whitebr1ck.com/en/docs/danmaku), [Blu-ray menus](https://myplayergo.whitebr1ck.com/en/docs/bluray), [Playlist](https://myplayergo.whitebr1ck.com/en/docs/playlist) |
| Extensions and sync | [Extensions](https://myplayergo.whitebr1ck.com/en/docs/extensions), [Offline downloads](https://myplayergo.whitebr1ck.com/en/docs/downloads), [Cloud sync](https://myplayergo.whitebr1ck.com/en/docs/sync), [AI integration](https://myplayergo.whitebr1ck.com/en/docs/ai) |
| Reference | [Settings and defaults](https://myplayergo.whitebr1ck.com/en/docs/settings), [Data directories](https://myplayergo.whitebr1ck.com/en/docs/data), [FAQ](https://myplayergo.whitebr1ck.com/en/docs/faq) |

---

## Changelog

### v0.2.2

**Features**
- **Plugins** Install third-party plugins from a file: shaders, HDR presets and theme colours, with documentation for developers
- **XeSS interpolation** A new extension that doubles the frame rate on most graphics cards, and turns itself off when the card or the memory isn't enough (Windows)
- **Subtitles** The subtitle picked in the player is remembered, for a show as a whole, and so is Off
- **Emby / Jellyfin** A server can have several addresses: switch on its page, which shows how fast each answers
- **Music** Give songs a heart in the player and in folders; see and play them on the favourites page

**Improvements & Fixes**
- **Thunder / PikPak** When signing in asks for verification, a window opens to complete it
- **Playback** Fixed PCs without vulkan-1.dll that could not play any video (Windows)
- **NVIDIA AI interpolation** Fixed flicker on overexposed whites (extension 1.1)
- **Stability** Fixed a possible cause of a stuck window; a window that stops answering leaves hang.log in the data folder

---

## License and Links

- **Website & Documentation**: [myplayergo.whitebr1ck.com](https://myplayergo.whitebr1ck.com/en/)
- **License**: [GPL-3.0-or-later](LICENSE)
- **Third-Party Notices**: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
- **FAQ & Discussions**: [GitHub Discussions](https://github.com/WhiteBr1ck/MyPlayerGO/discussions) ([FAQ](https://github.com/WhiteBr1ck/MyPlayerGO/discussions/27))
- **Feedback & Issues**: [GitHub Issues](https://github.com/WhiteBr1ck/MyPlayerGO/issues) (please include OS version, app version, and reproduction steps)
- **Telegram Group**: [t.me/myplayergo](https://t.me/myplayergo)
- **Sponsor**: [Afdian](https://afdian.com/a/whitebr1ck)
- **Community**: [LINUX DO](https://linux.do/)
