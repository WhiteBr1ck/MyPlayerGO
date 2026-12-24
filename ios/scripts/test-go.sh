#!/bin/bash
# Runs Go tests of the parts only the iOS app has (*_ios_test.go), inside a
# simulator. usage: test-go.sh <simulator> <package below the repository> [-test.run …]
# e.g. test-go.sh MPG-iOS-1 ./internal/service -test.run 'Host'
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
name=${1:?simulator}; pkg=${2:?package}; shift 2
id=$(xcrun simctl list devices | grep " $name (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
root=$(xcrun --sdk iphonesimulator --show-sdk-path); triple=arm64-apple-ios26.0-simulator
CC="$(xcrun --sdk iphonesimulator --find clang) -isysroot $root -target $triple"
export CC GOOS=ios GOARCH=arm64 CGO_ENABLED=1 PATH="$PATH:$HOME/.local/bin:/usr/local/go/bin:/opt/homebrew/bin"
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
# From ios/backend: its go.mod puts the stand-in in mygo's place.
cd "$here/backend"
go test -c -o "$out/t" "github.com/WhiteBr1ck/MyPlayerGO/${pkg#./}"
codesign -s - "$out/t" 2>/dev/null || true
xcrun simctl bootstatus "$id" -b > /dev/null
xcrun simctl spawn "$id" "$out/t" "$@"
