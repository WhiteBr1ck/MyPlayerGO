#!/bin/bash
# Writes ios/App/Core/Backend/API.generated.swift from the backend's types.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$here/App/Core/Backend"
cd "$here/tools/genswift"
root=$(xcrun --sdk iphonesimulator --show-sdk-path)
CC=$(xcrun --sdk iphonesimulator --find clang)
export CC CGO_CFLAGS="-isysroot $root -target arm64-apple-ios26.0-simulator"
go run . "$here/backend" "$here/App/Core/Backend/API.generated.swift"
