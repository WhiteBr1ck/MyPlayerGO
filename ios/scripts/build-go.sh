#!/bin/bash
# Builds the Go backend as a C archive: ios/build/go/<sdk>/libmpg.a and libmpg.h.
# usage: build-go.sh iphonesimulator|iphoneos
set -euo pipefail
sdk=${1:?iphonesimulator or iphoneos}
here=$(cd "$(dirname "$0")/.." && pwd)
out=$here/build/go/$sdk
mkdir -p "$out"
min=26.0
if [ "$sdk" = iphoneos ]; then triple=arm64-apple-ios$min; else triple=arm64-apple-ios$min-simulator; fi
root=$(xcrun --sdk "$sdk" --show-sdk-path)
CC=$(xcrun --sdk "$sdk" --find clang)
export CC GOOS=ios GOARCH=arm64 CGO_ENABLED=1
export CGO_CFLAGS="-isysroot $root -target $triple -O2"
export CGO_LDFLAGS="-isysroot $root -target $triple"
export PATH="$PATH:$HOME/.local/bin:/usr/local/go/bin:/opt/homebrew/bin"

pkg=github.com/WhiteBr1ck/MyPlayerGO/internal
version=$(sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' "$here/MyPlayerGO.xcodeproj/project.pbxproj" | head -1)
ld="-s -w -X $pkg/buildinfo.Version=$version"
# The built-in TMDB key, where the desktop builds keep it: secrets/tmdb.key of
# the repository, for a worktree that of the main checkout. Never shown.
key=${MPG_TMDB_KEY_FILE:-$here/../secrets/tmdb.key}
if [ ! -s "$key" ] && [ -z "${MPG_TMDB_KEY_FILE:-}" ]; then
  main=$(git -C "$here" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
  [ -n "$main" ] && key=${main%/*}/secrets/tmdb.key
fi
if [ -s "$key" ]; then
  ld="$ld -X $pkg/scrape.BuiltinTMDBKey=$(tr -d '[:space:]' < "$key")"
else
  echo "note: no built-in TMDB key"
fi
cd "$here/backend"
new=$(mktemp -d "$out/new.XXXX")
trap 'rm -rf "$new"' EXIT
go build -trimpath -buildmode=c-archive -ldflags "$ld" -o "$new/libmpg.a" .
for f in libmpg.a libmpg.h; do
  [ -f "$new/$f" ] || continue
  cmp -s "$new/$f" "$out/$f" || mv -f "$new/$f" "$out/$f"
done
