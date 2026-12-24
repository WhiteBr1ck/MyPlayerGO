#!/bin/bash
# Builds for the simulator, installs, launches and takes pictures. Helpers
# for everybody who works on the app; each worker has a simulator and a
# build folder of its own.
#   sim.sh create  <name> "<device type>"      e.g. MPG-iOS-ui "iPhone 17 Pro"
#   sim.sh build   [name]                      build only (DerivedData per name)
#   sim.sh run     <name> [launch arguments]   build, install, launch
#   sim.sh shot    <name> <file.png>
#   sim.sh test    <name> [-only-testing:…]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
cmd=${1:?command}; name=${2:-MPG-iOS-lead}
dd=${MPG_BUILD_DIR:-$here/build/xcode/$name}
id() { xcrun simctl list devices | grep " $1 (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'; }
app=io.github.whitebr1ck.myplayergo.ios
build() { # action…
  "$here/scripts/build-libass.sh" >&2
  mkdir -p "$dd"
  set +e
  xcodebuild -project "$here/MyPlayerGO.xcodeproj" -scheme MyPlayerGO -configuration Debug \
    -destination "$1" -derivedDataPath "$dd" -clonedSourcePackagesDirPath "$dd/spm" \
    -skipPackagePluginValidation COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- "${@:2}" > "$dd/build.log" 2>&1
  local rc=$?
  set -e
  grep -E "error:|\*\* .* \*\*|Test Case .*(passed|failed)|XCTAssert" "$dd/build.log" | sort -u | head -60
  return $rc
}
case $cmd in
  create) [ -n "$(id "$name")" ] || xcrun simctl create "$name" "$3"; xcrun simctl bootstatus "$(id "$name")" -b >/dev/null; id "$name";;
  build) build "generic/platform=iOS Simulator" build;;
  run) u=$(id "$name"); build "id=$u" build; xcrun simctl bootstatus "$u" -b >/dev/null
       xcrun simctl install "$u" "$dd/Build/Products/Debug-iphonesimulator/MyPlayerGO.app"
       xcrun simctl launch --terminate-running-process "$u" $app "${@:3}";;
  shot) xcrun simctl io "$(id "$name")" screenshot "$3" >/dev/null 2>&1; echo "$3";;
  test) build "id=$(id "$name")" "${@:3}" test;;
esac
