#!/bin/bash
# Runs Jellyfin or Emby for lab.sh: mediaserver-run.sh jellyfin|emby <lab folder>
# They can only listen on loopback: loopback.c is loaded into them, and
# they run in the sandbox of loopback.sb.
set -eu
LAB="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
LIB="$LAB/bin/loopback.dylib"
[ "$LIB" -nt "$HERE/loopback.c" ] || clang -O2 -dynamiclib -o "$LIB" "$HERE/loopback.c"
guarded() { # port command…
  local port="$1"; shift
  exec sandbox-exec -D PORT="$port" -D HOME="$HOME" -D LAB="$LAB" -f "$HERE/loopback.sb" \
    /usr/bin/env DYLD_INSERT_LIBRARIES="$LIB" TMPDIR="${TMPDIR:-/tmp}" "$@"
}
case "$1" in
  jellyfin)
    J="$LAB/jellyfin"
    grep -A1 '<LocalNetworkAddresses>' "$J/config/network.xml" | grep -q '<string>127.0.0.1</string>' ||
      { echo "network.xml doesn't bind to 127.0.0.1: not started"; exit 1; }
    cd "$J/app"
    guarded 18097 ./jellyfin --datadir "$J/data" --cachedir "$J/cache" --configdir "$J/config" --logdir "$J/log" \
      --webdir "$J/app/jellyfin-web" --ffmpeg /opt/homebrew/bin/ffmpeg ;;
  emby)
    E="$LAB/emby"
    grep -A1 '<LocalNetworkAddresses>' "$E/data/config/system.xml" | grep -q '<string>127.0.0.1</string>' ||
      { echo "system.xml doesn't bind to 127.0.0.1: not started"; exit 1; }
    cd "$E/app/EmbyServer.app/Contents/MacOS"
    guarded 18197 ./EmbyServer -programdata "$E/data" -noautorunwebapp ;;
esac
