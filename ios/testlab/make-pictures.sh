#!/bin/bash
# Pictures in the usual formats, for ServerTests.testPictureFormats, in a folder
# whose name is hard on addresses. Needs ffmpeg and sips. usage: make-pictures.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
to="${LAB:-$(dirname "$here")/build/lab}/media/照片/格式 #1 + 50%"
mkdir -p "$to"; cd "$to"
make() { ffmpeg -v error -y -f lavfi -i testsrc2=size=320x240:rate=5 "$@"; }
make -frames:v 1 -pix_fmt rgb24 plain.png
for e in jpeg:jpg tiff:tiff bmp:bmp heic:heic avif:avif; do sips -s format "${e%:*}" plain.png --out "plain.${e#*:}" > /dev/null; done
make -t 1 moves.gif
# Lies on its side and says so.
sips -s format jpeg plain.png --out lies.jpg > /dev/null
python3 -I - <<'P'
d = open("lies.jpg", "rb").read()
exif = b"Exif\0\0MM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0\x06\0\0\0\0\0\0"
i = 2
while d[i + 1] in (0xE0, 0xE1): i += 2 + int.from_bytes(d[i + 2:i + 4], "big")
open("lies.jpg", "wb").write(d[:2] + b"\xff\xe1" + (len(exif) + 2).to_bytes(2, "big") + exif + d[i:])
P
ls -1
