#!/usr/bin/env bash
# Package MyPlayerGO for Linux x86-64:
#   dist/MyPlayerGO-<version>-linux-x64.AppImage
#   dist/MyPlayerGO-<version>-linux-x64.deb
#
#   BUILD_DIR=<folder> ./build/mpv/linux/build-mpv.sh      (once per mpv version)
#   BUILD_DIR=<folder> ./scripts/build-linux.sh [--skip-frontend]
#
# Runs on Linux with Go (the version in go.mod), npm, python3 and dpkg-deb.
# BUILD_DIR is the folder of build-mpv.sh and has to be on a Linux file system.
# MPG_TMDB_KEY or secrets/tmdb.key: a built-in TMDB key, as in the other builds.
#
# MYPLAYERGO_BINARY=<file>: package this program instead of building one, for a
# key that stays on another computer. It has to be of this commit and version;
# neither Go nor npm is needed then. Built there, after the frontend, with
#   CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags "-s -w
#     -X github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo.Version=<version>
#     -X github.com/WhiteBr1ck/MyPlayerGO/internal/scrape.BuiltinTMDBKey=<key>"
#     -o myplayergo ./cmd/myplayergo
#
# GTK 3 and WebKitGTK 4.1 come from the system. Everything else bundled is
# checked against the oldest systems supported, Ubuntu 22.04 and Debian 12:
# packaging fails when a program or library asks for more than they have.

set -euo pipefail

MAX_GLIBC=2.35
MAX_GLIBCXX=3.4.30
MAX_CXXABI=1.3.13

# The program that mounts an AppImage; a dated release, never "continuous".
RUNTIME_URL=https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
RUNTIME_SHA256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKIP_FRONTEND=0
for a in "$@"; do
  case "$a" in
    --skip-frontend) SKIP_FRONTEND=1 ;;
    *) echo "usage: BUILD_DIR=<folder> $0 [--skip-frontend]" >&2; exit 1 ;;
  esac
done
: "${BUILD_DIR:?set BUILD_DIR to the folder build-mpv.sh used}"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
RUNTIME_FILES="$BUILD_DIR/work/out"
MKSQUASHFS="$BUILD_DIR/tools/bin/mksquashfs"
for f in "$RUNTIME_FILES/mpv/mpv" "$RUNTIME_FILES/mediainfo/mediainfo" "$MKSQUASHFS"; do
  [ -e "$f" ] || { echo "error: $f is missing: run build/mpv/linux/build-mpv.sh first" >&2; exit 1; }
done
VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
NAME="MyPlayerGO-$VERSION-linux-x64"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$REPO_ROOT" log -1 --format=%ct)}"

BINARY="${MYPLAYERGO_BINARY:-}"
if [ -n "$BINARY" ]; then
  [ -f "$BINARY" ] || { echo "error: MYPLAYERGO_BINARY: no file $BINARY" >&2; exit 1; }
  BINARY="$(cd "$(dirname "$BINARY")" && pwd)/$(basename "$BINARY")"
else
  if [ "$SKIP_FRONTEND" -eq 0 ]; then
    (cd "$REPO_ROOT/frontend" && npm ci && npm run build)
  fi
  [ -f "$REPO_ROOT/frontend/dist/index.html" ] || { echo "error: the frontend is not built" >&2; exit 1; }
fi

TMDB_KEY="${MPG_TMDB_KEY:-}"
if [ -z "$TMDB_KEY" ] && [ -f "$REPO_ROOT/secrets/tmdb.key" ]; then
  TMDB_KEY="$(tr -d '[:space:]' < "$REPO_ROOT/secrets/tmdb.key")"
fi
LDFLAGS="-s -w -X github.com/WhiteBr1ck/MyPlayerGO/internal/buildinfo.Version=$VERSION"
if [ -n "$TMDB_KEY" ]; then
  printf '%s' "$TMDB_KEY" | grep -Eq '^[A-Za-z0-9._-]+$' || { echo "error: the TMDB key has unexpected characters" >&2; exit 1; }
  LDFLAGS="$LDFLAGS -X github.com/WhiteBr1ck/MyPlayerGO/internal/scrape.BuiltinTMDBKey=$TMDB_KEY"
fi

# 1. The program folder, the same in both packages.
cd "$BUILD_DIR"
rm -rf ./package
mkdir -p package/app package/files
APP="$BUILD_DIR/package/app"
if [ -n "$BINARY" ]; then
  cp "$BINARY" "$APP/myplayergo"
else
  (cd "$REPO_ROOT" && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags "$LDFLAGS" -o "$APP/myplayergo" ./cmd/myplayergo)
fi
chmod 755 "$APP/myplayergo"
# The right program? Its kind first: only then can it be asked.
python3 - "$APP/myplayergo" "$(git -C "$REPO_ROOT" rev-parse HEAD)" "$BINARY" <<'PY'
import re, sys

b = open(sys.argv[1], "rb").read()
if b[:5] != b"\x7fELF\x02" or b[18:20] != b"\x3e\x00":
    sys.exit("error: the program is not one for Linux x86-64")
if b"index.html" not in b or not re.search(rb"assets/index-[\w-]+\.js", b):
    sys.exit("error: the program was built without the frontend")
# Paths of whoever built it (a build without -trimpath).
if m := re.search(rb"(?:/home/|/Users/|[A-Za-z]:[/\\]Users[/\\])[^\x00\"'<> ]{0,60}\.go\b", b):
    sys.exit("error: the program carries paths of the computer it was built on (-trimpath): " + m[0].decode("latin-1"))
if sys.argv[3]:
    # Go notes the commit, unless it was built outside of git.
    rev, dirty = re.search(rb"vcs\.revision=([0-9a-f]{40})", b), b"vcs.modified=true" in b
    if not rev:
        print("==> the program doesn't say of which commit it is")
    elif rev[1].decode() != sys.argv[2]:
        sys.exit(f"error: the program is of commit {rev[1].decode()[:9]}, not {sys.argv[2][:9]}")
    elif dirty:
        print("==> the program was built from this commit with changes to its files")
PY
SAYS="$("$APP/myplayergo" --version)"
case "$SAYS" in
  "MyPlayerGO $VERSION, "*) echo "==> $SAYS" ;;
  *) echo "error: the program is not version $VERSION: $SAYS" >&2; exit 1 ;;
esac
mkdir "$APP/runtime"
cp -r "$RUNTIME_FILES/mpv" "$RUNTIME_FILES/mediainfo" "$APP/runtime/"
cp "$REPO_ROOT/LICENSE" "$REPO_ROOT/THIRD_PARTY_NOTICES.md" "$APP/"
# An installed copy: its data goes to the user's own folder (internal/store).
: > "$APP/MyPlayerGO.installed"

# Icons and the desktop entry.
SHARE="$BUILD_DIR/package/files/share"
for s in 16 24 32 48 64 96 128 256; do
  install -Dm644 "$REPO_ROOT/assets/brand/icon/icon-$s.png" "$SHARE/icons/hicolor/${s}x${s}/apps/myplayergo.png"
done
install -Dm644 "$REPO_ROOT/build/linux/myplayergo.desktop" "$SHARE/applications/myplayergo.desktop"

# The same rights whatever file system the sources were on.
find package -type d -exec chmod 755 {} +
find package -type f -exec chmod 644 {} +
chmod 755 "$APP/myplayergo" "$APP/runtime/mpv/mpv" "$APP/runtime/mpv/bin/mpv" "$APP/runtime/mediainfo/mediainfo"

# 2. Old enough for the systems supported?
python3 - "$APP" "$MAX_GLIBC" "$MAX_GLIBCXX" "$MAX_CXXABI" <<'PY'
import os, re, subprocess, sys

root = sys.argv[1]
limits = dict(zip(("GLIBC", "GLIBCXX", "CXXABI"), sys.argv[2:]))
num = lambda v: tuple(int(x) for x in v.split("."))
top = {k: ("0", "") for k in limits}
bad = count = 0
for d, _, files in os.walk(root):
    for f in files:
        p = os.path.join(d, f)
        with open(p, "rb") as fh:
            if fh.read(4) != b"\x7fELF":
                continue
        count += 1
        out = subprocess.check_output(["readelf", "-VW", p], text=True, stderr=subprocess.DEVNULL)
        # Only what the file needs, not the versions a library defines.
        need = out.split("Version needs section", 1)[-1] if "Version needs section" in out else ""
        for kind, v in re.findall(r"Name: (GLIBC|GLIBCXX|CXXABI)_([0-9.]+)", need):
            if num(v) > num(top[kind][0]):
                top[kind] = (v, os.path.relpath(p, root))
            if num(v) > num(limits[kind]):
                print(f"error: {os.path.relpath(p, root)} needs {kind}_{v}, newer than {limits[kind]}", file=sys.stderr)
                bad = 1
if count < 10:
    sys.exit("error: hardly any programs found to check")
print(f"==> {count} programs and libraries checked; newest needed:",
      ", ".join(f"{k}_{v} ({p})" for k, (v, p) in top.items() if p))
sys.exit(bad)
PY
if find package -iname '*nvidia*' -o -iname '*libcuda*' -o -iname '*nvcuvid*' | grep .; then
  echo "error: NVIDIA files must not be packaged" >&2
  exit 1
fi

mkdir -p "$REPO_ROOT/dist"

# 3. The .deb.
DEB="$BUILD_DIR/package/deb"
mkdir -p "$DEB/DEBIAN" "$DEB/opt" "$DEB/usr/bin" "$DEB/usr/share/doc/myplayergo"
cp -r "$APP" "$DEB/opt/MyPlayerGO"
cp -r "$SHARE/." "$DEB/usr/share/"
ln -s ../../opt/MyPlayerGO/myplayergo "$DEB/usr/bin/myplayergo"
cat > "$DEB/usr/share/doc/myplayergo/copyright" <<TXT
MyPlayerGO, https://github.com/WhiteBr1ck/MyPlayerGO
GNU General Public License, version 3 or later: /opt/MyPlayerGO/LICENSE
(also /usr/share/common-licenses/GPL-3).
Bundled programs and libraries: /opt/MyPlayerGO/THIRD_PARTY_NOTICES.md,
/opt/MyPlayerGO/runtime/mpv/licenses, /opt/MyPlayerGO/runtime/mediainfo/licenses.
TXT
cat > "$DEB/DEBIAN/control" <<TXT
Package: myplayergo
Version: $VERSION
Architecture: amd64
Section: video
Priority: optional
Maintainer: WhiteBr1ck <contact@whitebr1ck.com>
Homepage: https://github.com/WhiteBr1ck/MyPlayerGO
Installed-Size: $(du -sk "$DEB/opt" "$DEB/usr" | awk '{s+=$1} END {print s}')
Depends: libc6 (>= $MAX_GLIBC), libstdc++6 (>= 12), libgcc-s1, libgtk-3-0t64 | libgtk-3-0, libwebkit2gtk-4.1-0, libasound2t64 | libasound2, libegl1, libgl1, libdrm2, libx11-6, libx11-xcb1, libxcb1, libxcb-dri3-0, libxext6, libxfixes3, libxrandr2, fontconfig, ca-certificates
Recommends: libayatana-appindicator3-1, fonts-noto-cjk, mesa-vulkan-drivers, va-driver-all, xdg-utils
Description: media player for local files, network shares and media servers
 Plays local files, SMB, WebDAV, NFS, SFTP and FTP shares, and Jellyfin, Emby
 and Plex servers, with mpv.
TXT
find "$DEB" -type d -exec chmod 755 {} +
chmod 644 "$DEB/DEBIAN/control" "$DEB/usr/share/doc/myplayergo/copyright"
dpkg-deb --root-owner-group -Zxz --build "$DEB" "$REPO_ROOT/dist/$NAME.deb"

# 4. The AppImage: a mounting program followed by the folder as a squashfs.
RUNTIME="$BUILD_DIR/src/appimage-runtime-20251108"
if [ ! -f "$RUNTIME" ]; then
  curl -fsSL --retry 5 --retry-all-errors "$RUNTIME_URL" -o "$RUNTIME.tmp"
  mv "$RUNTIME.tmp" "$RUNTIME"
fi
echo "$RUNTIME_SHA256  $RUNTIME" | sha256sum -c --quiet
DIR="$BUILD_DIR/package/AppDir"
mkdir -p "$DIR/usr/lib"
cp -r "$APP" "$DIR/usr/lib/MyPlayerGO"
cp -r "$SHARE" "$DIR/usr/share"
ln -s usr/lib/MyPlayerGO/myplayergo "$DIR/AppRun"
cp "$SHARE/applications/myplayergo.desktop" "$DIR/myplayergo.desktop"
cp "$SHARE/icons/hicolor/256x256/apps/myplayergo.png" "$DIR/myplayergo.png"
ln -s myplayergo.png "$DIR/.DirIcon"
"$MKSQUASHFS" "$DIR" package/app.squashfs -root-owned -noappend -no-progress -quiet -comp zstd -Xcompression-level 19 -b 1M
cat "$RUNTIME" package/app.squashfs > package/app.AppImage
chmod 755 package/app.AppImage
cp package/app.AppImage "$REPO_ROOT/dist/$NAME.AppImage"

(cd "$REPO_ROOT/dist" && ls -l "$NAME".* && sha256sum "$NAME.AppImage" "$NAME.deb")
