#!/bin/bash
# Builds an unsigned IPA for iPhone and iPad: ios/build/MyPlayerGO-<version>-ios-arm64-unsigned.ipa,
# and checks what is in it. For sideloading tools that sign it themselves.
# usage: build-ipa.sh   (MPG_DUAL_LAYER=1 for the experimental FEL build)
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
dd=${MPG_BUILD_DIR:-$here/build/xcode/device}
version=$(sed -n 's/.*MARKETING_VERSION = \([0-9.]*\);.*/\1/p' "$here/MyPlayerGO.xcodeproj/project.pbxproj" | head -1)
name=MyPlayerGO-$version-ios-arm64-unsigned
[ "${MPG_DUAL_LAYER:-}" = 1 ] && name=$name-dual-layer
"$here/scripts/build-libass.sh"
mkdir -p "$dd" "$here/build"
xcodebuild -project "$here/MyPlayerGO.xcodeproj" -scheme MyPlayerGO -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$dd" -clonedSourcePackagesDirPath "$dd/spm" \
  -skipPackagePluginValidation COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  build > "$dd/build.log" 2>&1 || { grep -E "error:|\*\* " "$dd/build.log" | sort -u | cut -c1-300 | head -30; exit 1; }
app=$dd/Build/Products/Release-iphoneos/MyPlayerGO.app

fail() { echo "NOT OK: $1"; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
[ "$(xcrun lipo -archs "$app/MyPlayerGO")" = arm64 ] || fail "the app isn't arm64"
xcrun vtool -show-build "$app/MyPlayerGO" | grep -q "platform IOS$" || fail "the app isn't built for iOS"
for f in "$app"/Frameworks/*.framework; do
  b=$f/$(basename "$f" .framework)
  [ "$(xcrun lipo -archs "$b")" = arm64 ] || fail "$(basename "$f") isn't arm64"
  xcrun vtool -show-build "$b" | grep -q "platform IOS$" || fail "$(basename "$f") isn't built for iOS"
done
# FFmpeg and libass stay libraries of their own (LGPL).
for f in AetherLibavcodec AetherLibavformat AetherLibavutil Ass; do [ -d "$app/Frameworks/$f.framework" ] || fail "$f.framework is missing"; done
missing=
for l in $(xcrun otool -L "$app/MyPlayerGO" "$app"/Frameworks/*.framework/* 2>/dev/null | sed -n 's/^[[:space:]]*@rpath\/\([^ ]*\).*/\1/p' | sort -u); do
  [ -e "$app/Frameworks/$l" ] || [ "${l#libswift}" != "$l" ] || missing="$missing $l"
done
[ -z "$missing" ] || fail "not in the app: $missing"
[ "$(plist MinimumOSVersion)" = 26.0 ] || fail "minimum iOS version $(plist MinimumOSVersion)"
[ ! -e "$app/embedded.mobileprovision" ] || fail "it has a provisioning profile"
# Nothing that tells whose Mac built it (the debug map names every folder).
for x in "$HOME" "$(id -un)"; do
  f=$(grep -rlaF -- "$x" "$app" | head -3 || true)
  [ -z "$f" ] || fail "the home folder or the account's name is in: ${f//$app\//}"
done

out=$here/build/$name.ipa
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Payload"; cp -R "$app" "$tmp/Payload/"
rm -f "$out"; (cd "$tmp" && zip -qry -9 "$out" Payload)
unzip -tq "$out" >/dev/null || fail "the archive is damaged"
echo "$out"
echo "  $(du -h "$out" | cut -f1), version $(plist CFBundleShortVersionString), $(plist CFBundleIdentifier), iOS $(plist MinimumOSVersion) or later, arm64, unsigned"
echo "  frameworks: $(ls "$app/Frameworks" | sed 's/.framework//' | tr '\n' ' ')"
