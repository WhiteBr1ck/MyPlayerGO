#!/usr/bin/env bash
# Prepare a self-contained macOS dependency sysroot (dist/deps-arm64 or
# dist/deps-x64) plus host-architecture build tools (dist/tools-host) using
# pinned conda-forge explicit lock files via pinned standalone micromamba, then
# build the three small libraries not packaged on conda-forge (libudfread,
# uchardet, libvmaf) for the target architecture with
# -mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET:-14.0}, and extract the
# matching slice from the official universal MediaInfo CLI package.
#
# Works without sudo, without Rosetta, and without touching /opt/homebrew or
# /usr/local — for native arm64 on Apple Silicon, native x86_64 on Intel Macs /
# CI runners, and cross-compiling x86_64 on Apple Silicon.
#
# Refreshing the pinned lock files:
#   1. To bump micromamba, update MICROMAMBA_VERSION and both platform SHA-256
#      digests from https://github.com/mamba-org/micromamba-releases/releases
#      (SHA-256 of micromamba-osx-arm64.tar.bz2 and micromamba-osx-64.tar.bz2).
#   2. To refresh the conda-forge explicit locks, resolve fresh temporary
#      environments and export exact URLs + SHA-256 digests:
#        TMP="$(mktemp -d)"
#        for sub in osx-arm64 osx-64; do
#          "$MAMBA_BIN" create -y --no-rc -p "$TMP/deps-$sub" --platform "$sub" \
#            -c conda-forge --override-channels \
#            dav1d-devel libjpeg-turbo libjxl lame libvpx openssl libopus svt-av1 \
#            x264 x265 xz libplacebo shaderc moltenvk libvulkan-loader \
#            libvulkan-headers libass luajit freetype fontconfig expat \
#            harfbuzz lcms2 libpng zlib
#          { printf '# platform: %s\n@EXPLICIT\n' "$sub"; \
#            "$MAMBA_BIN" list -p "$TMP/deps-$sub" --explicit --sha256 | grep '^https://'; \
#          } > "build/mpv/macos/conda-deps-${sub}.lock"
#        done
#        for sub in osx-arm64 osx-64; do
#          "$MAMBA_BIN" create -y --no-rc -p "$TMP/tools-$sub" --platform "$sub" \
#            -c conda-forge --override-channels \
#            nasm cmake meson ninja pkg-config
#          { printf '# platform: %s\n@EXPLICIT\n' "$sub"; \
#            "$MAMBA_BIN" list -p "$TMP/tools-$sub" --explicit --sha256 | grep '^https://'; \
#          } > "build/mpv/macos/conda-tools-${sub}.lock"
#        done
#        rm -rf "$TMP"
#   3. Rebuild from empty dist/deps-<arch> and dist/tools-host with --force
#      and re-run build-libmpv.sh + build-macos-app.sh Mach-O verification.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

RAW_ARCH="${TARGET_ARCH:-$(uname -m)}"
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --arch)
      if [ $# -lt 2 ]; then
        echo "usage: $0 [--arch <arm64|x64|amd64|x86_64>] [--force]" >&2
        exit 1
      fi
      RAW_ARCH="$2"
      shift 2
      ;;
    --arch=*)
      RAW_ARCH="${1#--arch=}"
      shift
      ;;
    --force) FORCE=1; shift ;;
    *)
      echo "usage: $0 [--arch <arm64|x64|amd64|x86_64>] [--force]" >&2
      exit 1
      ;;
  esac
done

HOST_ARCH="$(uname -m)"
case "$RAW_ARCH" in
  arm64|aarch64)
    TARGET_ARCH="arm64"
    ARCH_SHORT="arm64"
    CONDA_SUBDIR_TARGET="osx-arm64"
    DEFAULT_DEPS_PREFIX="$REPO_ROOT/dist/deps-arm64"
    DEFAULT_DEPS_LOCK="$SCRIPT_DIR/conda-deps-osx-arm64.lock"
    DEFAULT_BUILD_DIR="${TMPDIR:-/tmp}/myplayergo-arm64-deps-build"
    ;;
  x86_64|amd64|x64)
    TARGET_ARCH="x86_64"
    ARCH_SHORT="x64"
    CONDA_SUBDIR_TARGET="osx-64"
    DEFAULT_DEPS_PREFIX="${X64_DEPS_PREFIX:-$REPO_ROOT/dist/deps-x64}"
    DEFAULT_DEPS_LOCK="$SCRIPT_DIR/conda-deps-osx-64.lock"
    DEFAULT_BUILD_DIR="${TMPDIR:-/tmp}/myplayergo-x64-deps-build"
    ;;
  *)
    echo "error: unsupported macOS architecture '$RAW_ARCH' (expected arm64 or x86_64)" >&2
    exit 1
    ;;
esac

IS_CROSS=0
if [ "$HOST_ARCH" != "$TARGET_ARCH" ]; then
  if [ "$HOST_ARCH" = "arm64" ] && [ "$TARGET_ARCH" = "x86_64" ]; then
    IS_CROSS=1
  else
    echo "error: unsupported cross-compile from host '$HOST_ARCH' to '$TARGET_ARCH'" >&2
    exit 1
  fi
fi

export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"
DEPS_PREFIX="${DEPS_PREFIX:-$DEFAULT_DEPS_PREFIX}"
TOOLS_PREFIX="${TOOLS_PREFIX:-$REPO_ROOT/dist/tools-host}"
DEPS_BUILD_DIR="${DEPS_BUILD_DIR:-$DEFAULT_BUILD_DIR}"

MICROMAMBA_VERSION="${MICROMAMBA_VERSION:-2.10.0-1}"
case "$HOST_ARCH" in
  arm64|aarch64)
    MAMBA_SUBDIR="osx-arm64"
    DEFAULT_MICROMAMBA_SHA256="9288bb5412a65b1f71ee0651292750fe53c91bd49561707a5d4d164d6afdeb6f"
    ;;
  x86_64)
    MAMBA_SUBDIR="osx-64"
    DEFAULT_MICROMAMBA_SHA256="535116f6c9ef426f43ca9500615954951fc6f0664f98d43f0d20bc02d6ee8acf"
    ;;
  *)
    echo "error: unsupported host architecture '$HOST_ARCH'" >&2
    exit 1
    ;;
esac
MICROMAMBA_URL="${MICROMAMBA_URL:-https://github.com/mamba-org/micromamba-releases/releases/download/${MICROMAMBA_VERSION}/micromamba-${MAMBA_SUBDIR}.tar.bz2}"
MICROMAMBA_SHA256="${MICROMAMBA_SHA256:-$DEFAULT_MICROMAMBA_SHA256}"

DEPS_LOCK_FILE="${DEPS_LOCK_FILE:-$DEFAULT_DEPS_LOCK}"
TOOLS_LOCK_FILE="${TOOLS_LOCK_FILE:-$SCRIPT_DIR/conda-tools-${MAMBA_SUBDIR}.lock}"
for lock in "$DEPS_LOCK_FILE" "$TOOLS_LOCK_FILE"; do
  if [ ! -f "$lock" ]; then
    echo "error: required conda explicit lock file not found: $lock" >&2
    exit 1
  fi
done

LIBUDFREAD_VERSION="${LIBUDFREAD_VERSION:-1.2.0}"
LIBUDFREAD_URL="${LIBUDFREAD_URL:-https://code.videolan.org/videolan/libudfread/-/archive/${LIBUDFREAD_VERSION}/libudfread-${LIBUDFREAD_VERSION}.tar.bz2}"
LIBUDFREAD_SHA256="${LIBUDFREAD_SHA256:-b7febc6c05af412d0dac20039a76438739986be9b22f8451a4babe69e06a2543}"

UCHARDET_VERSION="${UCHARDET_VERSION:-0.0.8}"
UCHARDET_URL="${UCHARDET_URL:-https://www.freedesktop.org/software/uchardet/releases/uchardet-${UCHARDET_VERSION}.tar.xz}"
UCHARDET_SHA256="${UCHARDET_SHA256:-e97a60cfc00a1c147a674b097bb1422abd9fa78a2d9ce3f3fdcc2e78a34ac5f0}"

LIBVMAF_VERSION="${LIBVMAF_VERSION:-3.2.1}"
LIBVMAF_URL="${LIBVMAF_URL:-https://github.com/Netflix/vmaf/archive/refs/tags/v${LIBVMAF_VERSION}.tar.gz}"
LIBVMAF_SHA256="${LIBVMAF_SHA256:-5df7386911bc15fd1ca783132528748d219768ae4fc5f8e0b61184f041648092}"

# Official MediaArea universal macOS CLI (BSD-2-Clause): links only macOS
# system libraries (CoreFoundation, libz, libc++, libSystem) and supports HTTP
# URLs via system libcurl, avoiding conda-forge's libmediainfo -> libcurl ->
# libpsl -> libicudata (~32 MB) dependency chain.
MEDIAINFO_VERSION="${MEDIAINFO_VERSION:-26.12}"
MEDIAINFO_DMG_URL="${MEDIAINFO_DMG_URL:-https://mediaarea.net/download/binary/mediainfo/${MEDIAINFO_VERSION}/MediaInfo_CLI_${MEDIAINFO_VERSION}_Mac.dmg}"
MEDIAINFO_DMG_SHA256="${MEDIAINFO_DMG_SHA256:-18b2943fe085714c67138740f9a2c4664eca6c2cc2cebc3825c3749488098e9b}"

TOOLS_STAMP_FILE="$TOOLS_PREFIX/.myplayergo-tools-v5"
TOOLS_FINGERPRINT="$(printf '%s\n' "$MICROMAMBA_VERSION" | cat - "$TOOLS_LOCK_FILE" | shasum -a 256 | awk '{print $1}')"

STAMP_FILE="$DEPS_PREFIX/.myplayergo-${ARCH_SHORT}-deps-v5"
LOCK_FINGERPRINT="$(printf '%s\n%s\n' "$TARGET_ARCH" "$MACOSX_DEPLOYMENT_TARGET" | cat - "$SCRIPT_DIR/setup-deps.sh" "$DEPS_LOCK_FILE" "$TOOLS_LOCK_FILE" | shasum -a 256 | awk '{print $1}')"
if [ "$FORCE" -eq 0 ] \
  && [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE")" = "$LOCK_FINGERPRINT" ] \
  && [ -f "$TOOLS_STAMP_FILE" ] && [ "$(cat "$TOOLS_STAMP_FILE")" = "$TOOLS_FINGERPRINT" ] \
  && [ -x "$TOOLS_PREFIX/tool-bin/nasm" ] && [ -x "$TOOLS_PREFIX/tool-bin/meson" ] \
  && [ -x "$TOOLS_PREFIX/tool-bin/pkg-config" ]; then
  echo "==> Reusing existing ${TARGET_ARCH} sysroot at $DEPS_PREFIX (pass --force to rebuild)"
  exit 0
fi

for tool in curl tar shasum clang clang++ xcrun lipo vtool hdiutil pkgutil python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required tool '$tool' not found in PATH" >&2
    exit 1
  fi
done

fetch_verified() {
  local url="$1"
  local dst="$2"
  local sha="$3"
  if [ ! -f "$dst" ]; then
    echo "==> Downloading $(basename "$dst")..."
    curl -fsSL "$url" -o "$dst.tmp"
    mv "$dst.tmp" "$dst"
  fi
  local got
  got="$(shasum -a 256 "$dst" | awk '{print $1}')"
  if [ "$got" != "$sha" ]; then
    echo "error: SHA-256 mismatch for $dst (expected $sha, got $got)" >&2
    exit 1
  fi
}

mkdir -p "$DEPS_BUILD_DIR/bin" "$DEPS_BUILD_DIR/src" "$DEPS_BUILD_DIR/mamba-root"
MAMBA_TAR="$DEPS_BUILD_DIR/src/micromamba-${MICROMAMBA_VERSION}-${MAMBA_SUBDIR}.tar.bz2"
MAMBA_BIN="$DEPS_BUILD_DIR/bin/micromamba-${MICROMAMBA_VERSION}-${MAMBA_SUBDIR}"
if [ "$FORCE" -eq 1 ] || [ ! -x "$MAMBA_BIN" ]; then
  fetch_verified "$MICROMAMBA_URL" "$MAMBA_TAR" "$MICROMAMBA_SHA256"
  echo "==> Extracting micromamba $MICROMAMBA_VERSION ($MAMBA_SUBDIR)..."
  rm -rf "$DEPS_BUILD_DIR/mamba-extract"
  mkdir -p "$DEPS_BUILD_DIR/mamba-extract"
  tar -xjf "$MAMBA_TAR" -C "$DEPS_BUILD_DIR/mamba-extract" bin/micromamba
  mv "$DEPS_BUILD_DIR/mamba-extract/bin/micromamba" "$MAMBA_BIN"
  chmod 755 "$MAMBA_BIN"
  rm -rf "$DEPS_BUILD_DIR/mamba-extract"
fi

if [ "$FORCE" -eq 1 ] || [ ! -f "$TOOLS_STAMP_FILE" ] || [ "$(cat "$TOOLS_STAMP_FILE")" != "$TOOLS_FINGERPRINT" ] \
  || [ ! -x "$TOOLS_PREFIX/bin/nasm" ] || [ ! -x "$TOOLS_PREFIX/bin/cmake" ] \
  || [ ! -x "$TOOLS_PREFIX/bin/meson" ] || [ ! -x "$TOOLS_PREFIX/bin/ninja" ] \
  || [ ! -x "$TOOLS_PREFIX/bin/pkg-config.bin" ]; then
  echo "==> Installing pinned host build tools ($MAMBA_SUBDIR) from $(basename "$TOOLS_LOCK_FILE") into $TOOLS_PREFIX..."
  rm -rf "$TOOLS_PREFIX"
  "$MAMBA_BIN" create -y --no-rc -r "$DEPS_BUILD_DIR/mamba-root" -p "$TOOLS_PREFIX" --file "$TOOLS_LOCK_FILE"
  printf '%s\n' "$TOOLS_FINGERPRINT" > "$TOOLS_STAMP_FILE"
fi

# Expose only the five build tools in tool-bin (and bypass conda-forge's
# pkg-config wrapper, which appends $TOOLS_PREFIX/lib/pkgconfig to
# PKG_CONFIG_LIBDIR) so incidental host libraries in $TOOLS_PREFIX (such as
# cmake's libcurl/curl-config) never leak into native target builds.
mkdir -p "$TOOLS_PREFIX/tool-bin"
for t in nasm cmake meson ninja; do
  ln -sf "../bin/$t" "$TOOLS_PREFIX/tool-bin/$t"
done
ln -sf "../bin/pkg-config.bin" "$TOOLS_PREFIX/tool-bin/pkg-config"

export PATH="$TOOLS_PREFIX/tool-bin:$PATH"

if [ "$FORCE" -eq 1 ] || [ ! -f "$STAMP_FILE" ] || [ "$(cat "$STAMP_FILE")" != "$LOCK_FINGERPRINT" ]; then
  rm -rf "$DEPS_PREFIX"
fi

if [ ! -f "$DEPS_PREFIX/lib/libMoltenVK.dylib" ] || [ ! -f "$DEPS_PREFIX/lib/pkgconfig/dav1d.pc" ] || [ ! -f "$DEPS_PREFIX/lib/pkgconfig/harfbuzz.pc" ] || [ ! -f "$DEPS_PREFIX/lib/pkgconfig/libjxl.pc" ]; then
  echo "==> Installing pinned conda-forge ${CONDA_SUBDIR_TARGET} sysroot from $(basename "$DEPS_LOCK_FILE") into $DEPS_PREFIX..."
  rm -rf "$DEPS_PREFIX"
  CONDA_SUBDIR="$CONDA_SUBDIR_TARGET" "$MAMBA_BIN" create -y --no-rc -r "$DEPS_BUILD_DIR/mamba-root" -p "$DEPS_PREFIX" --file "$DEPS_LOCK_FILE"
fi

# Keep each conda-forge package's licence texts inside the sysroot so
# build-macos-app.sh can bundle them even after DEPS_BUILD_DIR is removed.
mkdir -p "$DEPS_PREFIX/share/licenses"
python3 - "$DEPS_PREFIX" "$DEPS_BUILD_DIR/mamba-root/pkgs" <<'PYEOF'
import glob, json, os, shutil, sys

deps_prefix, pkgs_dir = sys.argv[1:3]
meta_dir = os.path.join(deps_prefix, "conda-meta")
lic_root = os.path.join(deps_prefix, "share", "licenses")
for fn in sorted(os.listdir(meta_dir)):
    if not fn.endswith(".json"):
        continue
    with open(os.path.join(meta_dir, fn), encoding="utf-8") as fh:
        m = json.load(fh)
    name = m.get("name", "")
    if not name:
        continue
    cands = []
    ext = m.get("extracted_package_dir", "")
    if ext:
        cands.append(os.path.join(ext, "info", "licenses"))
    dist = f'{name}-{m.get("version", "")}-{m.get("build", "")}'
    cands.extend(glob.glob(os.path.join(pkgs_dir, "**", dist, "info", "licenses"), recursive=True))
    src = next((c for c in cands if os.path.isdir(c)), None)
    if src:
        dst = os.path.join(lic_root, name)
        if os.path.exists(dst):
            shutil.rmtree(dst)
        shutil.copytree(src, dst)
PYEOF

# Remove headers that shadow macOS SDK system modules (the same keg-only set
# Homebrew hides from /opt/homebrew/include) so Swift's Darwin module imports
# cleanly when mpv passes -I$DEPS_PREFIX/include.
for item in \
  curses.h cursesapp.h cursesf.h cursesm.h cursesp.h cursesw.h cursslk.h \
  eti.h etip.h form.h menu.h ncurses.h ncurses_dll.h nc_tparm.h panel.h \
  term.h term_entry.h termcap.h tic.h unctrl.h \
  editline histedit.h krb5 krb5.h gssapi gssapi.h com_err.h profile.h \
  curl iconv.h libcharset.h localcharset.h bzlib.h zlib.h zconf.h; do
  rm -rf "$DEPS_PREFIX/include/$item"
done

SDK_PATH="$(xcrun --show-sdk-path)"
cat > "$DEPS_PREFIX/lib/pkgconfig/libxml-2.0.pc" <<EOF
prefix=/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=${SDK_PATH}/usr/include

Name: libXML
Version: 2.9.13
Description: macOS SDK XML library
Libs: -lxml2
Cflags: -I\${includedir}/libxml2
EOF

CURL_SDK_VER="$(/usr/bin/curl-config --version 2>/dev/null | awk '{print $2}')"
CURL_SDK_VER="${CURL_SDK_VER:-8.1.2}"
cat > "$DEPS_PREFIX/lib/pkgconfig/libcurl.pc" <<EOF
prefix=/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=${SDK_PATH}/usr/include

Name: libcurl
Description: macOS SDK libcurl
Version: ${CURL_SDK_VER}
Libs: -lcurl
Cflags:
EOF

MESON_MACHINE_ARGS=()
if [ "$IS_CROSS" -eq 1 ]; then
  MACHINE_FILE="$DEPS_BUILD_DIR/meson-cross-${TARGET_ARCH}.ini"
  cat > "$MACHINE_FILE" <<EOF
[binaries]
c = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objc = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objcpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
ar = 'ar'
strip = 'strip'
pkg-config = '${TOOLS_PREFIX}/tool-bin/pkg-config'
nasm = '${TOOLS_PREFIX}/tool-bin/nasm'

[built-in options]
c_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
c_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']

[host_machine]
system = 'darwin'
cpu_family = '${TARGET_ARCH}'
cpu = '${TARGET_ARCH}'
endian = 'little'
EOF
  MESON_MACHINE_ARGS=(--cross-file "$MACHINE_FILE")
else
  MACHINE_FILE="$DEPS_BUILD_DIR/meson-native-${TARGET_ARCH}.ini"
  cat > "$MACHINE_FILE" <<EOF
[binaries]
c = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objc = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objcpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
ar = 'ar'
strip = 'strip'
pkg-config = '${TOOLS_PREFIX}/tool-bin/pkg-config'
nasm = '${TOOLS_PREFIX}/tool-bin/nasm'

[built-in options]
c_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
c_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
EOF
  MESON_MACHINE_ARGS=(--native-file "$MACHINE_FILE")
fi

export PKG_CONFIG_LIBDIR="$DEPS_PREFIX/lib/pkgconfig:$DEPS_PREFIX/share/pkgconfig"
unset PKG_CONFIG_PATH || true

# 1. libudfread 1.2.0 (Meson, LGPL-2.1+)
UDF_TAR="$DEPS_BUILD_DIR/src/libudfread-${LIBUDFREAD_VERSION}.tar.bz2"
fetch_verified "$LIBUDFREAD_URL" "$UDF_TAR" "$LIBUDFREAD_SHA256"
echo "==> Building libudfread $LIBUDFREAD_VERSION ($TARGET_ARCH)..."
rm -rf "$DEPS_BUILD_DIR/libudfread-${LIBUDFREAD_VERSION}" "$DEPS_BUILD_DIR/build-udfread"
tar -xjf "$UDF_TAR" -C "$DEPS_BUILD_DIR"
meson setup "$DEPS_BUILD_DIR/build-udfread" "$DEPS_BUILD_DIR/libudfread-${LIBUDFREAD_VERSION}" \
  --prefix="$DEPS_PREFIX" \
  --libdir=lib \
  --buildtype=release \
  -Ddefault_library=shared \
  -Denable_examples=false \
  "${MESON_MACHINE_ARGS[@]}"
meson compile -C "$DEPS_BUILD_DIR/build-udfread"
meson install -C "$DEPS_BUILD_DIR/build-udfread"
mkdir -p "$DEPS_PREFIX/share/licenses/libudfread"
cp "$DEPS_BUILD_DIR/libudfread-${LIBUDFREAD_VERSION}/COPYING" "$DEPS_PREFIX/share/licenses/libudfread/COPYING"

# 2. uchardet 0.0.8 (CMake, MPL-1.1 / GPL-2+ / LGPL-2.1+)
UCH_TAR="$DEPS_BUILD_DIR/src/uchardet-${UCHARDET_VERSION}.tar.xz"
fetch_verified "$UCHARDET_URL" "$UCH_TAR" "$UCHARDET_SHA256"
echo "==> Building uchardet $UCHARDET_VERSION ($TARGET_ARCH)..."
rm -rf "$DEPS_BUILD_DIR/uchardet-${UCHARDET_VERSION}" "$DEPS_BUILD_DIR/build-uchardet"
tar -xJf "$UCH_TAR" -C "$DEPS_BUILD_DIR"
cmake -S "$DEPS_BUILD_DIR/uchardet-${UCHARDET_VERSION}" -B "$DEPS_BUILD_DIR/build-uchardet" \
  -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$DEPS_PREFIX" \
  -DCMAKE_INSTALL_LIBDIR=lib \
  -DCMAKE_OSX_ARCHITECTURES="$TARGET_ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DBUILD_SHARED_LIBS=ON \
  -DBUILD_STATIC=OFF \
  -DBUILD_BINARY=OFF \
  -DBUILD_TESTING=OFF
cmake --build "$DEPS_BUILD_DIR/build-uchardet"
cmake --install "$DEPS_BUILD_DIR/build-uchardet"
mkdir -p "$DEPS_PREFIX/share/licenses/uchardet"
cp "$DEPS_BUILD_DIR/uchardet-${UCHARDET_VERSION}/COPYING" "$DEPS_PREFIX/share/licenses/uchardet/COPYING"

# 3. libvmaf 3.2.1 (Meson, BSD-2-Clause-Patent)
VMAF_TAR="$DEPS_BUILD_DIR/src/vmaf-${LIBVMAF_VERSION}.tar.gz"
fetch_verified "$LIBVMAF_URL" "$VMAF_TAR" "$LIBVMAF_SHA256"
echo "==> Building libvmaf $LIBVMAF_VERSION ($TARGET_ARCH)..."
rm -rf "$DEPS_BUILD_DIR/vmaf-${LIBVMAF_VERSION}" "$DEPS_BUILD_DIR/build-vmaf"
tar -xzf "$VMAF_TAR" -C "$DEPS_BUILD_DIR"
meson setup "$DEPS_BUILD_DIR/build-vmaf" "$DEPS_BUILD_DIR/vmaf-${LIBVMAF_VERSION}/libvmaf" \
  --prefix="$DEPS_PREFIX" \
  --libdir=lib \
  --buildtype=release \
  -Ddefault_library=shared \
  -Denable_tests=false \
  -Denable_docs=false \
  -Dbuilt_in_models=true \
  "${MESON_MACHINE_ARGS[@]}"
meson compile -C "$DEPS_BUILD_DIR/build-vmaf"
meson install -C "$DEPS_BUILD_DIR/build-vmaf"
mkdir -p "$DEPS_PREFIX/share/licenses/libvmaf"
cp "$DEPS_BUILD_DIR/vmaf-${LIBVMAF_VERSION}/LICENSE" "$DEPS_PREFIX/share/licenses/libvmaf/LICENSE"

# 4. Official MediaInfo CLI (BSD-2-Clause, thinned to TARGET_ARCH; avoids conda libcurl/icu chain)
MI_DMG="$DEPS_BUILD_DIR/src/MediaInfo_CLI_${MEDIAINFO_VERSION}_Mac.dmg"
fetch_verified "$MEDIAINFO_DMG_URL" "$MI_DMG" "$MEDIAINFO_DMG_SHA256"
echo "==> Extracting official MediaInfo CLI $MEDIAINFO_VERSION ($TARGET_ARCH slice)..."
MI_MNT="$DEPS_BUILD_DIR/mi-mnt"
MI_PKG="$DEPS_BUILD_DIR/mi-pkg"
hdiutil detach -force "$MI_MNT" >/dev/null 2>&1 || true
rm -rf "$MI_MNT" "$MI_PKG"
mkdir -p "$MI_MNT" "$DEPS_PREFIX/bin"
hdiutil attach -nobrowse -readonly -mountpoint "$MI_MNT" "$MI_DMG" >/dev/null
cleanup_mi_mnt() {
  hdiutil detach -force "$MI_MNT" >/dev/null 2>&1 || true
}
trap cleanup_mi_mnt EXIT
pkgutil --expand-full "$MI_MNT"/*.pkg "$MI_PKG"
MI_UNI="$(find "$MI_PKG" -name mediainfo -type f | head -n 1)"
if [ -z "$MI_UNI" ]; then
  echo "error: mediainfo binary not found inside $MI_DMG" >&2
  exit 1
fi
lipo -thin "$TARGET_ARCH" "$MI_UNI" -output "$DEPS_PREFIX/bin/mediainfo"
chmod 755 "$DEPS_PREFIX/bin/mediainfo"
cleanup_mi_mnt
trap - EXIT
rm -rf "$MI_MNT" "$MI_PKG"

echo "==> Verifying ${TARGET_ARCH} sysroot architectures, minos <= ${MACOSX_DEPLOYMENT_TARGET}, and pkg-config modules..."
python3 - "$TARGET_ARCH" "$MACOSX_DEPLOYMENT_TARGET" \
  "$DEPS_PREFIX/lib/libMoltenVK.dylib" \
  "$DEPS_PREFIX/lib/libplacebo."*.dylib \
  "$DEPS_PREFIX/lib/libjxl."*.dylib \
  "$DEPS_PREFIX/lib/libjxl_threads."*.dylib \
  "$DEPS_PREFIX/lib/libjxl_cms."*.dylib \
  "$DEPS_PREFIX/lib/libhwy."*.dylib \
  "$DEPS_PREFIX/lib/libbrotlienc."*.dylib \
  "$DEPS_PREFIX/lib/libudfread."*.dylib \
  "$DEPS_PREFIX/lib/libuchardet."*.dylib \
  "$DEPS_PREFIX/lib/libvmaf."*.dylib \
  "$DEPS_PREFIX/bin/mediainfo" <<'PYEOF'
import os, subprocess, sys

want_arch = sys.argv[1]
max_minos = tuple(int(x) for x in sys.argv[2].split("."))

def pad_ver(v, n):
    return v + (0,) * (n - len(v))

def ver_gt(a, b):
    n = max(len(a), len(b))
    return pad_ver(a, n) > pad_ver(b, n)

def parse_minos(path):
    vout = subprocess.check_output(["vtool", "-show-build", path], text=True)
    vers = []
    cur_cmd = None
    in_tools = False
    for line in vout.splitlines():
        s = line.strip()
        if s.startswith("cmd "):
            cur_cmd = s.split()[1]
            in_tools = False
        elif s.startswith("ntools ") or s.startswith("tool "):
            in_tools = True
        elif cur_cmd == "LC_BUILD_VERSION" and s.startswith("minos "):
            vers.append(s.split()[1])
        elif cur_cmd == "LC_VERSION_MIN_MACOSX" and not in_tools and s.startswith("version "):
            vers.append(s.split()[1])
    return vers

seen = set()
for f in sys.argv[3:]:
    if not os.path.isfile(f):
        continue
    rp = os.path.realpath(f)
    if rp in seen:
        continue
    seen.add(rp)
    got = subprocess.check_output(["lipo", "-archs", rp], text=True).strip()
    if got != want_arch:
        print(f"error: expected {f} architecture '{want_arch}', got '{got}'", file=sys.stderr)
        sys.exit(1)
    vers = parse_minos(rp)
    if not vers:
        print(f"error: could not determine minos for {f}", file=sys.stderr)
        sys.exit(1)
    for v in vers:
        vt = tuple(int(x) for x in v.split("."))
        if ver_gt(vt, max_minos):
            print(f"error: {f} has minos {v} > {sys.argv[2]}", file=sys.stderr)
            sys.exit(1)
PYEOF

for pc in dav1d libjpeg libjxl libjxl_threads vpx openssl opus SvtAv1Enc x264 x265 liblzma libplacebo shaderc vulkan libass luajit freetype2 fontconfig lcms2 libudfread uchardet libvmaf libxml-2.0 libcurl; do
  pkg-config --exists "$pc" || { echo "error: pkg-config module '$pc' missing in $DEPS_PREFIX" >&2; exit 1; }
done

printf '%s\n' "$LOCK_FINGERPRINT" > "$STAMP_FILE"
echo "==> ${TARGET_ARCH} sysroot ready: $DEPS_PREFIX"
