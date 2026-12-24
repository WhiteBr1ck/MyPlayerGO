#!/bin/bash
# Installs Jellyfin's portable macOS build into the lab folder and writes
# its settings BEFORE its first start: 127.0.0.1 only, no discovery.
# mediaserver-setup.py sets up the account and the libraries afterwards.
set -eu
LAB="${LAB:-$(cd "$(dirname "$0")/.." && pwd)/build/lab}"
V=12.4
D="$LAB/downloads/jellyfin"
mkdir -p "$D" "$LAB/jellyfin"/{data,cache,config,log}
if [ ! -x "$LAB/jellyfin/app/jellyfin" ]; then
  [ -f "$D/jellyfin_$V-arm64.tar.xz" ] ||
    curl -fL --retry 5 -C - -o "$D/jellyfin_$V-arm64.tar.xz" "https://repo.jellyfin.org/files/server/macos/latest-stable/arm64/jellyfin_$V-arm64.tar.xz"
  rm -rf "$D/x"; mkdir "$D/x"
  tar -xJf "$D/jellyfin_$V-arm64.tar.xz" -C "$D/x"
  mv "$D/x/jellyfin" "$LAB/jellyfin/app"
fi
[ -f "$LAB/jellyfin/config/network.xml" ] || cat > "$LAB/jellyfin/config/network.xml" <<X
<?xml version="1.0" encoding="utf-8"?>
<NetworkConfiguration xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <BaseUrl />
  <EnableHttps>false</EnableHttps>
  <RequireHttps>false</RequireHttps>
  <InternalHttpPort>18097</InternalHttpPort>
  <InternalHttpsPort>18098</InternalHttpsPort>
  <PublicHttpPort>18096</PublicHttpPort>
  <AutoDiscovery>false</AutoDiscovery>
  <EnableUPnP>false</EnableUPnP>
  <EnableIPv4>true</EnableIPv4>
  <EnableIPv6>false</EnableIPv6>
  <EnableRemoteAccess>false</EnableRemoteAccess>
  <LocalNetworkSubnets>
    <string>127.0.0.1/32</string>
  </LocalNetworkSubnets>
  <LocalNetworkAddresses>
    <string>127.0.0.1</string>
  </LocalNetworkAddresses>
  <PublishedServerUriBySubnet>
    <string>all=http://127.0.0.1:18096</string>
  </PublishedServerUriBySubnet>
</NetworkConfiguration>
X
