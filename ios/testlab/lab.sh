#!/bin/bash
# The iOS test lab's servers: lab.sh start|stop|status|restart [smb|labd|jellyfin|emby]
# Everything big is in $LAB (default ios/build/lab).
# All servers listen on 127.0.0.1 only and are stopped by their own pid files.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LAB="${LAB:-$(dirname "$HERE")/build/lab}"
RUN="$LAB/run"
ALL="smb labd jellyfin emby"
mkdir -p "$RUN" "$LAB/media" "$LAB/keys" "$LAB/bin"

# A pid file holds "pid start-time": a number that another process got
# later is never killed.
born() { ps -o lstart= -p "$1" 2>/dev/null; }
alive() {
  [ -f "$RUN/$1.pid" ] || return 1
  local pid when
  read -r pid when < "$RUN/$1.pid"
  [ -n "$pid" ] && [ -n "$when" ] && [ "$(born "$pid" | xargs)" = "$when" ]
}
launch() { # name command…
  local name="$1"; shift
  if alive "$name"; then echo "$name runs already"; return; fi
  # A session of its own: it outlives the shell and its process group.
  nohup perl -MPOSIX -e 'setsid(); exec @ARGV or die' "$@" >> "$RUN/$name.log" 2>&1 < /dev/null &
  local pid=$!
  disown "$pid" 2>/dev/null
  sleep 1
  echo "$pid $(born "$pid" | xargs)" > "$RUN/$name.pid"
  alive "$name" || { echo "$name did not start:"; tail -5 "$RUN/$name.log"; }
}
halt() {
  if ! alive "$1"; then rm -f "$RUN/$1.pid"; return; fi
  local pid _
  read -r pid _ < "$RUN/$1.pid"
  kill "$pid" 2>/dev/null
  for _ in $(seq 50); do alive "$1" || break; sleep 0.2; done
  alive "$1" && kill -9 "$pid"
  rm -f "$RUN/$1.pid"
  echo "$1 stopped"
}

# family: a process and everything it started.
family() {
  echo "$1"
  local c
  for c in $(pgrep -P "$1"); do family "$c"; done
}
# guard stops every server of ours that listens on anything but loopback
# (TCP, or UDP sockets that aren't connected). This Mac may be on a public
# network.
guard() {
  local p pid _ open wrong=0
  for p in $ALL; do
    alive "$p" || continue
    read -r pid _ < "$RUN/$p.pid"
    open=$( { lsof -nP -a -p "$(family "$pid" | paste -sd, -)" -iTCP -sTCP:LISTEN
              lsof -nP -a -p "$(family "$pid" | paste -sd, -)" -iUDP; } 2>/dev/null |
      awk '$1 != "COMMAND" && $0 !~ /->/ { n = ($NF ~ /^\(/) ? $(NF-1) : $NF
             if (n !~ /^127\.0\.0\.1:/ && n !~ /^\[::1\]:/) print $1, $8, n }' | sort -u)
    if [ -n "$open" ]; then
      echo "STOPPED $p: it was open to the network:"; echo "$open"
      halt "$p"; wrong=1
    fi
  done
  return $wrong
}
# watch keeps an eye on a start: some servers open more ports later.
watch() { local i; for i in 1 2 3 4 5; do sleep 1; guard || return 1; done; }

keys() {
  [ -f "$LAB/keys/sftp_host_key" ] || ssh-keygen -q -t ed25519 -N "" -C lab-host -f "$LAB/keys/sftp_host_key"
  [ -f "$LAB/keys/sftp_user" ] || ssh-keygen -q -t ed25519 -N "" -C lab-user -f "$LAB/keys/sftp_user"
  [ -f "$LAB/keys/sftp_user_passphrase" ] || ssh-keygen -q -t ed25519 -N "test123" -C lab-user-2 -f "$LAB/keys/sftp_user_passphrase"
}
venv() {
  [ -x "$LAB/venv/bin/python3" ] || /usr/bin/python3 -m venv "$LAB/venv"
  "$LAB/venv/bin/python3" -c 'import impacket' 2>/dev/null || "$LAB/venv/bin/python3" -m pip install -q impacket
}

start_smb() { venv; launch smb "$LAB/venv/bin/python3" "$HERE/smbserver.py" "$LAB/media"; }
start_labd() {
  keys
  (cd "$HERE" && go build -o "$LAB/bin/labd" ./cmd/labd) || exit 1
  launch labd "$LAB/bin/labd" -lab "$LAB"
}
start_jellyfin() {
  [ -x "$LAB/jellyfin/app/jellyfin" ] || { echo "jellyfin is not installed (jellyfin-setup.sh)"; return; }
  launch jellyfin "$HERE/mediaserver-run.sh" jellyfin "$LAB"
}
start_emby() {
  [ -d "$LAB/emby/app" ] || { echo "emby is not installed (emby-setup.sh)"; return; }
  launch emby "$HERE/mediaserver-run.sh" emby "$LAB"
}

table() {
  cat <<T

Account everywhere: test / test123

server    address      port   share / path                                   state
T
  row() { # name proc address port path [port behind the gate]
    local st=down
    if alive "$2" && nc -z 127.0.0.1 "${6:-$4}" 2>/dev/null; then st=up; fi
    printf '%-9s %-12s %-6s %-46s %s\n' "$1" "$3" "$4" "$5" "$st"
  }
  row SMB smb 127.0.0.1 18445 "share media" 18446
  row WebDAV labd 127.0.0.1 18080 "/dav (http)"
  row NFS labd 127.0.0.1 12049 "export /media, mount port 12049"
  row SFTP labd 127.0.0.1 12022 "/media (or the keys in $LAB/keys)"
  row FTP labd 127.0.0.1 12021 "/"
  row Jellyfin jellyfin 127.0.0.1 18096 "http" 18097
  [ -d "$LAB/emby/app" ] && row Emby emby 127.0.0.1 18196 "http" 18197
  row Plex labd 127.0.0.1 13240 "http, look-alike, token lab-plex-token"
  row IPTV labd 127.0.0.1 18800 "/playlist.m3u, guide /guide.xml"
  row Danmaku labd 127.0.0.1 18900 "/ (弹弹play look-alike)"
  row Control labd 127.0.0.1 18700 "/fail?proto=smb&mode=ok|slow|hang|drop|cut&kbps=  /status"
  echo
}

case "${1:-}" in
  start)   for p in ${2:-$ALL}; do "start_$p"; done; watch; r=$?; table; exit $r ;;
  stop)    for p in ${2:-$ALL}; do halt "$p"; done ;;
  restart) for p in ${2:-$ALL}; do halt "$p"; "start_$p"; done; watch; r=$?; table; exit $r ;;
  status)  guard; r=$?; table; exit $r ;;
  *) echo "usage: lab.sh start|stop|restart|status [smb|labd|jellyfin|emby]"; exit 2 ;;
esac
