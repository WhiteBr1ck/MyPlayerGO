#!/bin/sh
# Starts MyPlayerGO's mpv. Its libraries were built for another place than
# this folder: tell them where the system keeps its fonts, video drivers,
# keyboard layouts and certificates. (The app looks for the next line to know this is its own mpv:
# internal/mpv/httpdisc.go. The build puts it here once the program has it.)
# Opening Blu-ray folder over HTTP.
here=$(dirname "$(readlink -f "$0")")

export FONTCONFIG_PATH="${FONTCONFIG_PATH:-/etc/fonts}"
export LIBVA_DRIVERS_PATH="${LIBVA_DRIVERS_PATH:-/usr/lib/x86_64-linux-gnu/dri:/usr/lib64/dri-nonfree:/usr/lib64/dri-freeworld:/usr/lib64/dri:/usr/lib/dri}"
export XKB_CONFIG_ROOT="${XKB_CONFIG_ROOT:-/usr/share/X11/xkb}"

for ca in /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt /etc/ssl/ca-bundle.pem /etc/ssl/cert.pem; do
  [ -r "$ca" ] && set -- "--tls-ca-file=$ca" "$@" && break
done
exec "$here/bin/mpv" "$@"
