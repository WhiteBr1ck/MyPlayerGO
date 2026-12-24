#!/bin/bash
# Installs Emby Server's macOS build into the lab folder and writes its
# settings BEFORE its first start: 127.0.0.1 only. Free, no account.
set -eu
LAB="${LAB:-$(cd "$(dirname "$0")/.." && pwd)/build/lab}"
V=4.10.3.0
SUM=6a56916b331869a3e51f282cd06655ae87883079c0befd1edeb70c9b9001a4c0
D="$LAB/downloads/emby"; Z="$D/embyserver-osx-arm64-$V.zip"
mkdir -p "$D" "$LAB/emby/data/config"
if [ ! -d "$LAB/emby/app" ]; then
  if [ ! -f "$Z" ] || [ "$(shasum -a 256 "$Z" | cut -d' ' -f1)" != "$SUM" ]; then
    curl -fL --http1.1 -C - -o "$Z" "https://github.com/MediaBrowser/Emby.Releases/releases/download/$V/${Z##*/}"
    [ "$(shasum -a 256 "$Z" | cut -d' ' -f1)" = "$SUM" ] || { echo "the download is not whole: run this again"; exit 1; }
  fi
  rm -rf "$D/x"; mkdir "$D/x"; unzip -oq "$Z" -d "$D/x"
  mv "$D/x/osx-arm64" "$LAB/emby/app"
fi
[ -f "$LAB/emby/data/config/system.xml" ] || cat > "$LAB/emby/data/config/system.xml" <<X
<?xml version="1.0"?>
<ServerConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <RunAtStartup>false</RunAtStartup>
  <EnableUPnP>false</EnableUPnP>
  <PublicPort>18196</PublicPort>
  <HttpServerPortNumber>18197</HttpServerPortNumber>
  <HttpsPortNumber>18198</HttpsPortNumber>
  <EnableHttps>false</EnableHttps>
  <EnableRemoteAccess>false</EnableRemoteAccess>
  <EnableAutoUpdate>false</EnableAutoUpdate>
  <EnableAutomaticRestart>false</EnableAutomaticRestart>
  <LocalNetworkAddresses>
    <string>127.0.0.1</string>
  </LocalNetworkAddresses>
</ServerConfiguration>
X
