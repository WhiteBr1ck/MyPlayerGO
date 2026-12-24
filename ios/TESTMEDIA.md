# The iOS test lab

Servers and a media library on this Mac that the simulator reaches over 127.0.0.1. Scripts and programs are in `ios/testlab`, everything big is in `$LAB`, by default `ios/build/lab` (about 15 GB, not in git). Tests find it by `TEST_RUNNER_LAB`.

```
ios/testlab/lab.sh start|stop|restart|status [smb|labd|jellyfin|emby]
```

The servers run on by themselves after the shell is gone, and are stopped by their own pid files in `run/`. Logs are there too.

## Addresses

The account is `test` / `test123` everywhere.

| Server | Address | Port | Share, path, notes |
| --- | --- | --- | --- |
| SMB 2 | 127.0.0.1 | 18445 | share `media` |
| WebDAV | http://127.0.0.1 | 18080 | `/dav` |
| NFSv3 | 127.0.0.1 | 12049 | export `/media`, MOUNT on the same port: enter 12049 as the mount port too |
| SFTP | 127.0.0.1 | 12022 | `/media`; also with the keys `keys/sftp_user` and `keys/sftp_user_passphrase` (passphrase `test123`) |
| FTP | 127.0.0.1 | 12021 | `/`, passive |
| Jellyfin 12.4 | http://127.0.0.1 | 18096 | 电影, 剧集, 动漫, 音乐, 测试片, collection 教父系列 |
| Emby 4.10.3 | http://127.0.0.1 | 18196 | the same libraries |
| Plex (look-alike) | http://127.0.0.1 | 13240 | token `lab-plex-token`; two films, one show with two seasons |
| IPTV | http://127.0.0.1:18800/playlist.m3u | 18800 | guide `/guide.xml`, also `/guide.xml.gz`; six HLS channels, one MPEG-TS, one that is off the air |
| 弹幕 (弹弹play look-alike) | http://127.0.0.1:18900/token-lab | 18900 | knows every title; "busy" in a name gives error 429, "missing" 404, another token 403 |
| Control | http://127.0.0.1:18700 | 18700 | see below |

The live channels show the last digit of the minute and the second (`?5:52`). HLS is 10 to 25 s behind the clock.

### Making a server fail

```
curl '127.0.0.1:18700/fail?proto=smb&mode=slow&kbps=20000'
curl '127.0.0.1:18700/fail?proto=all&mode=ok'
curl 127.0.0.1:18700/status
```

`proto` is smb, webdav, nfs, sftp, ftp, jellyfin, emby, plex, iptv, danmaku (several with commas) or all.

| Mode | What happens |
| --- | --- |
| `drop` | connections are closed, new ones refused: the server is gone |
| `hang` | connections stay open and nothing moves |
| `slow` | what the server sends is held to `kbps` kilobits a second |
| `cut` | connections are closed once, new ones are welcome |
| `ok` | back to normal |

### Loopback only

The Mac may be on a public network, so nothing may listen on it:

- `labd` refuses to listen on any address that isn't loopback (`gate.go`, with a test).
- Jellyfin and Emby are told 127.0.0.1 before their first start. Emby ignores that and asks for all addresses, so both also run with `loopback.c`, which turns every bind into one of loopback, and in a sandbox (`loopback.sb`) without any UDP port: no discovery, no DLNA.
- `lab.sh start`, `restart` and `status` look with lsof, and stop a server that is open to the network.

## Checking

```
cd ios/testlab && go run ./cmd/labtest -lab "$LAB" [-only smb,nfs,jellyfin,iptv,discs…] [-fail] [-big <path below media>]
```

It uses the app's own Go code: connection test, the whole tree, files and ranges compared byte for byte, writing, wrong passwords, media servers, IPTV, 弹幕, discs; `-fail` tries the modes above, `-big` measures.

Measured on 22 December 2026 with the 4 GB film, through the app's gateway:

| | One reader | Four readers | A seek |
| --- | --- | --- | --- |
| SMB | 94 MB/s | 106 MB/s | 11 ms |
| WebDAV | 5199 MB/s | 5563 MB/s | 0.7 ms |
| NFS | 1926 MB/s | 1849 MB/s | 1.3 ms |
| SFTP | 1045 MB/s | 1233 MB/s | 1.4 ms |
| FTP | 6438 MB/s | 3842 MB/s | 1.1 ms |

SMB is the slowest (Python), and still nine times what the 85 Mbit/s film needs.

## Building it again

1. `ios/testlab/lab.sh start` makes the keys, the Python environment (impacket) and `labd`.
2. Samples made by others go to `downloads/`: `ios/testlab/fetch-samples.sh`.
3. `ios/testlab/make-media.sh` makes every file that is missing (`-only <part of a path>`, `-force`, `-list`). It needs ffmpeg, mkvtoolnix and dovi_tool from Homebrew. About 40 minutes.
4. `ios/testlab/jellyfin-setup.sh`, `ios/testlab/emby-setup.sh`, `lab.sh start`, then `python3 ios/testlab/mediaserver-setup.py jellyfin|emby "$LAB"` for the account, the libraries and the scan. Titles and pictures come from TMDB.
5. `python3 ios/testlab/testmedia.py "$LAB" ios/TESTMEDIA.md` writes the table below.

The media folder can be written to by every server, as a real share can. If a test spoils something, delete it and run `make-media.sh`.

## The clips

Ours show their title, their own file name, a timecode (hours, minutes, seconds, frame), the frame number, and how far they are. The ball touches the ground, the white square flashes and the beep sounds at the start of every second (a higher beep every ten). A voice says the language and kind of a sound track, or with more than two channels the name of each channel from that channel. Text subtitles say when they should be on. HDR clips have patches of 50 to 4000 nits. Names of real films are only there so that TMDB finds them; nothing of the films is in them.

Fonts inside files: ZCOOL KuaiLe and Pacifico (SIL Open Font License).

In the column HDR, "PQ" is a clip with HDR10's curve and colours but without mastering data (the hardware encoder writes none, and Jellyfin's two have none either).

Beside the table: `千项/` has 1000 clips of 3 s in one folder, `照片/` six pictures and a text to ignore.

<!-- table -->
### 剧集

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Breaking Bad (2008)/Season 01/Breaking.Bad.S01E01.Pilot.1080p.BluRay.x264.DD5.1.mkv | mkv | H.264 1920×1080p 23.98 |  | AC-3 5.1 eng |  | 120 s, 5 chapters | 24 | ours | named chapters: Intro, Credits; a special |
| Breaking Bad (2008)/Season 01/Breaking.Bad.S01E02.Cat's.in.the.Bag.1080p.BluRay.x264.DD5.1.mkv | mkv | H.264 1920×1080p 23.98 |  | AC-3 5.1 eng |  | 120 s, 5 chapters | 24 | ours | named chapters: Intro, Credits; a special |
| Breaking Bad (2008)/Season 01/Breaking.Bad.S01E03.And.the.Bag's.in.the.River.1080p.BluRay.x264.DD5.1.mkv | mkv | H.264 1920×1080p 23.98 |  | AC-3 5.1 eng |  | 120 s, 5 chapters | 25 | ours | named chapters: Intro, Credits; a special |
| Breaking Bad (2008)/Season 02/Breaking.Bad.S02E01.Seven.Thirty-Seven.1080p.BluRay.x264.DD5.1.mkv | mkv | H.264 1920×1080p 23.98 |  | AC-3 5.1 eng |  | 120 s, 5 chapters | 24 | ours | named chapters: Intro, Credits; a special |
| Breaking Bad (2008)/Season 02/Breaking.Bad.S02E02.Grilled.1080p.BluRay.x264.DD5.1.mkv | mkv | H.264 1920×1080p 23.98 |  | AC-3 5.1 eng |  | 120 s, 5 chapters | 25 | ours | named chapters: Intro, Credits; a special |
| Breaking Bad (2008)/Specials/Breaking.Bad.S00E01.Good.Cop.Bad.Cop.720p.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 eng |  | 40 s | 5 | ours | named chapters: Intro, Credits; a special |
| Stranger.Things.S01.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S01E01.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 9 | ours | release folders, HDR, subtitles beside it |
| Stranger.Things.S01.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S01E02.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 11 | ours | release folders, HDR, subtitles beside it |
| Stranger.Things.S01.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S01E03.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 9 | ours | release folders, HDR, subtitles beside it |
| Stranger.Things.S02.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S02E01.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 9 | ours | release folders, HDR, subtitles beside it |
| Stranger.Things.S02.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S02E02.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 11 | ours | release folders, HDR, subtitles beside it |
| Stranger.Things.S02.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC/Stranger.Things.S02E03.2160p.NF.WEB-DL.DDP5.1.HDR.HEVC.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | PQ | E-AC-3 5.1 eng | beside: en.srt, zh.srt | 60 s | 9 | ours | release folders, HDR, subtitles beside it |
| 庆余年 (2019)/Season 1/庆余年.S01E01.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 16 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |
| 庆余年 (2019)/Season 1/庆余年.S01E02.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 16 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |
| 庆余年 (2019)/Season 1/庆余年.S01E03.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 15 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |
| 庆余年 (2019)/Season 2/庆余年.S02E01.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 16 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |
| 庆余年 (2019)/Season 2/庆余年.S02E02.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 15 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |
| 庆余年 (2019)/Season 2/庆余年.S02E03.1080p.WEB-DL.H265.AAC.mkv | mkv | HEVC 1920×1080p 23.98 |  | AAC 2.0 chi | SRT chi | 150 s, 5 chapters | 16 | ours | season folders, nfo, named chapters: recap, opening, credits, preview |

### 动漫

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 海贼王 (1999)/[LabSub] One Piece - 1086 [1080p][HEVC-10bit][AAC].mkv | mkv | HEVC 10-bit 1920×1080p 23.98 |  | AAC 2.0 jpn | ASS chi, ASS chi | 60 s | 7 | ours | absolute numbers, HEVC 10-bit |
| 海贼王 (1999)/[LabSub] One Piece - 986 [1080p][HEVC-10bit][AAC].mkv | mkv | HEVC 10-bit 1920×1080p 23.98 |  | AAC 2.0 jpn | ASS chi, ASS chi | 60 s | 8 | ours | absolute numbers, HEVC 10-bit |
| 海贼王 (1999)/[LabSub] One Piece - 987 [1080p][HEVC-10bit][AAC].mkv | mkv | HEVC 10-bit 1920×1080p 23.98 |  | AAC 2.0 jpn | ASS chi, ASS chi | 60 s | 8 | ours | absolute numbers, HEVC 10-bit |
| 葬送的芙莉莲/[LabSub] Sousou no Frieren - 01 (1080p AVC Hi10P FLAC).mkv | mkv | H.264 10-bit 1920×1080p 23.98 |  | FLAC 2.0 jpn | ASS chi | 420 s, 6 chapters | 52 | ours | chapters without names, one as long as an opening; H.264 10-bit |
| 葬送的芙莉莲/[LabSub] Sousou no Frieren - 02 (1080p AVC Hi10P FLAC).mkv | mkv | H.264 10-bit 1920×1080p 23.98 |  | FLAC 2.0 jpn | ASS chi | 420 s, 6 chapters | 52 | ours | chapters without names, one as long as an opening; H.264 10-bit |
| 葬送的芙莉莲/[LabSub] Sousou no Frieren - 03 (1080p AVC Hi10P FLAC).mkv | mkv | H.264 10-bit 1920×1080p 23.98 |  | FLAC 2.0 jpn | ASS chi | 420 s, 6 chapters | 53 | ours | chapters without names, one as long as an opening; H.264 10-bit |
| 葬送的芙莉莲/[LabSub] Sousou no Frieren - 04 (1080p AVC Hi10P FLAC).mkv | mkv | H.264 10-bit 1920×1080p 23.98 |  | FLAC 2.0 jpn | ASS chi | 420 s, 6 chapters | 50 | ours | chapters without names, one as long as an opening; H.264 10-bit |

### 有声书

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 时间的读本/时间的读本.m4b | m4b |  |  | AAC 1.0 |  | 120 min, 12 chapters | 33 | ours | two hours, chapters |

### 测试/HDR

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Dolby Vision P5 2160p.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 5 | E-AC-3 5.1 eng |  | 40 s | 8 | ours | no HDR10 below: wrong colours show at once |
| Dolby Vision P5 2160p.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 5 | E-AC-3 5.1 eng |  | 40 s | 8 | ours | no HDR10 below: wrong colours show at once |
| Dolby Vision P7 FEL 2160p.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 7 FEL | E-AC-3 5.1 eng |  | 40 s | 7 | ours; the RPU's base from FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only | dual layer in one stream, full (neutral: looks the same without it) |
| Dolby Vision P7 MEL 2160p.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 7 MEL | E-AC-3 5.1 eng |  | 40 s | 7 | ours | dual layer in one stream, minimal |
| Dolby Vision P8.1 2160p.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 8.1 | E-AC-3 5.1 eng |  | 40 s | 6 | ours | falls back to HDR10 |
| Dolby Vision P8.1 2160p.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 8.1 | E-AC-3 5.1 eng |  | 40 s | 6 | ours | falls back to HDR10 |
| Dolby Vision P8.4 2160p.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | Dolby Vision 8.4 | E-AC-3 5.1 eng |  | 40 s | 8 | ours | falls back to HLG |
| HDR10+ 2160p.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | HDR10+ | E-AC-3 5.1 eng |  | 40 s | 6 | ours | HDR10+, another peak every two seconds |
| HLG 2160p.mp4 | mp4 | HEVC 10-bit 3840×2160p 23.98 | HLG | AAC 2.0 eng |  | 40 s | 6 | ours | HLG |
| Test Jellyfin 1080p AV1 HDR10 10M.mp4 | mp4 | AV1 10-bit 1920×1080p 60 | PQ |  |  | 30 s | 37 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |
| Test Jellyfin 1080p DV P5.mp4 | mp4 | HEVC 10-bit 1920×1080p 60 | Dolby Vision 5 |  |  | 30 s | 50 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |
| Test Jellyfin 1080p DV P8.1.mp4 | mp4 | HEVC 10-bit 1920×1080p 60 | Dolby Vision 8.1 |  |  | 30 s | 48 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |
| Test Jellyfin 1080p DV P8.4.mp4 | mp4 | HEVC 10-bit 1920×1080p 60 | Dolby Vision 8.4 |  |  | 30 s | 53 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |
| Test Jellyfin 4K DV P5.mp4 | mp4 | HEVC 10-bit 3840×2160p 60 | Dolby Vision 5 |  |  | 30 s | 165 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |
| Test Jellyfin 4K HEVC HDR10 50M.mp4 | mp4 | HEVC 10-bit 3840×2160p 60 | PQ |  |  | 30 s | 184 | Jellyfin test videos by Gnattu, CC BY-SA 4.0 | made by others, no sound |

### 测试/命名

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Friends (1994)/S01/Friends 1x03.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |
| Friends (1994)/S01/friends.s01e01-e02.720p.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |
| 三国演义 (1994)/第一季/03.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |
| 三国演义 (1994)/第一季/第四集 官渡之战.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |
| 漫长的季节 (2023)/第 1 季/漫长的季节 第01集.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |
| 漫长的季节 (2023)/第 1 季/漫长的季节 第02集.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 chi |  | 30 s | 1 | ours | names that are hard to read |

### 测试/字幕

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| ASS 特效 内嵌字体.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi | ASS chi, ASS jpn | 90 s | 8 | ours | ASS effects, fonts inside the file |
| PGS 图形字幕.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi | PGS chi, PGS eng, PGS eng | 90 s | 6 | ours | picture subtitles, one forced |
| VobSub 图形字幕.mkv | mkv | H.264 720×480p 23.98 |  | AAC 2.0 chi | VobSub chi | 90 s | 3 | ours | DVD subtitles |
| 外挂 ASS SUP VTT.mp4 | mp4 | H.264 1920×1080p 23.98 |  | AAC 2.0 chi | beside: en.vtt, zh-CN.ass, zh.sup | 90 s | 6 | ours | subtitles beside the film: ASS, SUP, VTT |
| 外挂 GBK 与 Big5.mp4 | mp4 | H.264 1920×1080p 23.98 |  | AAC 2.0 chi | beside: chs.srt, cht.srt, en.srt | 90 s | 5 | ours | subtitles beside the film in GBK, Big5, UTF-8 |
| 外挂 VobSub.mp4 | mp4 | H.264 1920×1080p 23.98 |  | AAC 2.0 chi | beside: idx, sub | 90 s | 6 | ours | subtitles beside the film: IDX and SUB |
| 多音轨多字幕.mkv | mkv | H.264 1920×1080p 23.98 |  | DTS 5.1 jpn, AC-3 5.1 chi, AAC 2.0 chi, FLAC 2.0 eng | SRT chi, SRT chi, SRT eng, SRT jpn, SRT eng | 120 s, 4 chapters | 48 | ours | choosing tracks by language and title, forced subtitle |

### 测试/损坏

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 不是视频.mkv | mkv |  |  |  |  |  | 3 | ours | no video at all |
| 截断的 60%.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 90 s | 3 | ours | ends at 60 % |
| 截断的 moov 在前.mp4 | mp4 | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 90 s | 4 | ours | ends at 60 %, header whole |
| 截断的 没有 moov.mp4 | mp4 |  |  |  |  |  | 3 | ours | no header: must fail with a clear error |
| 数据损坏.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 90 s | 6 | ours | about twenty damaged places in the middle |
| 没有索引 no cues.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 90 s | 6 | ours | MKV without Cues: seeking must still work |
| 空文件.mp4 | mp4 |  |  |  |  |  | 0.0 | ours | 0 bytes |

### 测试/格式

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| AV1 10bit Opus 1080p60.mkv | mkv | AV1 10-bit 1920×1080p 60 |  | Opus 5.1 eng |  | 40 s | 8 | ours | AV1 10-bit, 60 fps |
| AV1 8bit 1080p24.mkv | mkv | AV1 1920×1080p 23.98 |  | Opus 2.0 chi |  | 40 s | 2 | ours | AV1 8-bit |
| H264 1080i50 MP2.ts | ts | H.264 1920×1080i 25 |  | MP2 2.0 chi |  | 40 s | 5 | ours | H.264 interlaced, MP2 |
| H264 AAC 1080p24.mp4 | mp4 | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 60 s | 5 | ours | the plain case |
| H264 AAC 720p25.flv | flv | H.264 1280×720p 25 |  | AAC 2.0 |  | 40 s | 2 | ours | FLV |
| H264 Hi10P 1080p24.mkv | mkv | H.264 10-bit 1920×1080p 23.98 |  | FLAC 2.0 chi |  | 40 s | 6 | ours | no hardware decoder on Apple devices |
| H264 PCM 1080p24.m2ts | m2ts | H.264 1920×1080p 23.98 |  | LPCM 5.1 eng, AC-3 2.0 chi |  | 40 s | 41 | ours | M2TS, Blu-ray LPCM |
| HEVC 60p 2160p.mp4 | mp4 | HEVC 3840×2160p 59.94 |  | AAC 5.1 eng |  | 30 s | 18 | ours | 4K at 59.94 fps |
| HEVC 8bit PCM 1080p25.mov | mov | HEVC 1920×1080p 25 |  | PCM 24 2.0 eng |  | 40 s | 14 | ours | MOV, PCM |
| HEVC10 HDR10 EAC3 2160p24.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | HDR10 | E-AC-3 5.1 eng |  | 40 s | 7 | ours | HDR10 with mastering data, E-AC-3 |
| MPEG2 AC3 1080i50.ts | ts | MPEG-2 1920×1080i 25 |  | AC-3 2.0 chi |  | 40 s | 32 | ours | interlaced broadcast, MPEG-2 |
| MPEG2 PAL 16x9 576i25.mpg | mpg | MPEG-2 720×576i 25 |  | AC-3 2.0 |  | 40 s | 9 | ours | interlaced, pixels that aren't square |
| MPEG4 MP3 DVD 4x3.avi | avi | MPEG-4 720×540p 25 |  | MP3 2.0 |  | 40 s | 5 | ours | AVI, MPEG-4 Part 2, 4:3 |
| ProRes 422 PCM 1080p25.mov | mov | ProRes 10-bit 1920×1080p 25 |  | PCM 24 2.0 chi |  | 15 s | 122 | ours | ProRes, high bit rate |
| VC1 AC3 480i.mkv | mkv | VC-1 720×480i 23.98 |  | AC-3 2.0 chi |  | 24 s | 14 | picture: FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only; sound: ours | VC-1, interlaced; picture is FFmpeg's sample, no timecode |
| VP9 10bit 1080p24.mkv | mkv | VP9 10-bit 1920×1080p 23.98 |  | Opus 2.0 chi |  | 40 s | 3 | ours | VP9 profile 2 |
| VP9 Opus 720p30.webm | webm | VP9 1280×720p 30 |  | Opus 2.0 eng |  | 40 s | 2 | ours | WebM |
| WMV2 WMA 720p25.wmv | wmv | WMV2 1280×720p 25 |  | WMA2 2.0 |  | 40 s | 11 | ours | WMV, WMA |

### 测试/画面

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 21比9 2560x1080.mkv | mkv | H.264 2560×1080p 23.98 |  | AAC 2.0 chi |  | 40 s | 3 | ours | wider than 16:9 |
| 4比3 1440x1080.mkv | mkv | H.264 1440×1080p 23.98 |  | AAC 2.0 chi |  | 40 s | 2 | ours | 4:3 |
| 手机横拍 旋转90度.mov | mov | H.264 1080×1920p 30 |  | AAC 2.0 chi |  | 30 s | 2 | ours | rotation flag |
| 竖屏 1080x1920.mp4 | mp4 | H.264 1080×1920p 30 |  | AAC 2.0 chi |  | 40 s | 2 | ours | portrait |
| 黑边 2.39 在16比9里.mkv | mkv | H.264 1920×1080p 23.98 |  | AAC 2.0 chi |  | 40 s | 2 | ours | bars inside the picture |

### 测试/音频

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| AAC 7.1.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 7.1 eng |  | 60 s | 6 | ours | each channel says its name |
| AC3 5.1.mkv | mkv | H.264 1280×720p 23.98 |  | AC-3 5.1 chi |  | 60 s | 7 | ours | each channel says its name |
| DTS 5.1.mkv | mkv | H.264 1280×720p 23.98 |  | DTS 5.1 chi |  | 60 s | 13 | ours | each channel says its name |
| DTS X 7.1.4.mkv | mkv | H.264 1280×720p 23.98 |  | DTS MA + DTS:X 7.1 eng |  | 60 s | 7 | sound: FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only; picture: ours | DTS:X; a fifth of a second repeated: for detection, not for listening |
| DTS-HD MA 7.1.mkv | mkv | H.264 1280×720p 23.98 |  | DTS-HD MA 7.1 eng |  | 60 s | 22 | sound: FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only; picture: ours | DTS-HD MA core and extension |
| EAC3 5.1.mkv | mkv | H.264 1280×720p 23.98 |  | E-AC-3 5.1 chi |  | 60 s | 7 | ours | each channel says its name |
| EAC3 Atmos 7.1.mkv | mkv | H.264 1280×720p 23.98 |  | E-AC-3 Atmos 7.1 eng |  | 60 s | 9 | sound: FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only; picture: ours | Atmos in E-AC-3; short sample repeated |
| FLAC 7.1 24bit.mkv | mkv | H.264 1280×720p 23.98 |  | FLAC 7.1 eng |  | 60 s | 36 | ours | each channel says its name |
| MP3 2.0.mkv | mkv | H.264 1280×720p 23.98 |  | MP3 2.0 eng |  | 60 s | 4 | ours | each channel says its name |
| Opus 7.1.mkv | mkv | H.264 1280×720p 23.98 |  | Opus 7.1 eng |  | 60 s | 6 | ours | each channel says its name |
| PCM 7.1 24bit.mkv | mkv | H.264 1280×720p 23.98 |  | PCM 24 7.1 eng |  | 60 s | 71 | ours | each channel says its name |
| PCM 单声道.mkv | mkv | H.264 1280×720p 23.98 |  | PCM 16 1.0 chi |  | 60 s | 8 | ours | each channel says its name |
| TrueHD 5.1.mkv | mkv | H.264 1280×720p 23.98 |  | TrueHD 5.1 chi |  | 60 s | 18 | ours | each channel says its name |
| TrueHD Atmos 7.1.mkv | mkv | H.264 1280×720p 23.98 |  | TrueHD Atmos 7.1 eng |  | 60 s | 6 | sound: FFmpeg's test suite (fate-suite.ffmpeg.org), no licence stated: tests only; picture: ours | Atmos in TrueHD; short sample repeated, clicks at the joints |

### 电影

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2001太空漫游 (1968)/BDMV | disc folder | H.264 1920×1080p |  | AC-3 5.1 eng, AC-3 2.0 chi | PGS chi, eng | 150 s + 70 s | 1124 | ours | two playlists, the main one of two clips with 6 chapters |
| 2001太空漫游 (1968) ISO/2001.A.Space.Odyssey.1968.1080p.BluRay.AVC.iso | UDF image | H.264 1920×1080p |  | AC-3 5.1 eng, AC-3 2.0 chi | PGS chi, eng | 150 s + 70 s | 1126 | ours | disc image with two playlists |
| Arrival (2016)/Arrival.2016.1080p.WEB-DL.H264.DDP5.1.mp4 | mp4 | H.264 1920×1080p 23.98 |  | E-AC-3 5.1 eng, AAC 2.0 eng | timed text chi, timed text eng; beside: en.forced.srt, zh-CN.srt | 90 s | 13 | ours | MP4 with timed text, E-AC-3; nfo, pictures |
| Inception (2010)/Inception.2010.2160p.WEB-DL.HDR10Plus.HEVC.DDP5.1.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | HDR10+ | E-AC-3 5.1 eng |  | 60 s, 5 chapters | 12 | ours | HDR10+ |
| 千与千寻 (2001)/Spirited.Away.2001.1080p.BluRay.x264.DTS.mkv | mkv | H.264 1920×1080p 23.98 |  | DTS 5.1 jpn, AAC 2.0 chi, AC-3 5.1 eng | ASS chi, SRT jpn, SRT eng | 120 s, 4 chapters | 40 | ours | three languages, ASS with fonts, chapters in Japanese |
| 卧虎藏龙 (2000)/卧虎藏龙.Crouching.Tiger.Hidden.Dragon.2000.1080p.BluRay.AVC.LPCM.m2ts | m2ts | H.264 1920×1080p 23.98 |  | LPCM 5.1 chi, AC-3 5.1 eng | beside: en.sup, zh-CN.ass, zh.sup | 90 s | 98 | ours | M2TS, LPCM, SUP and ASS beside it |
| 城南旧事 (1983)/城南旧事.1983.480p.flv | flv | H.264 640×480p 25 |  | AAC 2.0 |  | 60 s | 2 | ours | FLV |
| 大闹天宫 (1961)/大闹天宫.1961.720p.WMV.wmv | wmv | WMV2 960×720p 25 |  | WMA2 2.0 |  | 60 s | 12 | ours | WMV |
| 布达佩斯大饭店 (2014)/The.Grand.Budapest.Hotel.2014.1080p.WEBRip.VP9.Opus.webm | webm | VP9 1480×1080p 23.98 |  | Opus 2.0 eng | beside: zh.vtt | 90 s | 6 | ours | WebM, odd shape |
| 指环王1：护戒使者 (2001)/The.Lord.of.the.Rings.The.Fellowship.of.the.Ring.2001.1080p.HEVC.AAC.mp4 | mp4 | HEVC 1920×1080p 23.98 |  | AAC 2.0 eng |  | 45 min | 280 | ours | 45 min: long seeks in MP4 |
| 教父 (1972)/The.Godfather.1972.720p.BluRay.x264.AAC.mkv | mkv | H.264 1280×720p 23.98 |  | AAC 2.0 eng, AAC 2.0 chi | SRT chi, SRT eng | 45 min, 9 chapters | 127 | ours | 45 min: long seeks, chapters, nfo |
| 教父2 (1974)/The.Godfather.Part.II.1974.720p.mp4 | mp4 | H.264 1280×720p 23.98 |  | AAC 2.0 eng |  | 45 s | 2 | ours | for the collection |
| 星际穿越 (2014)/Interstellar.2014.2160p.UHD.BluRay.REMUX.HDR.HEVC.80Mbps.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | HDR10 | TrueHD 5.1 eng, AC-3 5.1 eng | PGS chi, SRT eng | 400 s, 5 chapters | 4249 | ours | throughput: 85 Mbit/s, 4 GB, timecode all the way |
| 沙丘 (2021)/Dune.Part.One.2021.1080p.BluRay.AV1.10bit.Opus.7.1.mkv | mkv | AV1 10-bit 2560×1072p 23.98 |  | Opus 7.1 eng, FLAC 5.1 eng | SRT eng, SRT chi | 90 s, 5 chapters | 52 | ours | AV1 21:9, Opus 7.1, chapters without names |
| 流浪地球 (2019)/流浪地球.The.Wandering.Earth.2019.2160p.UHD.BluRay.HDR10.HEVC.TrueHD.5.1.mkv | mkv | HEVC 10-bit 3840×2160p 23.98 | HDR10 | TrueHD 5.1 chi, AC-3 5.1 chi, AC-3 2.0 eng | PGS chi, PGS eng, SRT chi, SRT chi | 90 s, 5 chapters | 43 | ours | 4K HDR10, TrueHD, PGS, nfo, pictures |
| 疯狂的麦克斯：狂暴之路 (2015)/Mad.Max.Fury.Road.2015.2160p.UHD.BluRay.DV.HEVC.iso | UDF image | HEVC 10-bit 3840×2160p + 1920×1080 layer | Dolby Vision 7 MEL (layer on its own PID) | AC-3 5.1 eng, AC-3 2.0 chi | PGS chi, eng | 150 s + 70 s | 2250 | ours | disc image with two playlists |
| 花样年华 (2000)/花样年华.In.the.Mood.for.Love.2000.1080p.HEVC.ALAC.mov | mov | HEVC 1800×1080p 23.98 |  | ALAC 2.0 chi, AAC 2.0 chi |  | 90 s | 17 | ours | MOV, ALAC, 5:3 |
| 让子弹飞 (2010)/让子弹飞.Let.the.Bullets.Fly.2010.HDTV.1080i.H264.AC3.ts | ts | H.264 1920×1080i 25 |  | AC-3 2.0 chi, AC-3 2.0 chi |  | 90 s | 16 | ours | interlaced TS, two sounds |
| 银翼杀手2049 (2017)/BDMV | disc folder | HEVC 10-bit 3840×2160p + 1920×1080 layer | Dolby Vision 7 FEL (layer on its own PID) | AC-3 5.1 eng, AC-3 2.0 chi | PGS chi, eng | 150 s + 70 s | 2249 | ours | two playlists, the main one of two clips with 6 chapters |
| 霸王别姬 (1993)/霸王别姬.Farewell.My.Concubine.1993.DVDRip.XviD.MP3.avi | avi | MPEG-4 640×480p 25 |  | MP3 2.0 | beside: chs.srt, cht.srt | 90 s | 9 | ours | old AVI, GBK and Big5 subtitles |

### 音乐

| Path | Container | Video | HDR | Audio | Subtitles | Length | MB | Source, licence | For |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Lab Quartet/Loopback Sessions (2022)/01 First Packet.m4a | m4a |  |  | ALAC 2.0 |  | 60 s | 7 | ours | album: ALAC, cover |
| Lab Quartet/Loopback Sessions (2022)/02 Jitter Blues.m4a | m4a |  |  | ALAC 2.0 |  | 75 s | 8 | ours | album: ALAC, cover |
| Lab Quartet/Loopback Sessions (2022)/03 Late Arrival.m4a | m4a |  |  | ALAC 2.0 |  | 90 s | 10 | ours | album: ALAC, cover |
| Lab Quartet/Loopback Sessions (2022)/04 Time to Live.m4a | m4a |  |  | ALAC 2.0 |  | 105 s | 12 | ours | album: ALAC, cover |
| 单曲/无名歌手 - 一首 MP3.mp3 | mp3 |  |  | MP3 2.0 |  | 95 s | 4 | ours | one MP3 without cover |
| 回环乐队/127.0.0.1 (2024)/01 本机.flac | flac |  |  | FLAC 2.0 |  | 60 s | 1 | ours | album: FLAC, cover, .lrc beside |
| 回环乐队/127.0.0.1 (2024)/02 端口之歌.flac | flac |  |  | FLAC 2.0 |  | 75 s | 1 | ours | album: FLAC, cover, .lrc beside |
| 回环乐队/127.0.0.1 (2024)/03 握手.flac | flac |  |  | FLAC 2.0 |  | 90 s | 2 | ours | album: FLAC, cover, .lrc beside |
| 回环乐队/127.0.0.1 (2024)/04 慢启动.flac | flac |  |  | FLAC 2.0 |  | 105 s | 2 | ours | album: FLAC, cover, .lrc beside |
| 回环乐队/127.0.0.1 (2024)/05 再见，连接.flac | flac |  |  | FLAC 2.0 |  | 120 s | 2 | ours | album: FLAC, cover, .lrc beside |

<!-- /table -->

## What to know

- `Dolby Vision P5` colours were checked by calculation against Jellyfin's pair of the same picture in profiles 5 and 8.1 (within 3 %). Apple's offline readers (AVAssetReader, AVAssetImageGenerator) don't apply profile 5, not even to Jellyfin's file: only a real player shows it right.
- The profile 7 FEL layer is neutral grey: a player that ignores it shows the same picture. The file is for recognising it and for not failing on it.
- Over WebDAV the app only looks for a disc in folders whose names hint at one, so the two BDMV folders are plain folders there.
- Emby and Jellyfin misread the numbers of One Piece (they take the 10 of `1080p`), and `测试/命名` is worse. That is them, not the app.
- Emby joins 2001太空漫游's folder and image into one film with two versions.
- Emby has no covers for the albums and no pictures for 测试片.
- Progress counts from 10 s on in Jellyfin and Emby (their default is minutes, longer than our clips).

## Missing

- **A fake online subtitle source.** The addresses in `internal/subfind` (`Endpoint`, `AssrtAPI`, `OpenSubAPI`) are variables that only Go code can set; the app has no setting for them. A test build of `ios/backend` could point them at the lab.
- **Signing in to Plex.** It goes through plex.tv, whose address is fixed in `internal/vfs`; a real server needs an account. The look-alike needs its token entered as the server's password.
- **Own clips in** VC-1, DTS-HD MA, DTS:X and Atmos: there is no encoder. The samples are short, repeated, and have no timecode or spoken names in the sound. E-AC-3 with Atmos in 5.1, as streaming services have it, is missing.
- **Blu-ray menus**, AACS, BD-J, 3D and several angles. The discs only play their first playlist.
- **HTTPS** with a certificate of its own, **FTPS**, SMB 3 with encryption, SMB guest access.
- Dolby Vision profile 10 (AV1), HDR Vivid, VVC, RealMedia, MPEG-1.
- ASS effects were made to the format's rules but not compared with a reference rendering: there is no libass renderer at hand.
