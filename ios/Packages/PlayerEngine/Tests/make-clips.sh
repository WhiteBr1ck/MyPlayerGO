#!/bin/bash
# Makes the clips the tests play, about 85 MB, into $1 (default: ios/build/clips,
# where the tests look; elsewhere they need MPG_CLIPS). Needs an ffmpeg with x264, x265, SVT-AV1 and libvpx. Existing ones stay.
#
# Every picture carries its number: 16 bars along the top, the leftmost is the lowest
# bit, white is 1. So a test can read off a still where a seek really ended.
# usage: make-clips.sh [folder]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$here/../../../build/clips}
ff=${FFMPEG:-/opt/homebrew/bin/ffmpeg}
mkdir -p "$out"
cd "$out"
run() { "$ff" -hide_banner -loglevel error -nostdin -y "$@"; }

seconds=60
fps=24
if [ ! -f base.mkv ]; then
  run -f lavfi -i "testsrc2=s=640x360:r=$fps:d=$seconds" \
      -f lavfi -i "color=black:s=16x2:r=$fps:d=$seconds,format=gray,geq=lum='255*mod(floor(N/pow(2,X)),2)',scale=640:40:flags=neighbor" \
      -filter_complex "[0][1]overlay=0:0,format=yuv420p" -c:v libx264 -preset veryfast -qp 12 tmp.base.mkv
  mv tmp.base.mkv base.mkv
fi
if [ ! -f a1.wav ]; then
  run -f lavfi -i "sine=f=440:r=48000:d=$seconds" -ac 2 a1.wav
  run -f lavfi -i "sine=f=880:r=48000:d=$seconds" -ac 2 a2.wav
fi

python3 - <<'PY'
import struct
def t(s, sep): return "%02d:%02d:%02d%s%03d" % (s//3600, s//60%60, s%60, sep, round(s%1*1000))
# A line of 1.5 s every 2 s that says when it starts.
with open("s.srt", "w") as f:
    for i in range(30):
        f.write("%d\n%s --> %s\n%s\n\n" % (i+1, t(i*2, ","), t(i*2+1.5, ","), "<i>line %d</i>" % (i*2) if i % 5 == 0 else "line %d" % (i*2)))
with open("s.ass", "w") as f:
    f.write("[Script Info]\nScriptType: v4.00+\nPlayResX: 640\nPlayResY: 360\n\n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\nStyle: Default,Arial,24,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,2,2,2,10,10,10,1\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n")
    def a(s): return "%d:%02d:%05.2f" % (s//3600, s//60%60, s%60)
    for i in range(30):
        f.write("Dialogue: 0,%s,%s,Default,,0,0,0,,{\\an8\\b1}ass %d\n" % (a(i*2), a(i*2+1.5), i*2))
# PGS: a white box of 200x40 in the middle below, 1.5 s every 2 s.
def seg(kind, pts, data): return b"PG" + struct.pack(">IIBH", int(pts*90000), 0, kind, len(data)) + data
W, H, w, h = 1920, 1080, 200, 40
row = bytes([0, 0x80 | w, 1]) if w < 64 else bytes([0, 0xC0 | (w >> 8), w & 255, 1])
rle = (row + b"\0\0") * h
with open("s.sup", "wb") as f:
    n = 0
    for i in range(30):
        s = i*2 + 0.0
        x, y = (W-w)//2, H-100
        pcs = struct.pack(">HHBHBBBB", W, H, 0x10, n, 0x80, 0, 0, 1) + struct.pack(">HBBHH", 0, 0, 0, x, y)
        win = struct.pack(">BBHHHH", 1, 0, x, y, w, h)
        pal = bytes([0, 0, 1, 235, 128, 128, 255])
        obj = struct.pack(">HBB", 0, 0, 0xC0) + struct.pack(">I", len(rle)+4)[1:] + struct.pack(">HH", w, h) + rle
        for k, d in ((0x16, pcs), (0x17, win), (0x14, pal), (0x15, obj), (0x80, b"")): f.write(seg(k, s, d))
        n += 1
        pcs = struct.pack(">HHBHBBBB", W, H, 0x10, n, 0, 0, 0, 0)
        for k, d in ((0x16, pcs), (0x17, win), (0x80, b"")): f.write(seg(k, s+1.5, d))
        n += 1
with open("chapters.txt", "w") as f:
    f.write(";FFMETADATA1\ntitle=Clip\n")
    for i, name in enumerate(["First", "Second", "Third"]):
        f.write("[CHAPTER]\nTIMEBASE=1/1000\nSTART=%d\nEND=%d\ntitle=%s\n" % (i*20000, (i+1)*20000, name))
PY

make() { # name, arguments
  local name=$1; shift
  [ -f "$name" ] && return
  echo "$name"
  run "$@" "tmp.$name"
  mv "tmp.$name" "$name"
}
gop="-g 48 -keyint_min 48 -sc_threshold 0"
two="-map 0:v -map 1:a -map 2:a -metadata:s:a:0 language=eng -metadata:s:a:1 language=jpn -disposition:a:0 default"
h264="-c:v libx264 -preset veryfast -crf 24 $gop -bf 2 -pix_fmt yuv420p"
make h264-aac.mkv -i base.mkv -i a1.wav -i a2.wav -i s.srt -i s.ass -i s.sup -i chapters.txt $two -map 3 -map 4 -map 5 -map_metadata 6 -map_chapters 6 \
  $h264 -c:a aac -b:a 96k -c:s copy -metadata:s:s:0 language=eng -metadata:s:s:1 language=chi -metadata:s:s:2 language=jpn -disposition:s 0
make hevc10-ac3.mkv -i base.mkv -i a1.wav -i a2.wav $two -c:v libx265 -preset veryfast -crf 26 -pix_fmt yuv420p10le \
  -x265-params "keyint=48:min-keyint=48:scenecut=0:log-level=error" -c:a ac3 -b:a 192k
make h264-aac.mp4 -i base.mkv -i a1.wav -i a2.wav -i chapters.txt $two -map_metadata 3 -map_chapters 3 $h264 -c:a aac -b:a 96k -movflags +faststart
make h264-aac.ts -i base.mkv -i a1.wav -i a2.wav $two $h264 -c:a aac -b:a 96k
make h264-dts.mkv -i base.mkv -i a1.wav -map 0:v -map 1:a $h264 -strict -2 -c:a dca -b:a 768k
make vp9-opus.webm -i base.mkv -i a1.wav -map 0:v -map 1:a -c:v libvpx-vp9 -deadline realtime -cpu-used 8 -crf 34 -b:v 0 -g 48 -c:a libopus
make av1-10bit.mkv -t 4 -i base.mkv -c:v libsvtav1 -preset 12 -crf 40 -pix_fmt yuv420p10le -an
make audio.flac -t 20 -i a1.wav -c:a flac
# Starts at 5 s by its own timestamps, subtitles with it.
make h264-offset.mkv -i h264-aac.mkv -map 0:v -map 0:a:0 -map 0:s:0 -c copy -output_ts_offset 5 -avoid_negative_ts disabled
# No index: written to a pipe, so ffmpeg can't go back and add one.
if [ ! -f h264-nocues.mkv ]; then
  run -i h264-aac.mkv -map 0:v -map 0:a:0 -c copy -f matroska pipe:1 > tmp.nocues.mkv
  mv tmp.nocues.mkv h264-nocues.mkv
fi
# A Blu-ray folder: one title of the whole clip with two chapters.
if [ ! -d disc ]; then
  rm -rf tmp.disc
  mkdir -p tmp.disc/BDMV/PLAYLIST tmp.disc/BDMV/STREAM tmp.disc/BDMV/CLIPINF
  run -i h264-aac.mkv -map 0:v -map 0:a:0 -c:v copy -bsf:v h264_mp4toannexb -c:a ac3 -b:a 192k \
    -f mpegts -mpegts_m2ts_mode 1 tmp.disc/BDMV/STREAM/00001.m2ts
  start=$("${ff%ffmpeg}ffprobe" -v error -show_entries format=start_time -of csv=p=0 tmp.disc/BDMV/STREAM/00001.m2ts)
  python3 - "$start" tmp.disc/BDMV/PLAYLIST/00001.mpls <<'PY'
import struct, sys
first = int(float(sys.argv[1]) * 45000); last = first + 60 * 45000
def entry(pid, attributes): return bytes([9, 1]) + struct.pack(">H", pid) + bytes(6) + bytes([len(attributes)]) + attributes
video = entry(0x1011, bytes([0x1B, 0x61, 0, 0, 0]))
audio = entry(0x1100, bytes([0x81, 0x31]) + b"eng")
stn = struct.pack(">H", 0) + bytes([1, 1, 0, 0, 0, 0, 0]) + bytes(5) + video + audio
item = b"00001M2TS" + struct.pack(">HBII", 1, 0, first, last) + bytes(8) + bytes(4) + struct.pack(">H", len(stn)) + stn
item = struct.pack(">H", len(item)) + item
play = struct.pack(">HHH", 0, 1, 0) + item
play = struct.pack(">I", len(play)) + play
marks = b"".join(struct.pack(">BBHIHI", 0, 1, 0, first + s * 45000, 0xFFFF, 0) for s in (0, 30))
marks = struct.pack(">H", 2) + marks
marks = struct.pack(">I", len(marks)) + marks
info = struct.pack(">IBBH", 14, 0, 1, 0) + bytes(10)
at = 40 + len(info)
open(sys.argv[2], "wb").write(b"MPLS0200" + struct.pack(">III", at, at + len(play), 0) + bytes(20) + info + play + marks)
PY
  mv tmp.disc disc
fi
du -sh "$out" | cut -f1
