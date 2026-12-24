#!/bin/bash
# Fetches what we can't make: HDR clips of Jellyfin (Gnattu, CC BY-SA 4.0),
# samples of FFmpeg's test suite (no licence stated: for tests only), two
# fonts (SIL Open Font License) and hdr10plus_tool (MIT). Goes on where it
# stopped.
set -u
LAB="${LAB:-$(cd "$(dirname "$0")/.." && pwd)/build/lab}"
D="$LAB/downloads"
mkdir -p "$D"/{hdr,fate,fonts,tools}
get() { # url file
  [ -s "$2" ] && return
  for _ in 1 2 3 4 5 6 7 8; do
    curl -fsSL --http1.1 -C - --speed-limit 1000 --speed-time 60 -o "$2.part" "$1" && mv "$2.part" "$2" && echo "ok ${2##*/}" && return
    sleep 2
  done
  echo "FAILED $1"
}
sum() { # file sha256
  [ "$(shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1)" = "$2" ] || { echo "WRONG CHECKSUM, deleted: $1"; rm -f "$1"; }
}

J=https://repo.jellyfin.org/test-videos/HDR
for p in "Dolby Vision/Test Jellyfin 1080p DV P5" "Dolby Vision/Test Jellyfin 1080p DV P8.1" "Dolby Vision/Test Jellyfin 1080p DV P8.4" \
  "Dolby Vision/Test Jellyfin 4K DV P5" "HDR10/AV1/Test Jellyfin 1080p AV1 HDR10 10M" "HDR10/HEVC/Test Jellyfin 4K HEVC HDR10 50M"; do
  f="$D/hdr/${p##*/}.mp4"
  get "$J/${p// /%20}.mp4" "$f"
  get "$J/${p// /%20}.mp4.sha256sum" "$f.sha256sum"
  sum "$f" "$(cut -d' ' -f1 "$f.sha256sum")"
done

for p in truehd/atmos.thd dts/dtsx_7.1.4_24bit.dts dts/master_audio_7.1_24bit.dts eac3/the_great_wall_7.1.eac3 vc1/SA10143.vc1 mkv/dovi-p7-hvce.mkv; do
  get "https://fate-suite.ffmpeg.org/$p" "$D/fate/$(echo "$p" | tr / -)"
done

G=https://cdn.jsdelivr.net/gh/google/fonts@main/ofl
for p in zcoolkuaile/ZCOOLKuaiLe-Regular.ttf zcoolkuaile/OFL.txt pacifico/Pacifico-Regular.ttf pacifico/OFL.txt; do
  get "$G/$p" "$D/fonts/$(echo "$p" | tr / -)"
done

Z="$D/tools/hdr10plus_tool-1.7.2-universal-macOS.zip"
get "https://github.com/quietvoid/hdr10plus_tool/releases/download/1.7.2/${Z##*/}" "$Z"
sum "$Z" d76977ed2ea90f8d6bce9035e37ea9dbffcead4725ceb1acf455c25d8658ff28
[ -x "$D/tools/hdr10plus/hdr10plus_tool" ] || unzip -oq "$Z" -d "$D/tools/hdr10plus"
