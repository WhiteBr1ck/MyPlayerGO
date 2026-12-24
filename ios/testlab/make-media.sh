#!/bin/bash
# Makes the lab's media library (only what is missing). Arguments go to
# mkmedia: -only <part of a path>, -force, -list.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
LAB="${LAB:-$(dirname "$HERE")/build/lab}"
mkdir -p "$LAB/bin" "$LAB/media" "$LAB/cache"
(cd "$HERE" && go build -o "$LAB/bin/mkmedia" ./cmd/mkmedia)
# Long enough for a pass (观影票根 starts at ten minutes), and small.
LONG="$LAB/media/测试/格式/票根 11 分钟.mp4"
[ -f "$LONG" ] || ffmpeg -v error -f lavfi -i "color=c=0x24405a:s=640x360:r=10" -f lavfi -i "anullsrc=r=48000:cl=stereo" -t 660 -c:v libx264 -preset veryfast -g 20 -pix_fmt yuv420p -c:a aac -b:a 32k -movflags +faststart "$LONG"
exec nice -n 10 "$LAB/bin/mkmedia" -lab "$LAB" "$@"
