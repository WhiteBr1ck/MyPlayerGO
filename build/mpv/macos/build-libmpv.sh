#!/usr/bin/env bash
# Build pinned FFmpeg (with Vulkan + libplacebo), libbluray 1.5.1, and patched
# libmpv (+ mpv CLI helper) for macOS (arm64 or x86_64) with Vulkan/MoltenVK
# (gpu-next + macvk --wid embedding) and HTTP Blu-ray support.
#
# Supports native arm64 (default on Apple Silicon), native x86_64 (on Intel
# Macs / macos-15-intel CI), and cross-compiling x86_64 on Apple Silicon using
# the pinned conda-forge sysroots prepared by setup-deps.sh.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

RAW_ARCH="${TARGET_ARCH:-$(uname -m)}"
while [ $# -gt 0 ]; do
  case "$1" in
    --arch)
      if [ $# -lt 2 ]; then
        echo "usage: $0 [--arch <arm64|x64|amd64|x86_64>]" >&2
        exit 1
      fi
      RAW_ARCH="$2"
      shift 2
      ;;
    --arch=*)
      RAW_ARCH="${1#--arch=}"
      shift
      ;;
    *)
      echo "usage: $0 [--arch <arm64|x64|amd64|x86_64>]" >&2
      exit 1
      ;;
  esac
done

HOST_ARCH="$(uname -m)"
case "$RAW_ARCH" in
  arm64|aarch64)
    TARGET_ARCH="arm64"
    ARCH_SHORT="arm64"
    DEFAULT_DEPS_PREFIX="$REPO_ROOT/dist/deps-arm64"
    DEFAULT_OUT_DIR="$REPO_ROOT/dist/libmpv-macos"
    DEFAULT_BUILD_DIR="${TMPDIR:-/tmp}/myplayergo-libmpv-macos"
    ;;
  x86_64|amd64|x64)
    TARGET_ARCH="x86_64"
    ARCH_SHORT="x64"
    DEFAULT_DEPS_PREFIX="${X64_DEPS_PREFIX:-$REPO_ROOT/dist/deps-x64}"
    DEFAULT_OUT_DIR="$REPO_ROOT/dist/libmpv-macos-x64"
    DEFAULT_BUILD_DIR="${TMPDIR:-/tmp}/myplayergo-libmpv-macos-x64"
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

# Resolve dependency sysroot:
# Both arm64 and x86_64 use their pinned conda-forge sysroot prepared by
# setup-deps.sh (dist/deps-arm64 or dist/deps-x64), never silently falling back
# to Homebrew bottles built for the host macOS version.
DEPS_PREFIX="${DEPS_PREFIX:-$DEFAULT_DEPS_PREFIX}"
if [ ! -d "$DEPS_PREFIX/lib/pkgconfig" ]; then
  echo "error: ${TARGET_ARCH} dependency sysroot not found at $DEPS_PREFIX; run ./build/mpv/macos/setup-deps.sh --arch $ARCH_SHORT first" >&2
  exit 1
fi

if [ -z "${TOOLS_PREFIX:-}" ]; then
  if [ -d "$REPO_ROOT/dist/tools-host/tool-bin" ]; then
    TOOLS_PREFIX="$REPO_ROOT/dist/tools-host"
  elif [ -d "$REPO_ROOT/dist/tools-host/bin" ]; then
    TOOLS_PREFIX="$REPO_ROOT/dist/tools-host"
  elif [ -d "$REPO_ROOT/dist/tools-x64-host/bin" ]; then
    TOOLS_PREFIX="$REPO_ROOT/dist/tools-x64-host"
  else
    TOOLS_PREFIX="$REPO_ROOT/dist/tools-host"
  fi
fi
if [ -d "$TOOLS_PREFIX/tool-bin" ]; then
  export PATH="$TOOLS_PREFIX/tool-bin:$PATH"
elif [ -d "$TOOLS_PREFIX/bin" ]; then
  export PATH="$TOOLS_PREFIX/bin:$PATH"
fi

MPV_REPO="${MPV_REPO:-https://github.com/mpv-player/mpv.git}"
MPV_COMMIT="${MPV_COMMIT:-ec87451370bfe19ad36976bc27658cce1648828d}"
FFMPEG_VERSION="${FFMPEG_VERSION:-9.1}"
FFMPEG_TARBALL_URL="${FFMPEG_TARBALL_URL:-https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz}"
FFMPEG_TARBALL_SHA256="${FFMPEG_TARBALL_SHA256:-1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433}"
LIBBLURAY_REPO="${LIBBLURAY_REPO:-https://code.videolan.org/videolan/libbluray.git}"
LIBBLURAY_TAG="${LIBBLURAY_TAG:-1.5.1}"
LIBBLURAY_COMMIT="${LIBBLURAY_COMMIT:-a24f4fad4d62893de647abc8671397747b2359dd}"
BUILD_DIR="${BUILD_DIR:-$DEFAULT_BUILD_DIR}"
OUT_DIR="${OUT_DIR:-$DEFAULT_OUT_DIR}"

PATCH_HTTP_BLURAY="$REPO_ROOT/build/mpv/patches/0001-stream_bluray-open-discs-served-over-HTTP.patch"
PATCH_MACVK_WID="$SCRIPT_DIR/patches/0002-mac-vulkan-wid-embedding.patch"
PATCH_DISPLAYLINK="$SCRIPT_DIR/patches/0003-mac-displaylink-fallback.patch"
PATCH_FFMPEG_VK="$SCRIPT_DIR/patches/ffmpeg-0001-vulkan-portability-subset.patch"

PKG_CONFIG_BIN="$(command -v pkg-config || command -v pkgconf || true)"
if [ -z "$PKG_CONFIG_BIN" ]; then
  echo "error: required tool 'pkg-config' or 'pkgconf' not found in PATH ($PATH)" >&2
  exit 1
fi
for tool in git curl tar shasum patch make meson ninja clang swiftc; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required tool '$tool' not found in PATH ($PATH)" >&2
    exit 1
  fi
done
if [ "$TARGET_ARCH" = "x86_64" ] && ! command -v nasm >/dev/null 2>&1 && ! command -v yasm >/dev/null 2>&1; then
  echo "error: nasm or yasm is required for x86_64 FFmpeg builds (run ./build/mpv/macos/setup-deps.sh --arch x64)" >&2
  exit 1
fi

for patch in "$PATCH_HTTP_BLURAY" "$PATCH_MACVK_WID" "$PATCH_DISPLAYLINK" "$PATCH_FFMPEG_VK"; do
  if [ ! -f "$patch" ]; then
    echo "error: missing patch file: $patch" >&2
    exit 1
  fi
done

SRC_DIR="$BUILD_DIR/mpv"
MESON_DIR="$BUILD_DIR/build"
FFMPEG_TARBALL="$BUILD_DIR/ffmpeg-${FFMPEG_VERSION}.tar.xz"
FFMPEG_SRC_DIR="$BUILD_DIR/ffmpeg-${FFMPEG_VERSION}"
FFMPEG_BUILD_DIR="$BUILD_DIR/build-ffmpeg"
BLURAY_SRC_DIR="$BUILD_DIR/libbluray"
BLURAY_MESON_DIR="$BUILD_DIR/build-libbluray"

mkdir -p "$BUILD_DIR"

if [ ! -f "$FFMPEG_TARBALL" ]; then
  echo "==> Downloading FFmpeg $FFMPEG_VERSION..."
  curl -fsSL "$FFMPEG_TARBALL_URL" -o "$FFMPEG_TARBALL.tmp"
  mv "$FFMPEG_TARBALL.tmp" "$FFMPEG_TARBALL"
fi
if [ -n "$FFMPEG_TARBALL_SHA256" ]; then
  GOT_SHA="$(shasum -a 256 "$FFMPEG_TARBALL" | awk '{print $1}')"
  if [ "$GOT_SHA" != "$FFMPEG_TARBALL_SHA256" ]; then
    echo "error: SHA-256 mismatch for $FFMPEG_TARBALL (expected $FFMPEG_TARBALL_SHA256, got $GOT_SHA)" >&2
    exit 1
  fi
fi
echo "==> Extracting FFmpeg $FFMPEG_VERSION..."
rm -rf "$FFMPEG_SRC_DIR"
tar -xf "$FFMPEG_TARBALL" -C "$BUILD_DIR"
patch -p1 -d "$FFMPEG_SRC_DIR" < "$PATCH_FFMPEG_VK"

if [ ! -d "$BLURAY_SRC_DIR/.git" ]; then
  echo "==> Cloning libbluray $LIBBLURAY_TAG..."
  git clone --filter=blob:none "$LIBBLURAY_REPO" "$BLURAY_SRC_DIR"
fi

echo "==> Checking out libbluray $LIBBLURAY_TAG ($LIBBLURAY_COMMIT)..."
git -C "$BLURAY_SRC_DIR" fetch --tags origin "$LIBBLURAY_TAG" 2>/dev/null || git -C "$BLURAY_SRC_DIR" fetch --tags origin
git -C "$BLURAY_SRC_DIR" reset --hard "$LIBBLURAY_COMMIT"
git -C "$BLURAY_SRC_DIR" clean -fdx

if [ ! -d "$SRC_DIR/.git" ]; then
  echo "==> Cloning mpv..."
  git clone --filter=blob:none "$MPV_REPO" "$SRC_DIR"
fi

echo "==> Checking out mpv commit $MPV_COMMIT..."
git -C "$SRC_DIR" fetch --tags origin "$MPV_COMMIT" 2>/dev/null || git -C "$SRC_DIR" fetch origin
git -C "$SRC_DIR" reset --hard "$MPV_COMMIT"
git -C "$SRC_DIR" clean -fdx

echo "==> Applying patches..."
git -C "$SRC_DIR" apply --check "$PATCH_HTTP_BLURAY"
git -C "$SRC_DIR" apply "$PATCH_HTTP_BLURAY"
git -C "$SRC_DIR" apply --check "$PATCH_MACVK_WID"
git -C "$SRC_DIR" apply "$PATCH_MACVK_WID"
git -C "$SRC_DIR" apply --check "$PATCH_DISPLAYLINK"
git -C "$SRC_DIR" apply "$PATCH_DISPLAYLINK"

rm -rf "$FFMPEG_BUILD_DIR" "$BLURAY_MESON_DIR" "$MESON_DIR" "$OUT_DIR"

export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

export PKG_CONFIG_LIBDIR="$OUT_DIR/lib/pkgconfig:$DEPS_PREFIX/lib/pkgconfig:$DEPS_PREFIX/share/pkgconfig"
unset PKG_CONFIG_PATH || true

FFMPEG_ARCH_ARGS=()
MESON_MACHINE_ARGS=()
# swiftc ignores MACOSX_DEPLOYMENT_TARGET and defaults to the host macOS SDK
# version, emitting a hard undefined _swift_coroFrameAlloc and host minos unless
# -target is explicitly passed for both native and cross builds.
MPV_EXTRA_ARGS=(-Dswift-flags="-target ${TARGET_ARCH}-apple-macosx${MACOSX_DEPLOYMENT_TARGET}")
EXTRA_ARCH_CFLAGS="-arch $TARGET_ARCH"
EXTRA_ARCH_LDFLAGS="-arch $TARGET_ARCH"

if [ "$TARGET_ARCH" = "arm64" ]; then
  FFMPEG_ARCH_ARGS+=(--enable-neon)
fi
if [ "$IS_CROSS" -eq 1 ]; then
  FFMPEG_ARCH_ARGS+=(
    --enable-cross-compile
    --arch="$TARGET_ARCH"
    --target-os=darwin
    --cc="clang -arch $TARGET_ARCH"
    --cxx="clang++ -arch $TARGET_ARCH"
    --ld="clang -arch $TARGET_ARCH"
    --pkg-config="$PKG_CONFIG_BIN"
  )
  MACHINE_FILE="$BUILD_DIR/meson-cross-${TARGET_ARCH}.ini"
  cat > "$MACHINE_FILE" <<EOF
[binaries]
c = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objc = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objcpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
ar = 'ar'
strip = 'strip'
pkg-config = '${PKG_CONFIG_BIN}'

[built-in options]
c_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
c_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']
cpp_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
cpp_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']
objc_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
objc_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']

[host_machine]
system = 'darwin'
cpu_family = '${TARGET_ARCH}'
cpu = '${TARGET_ARCH}'
endian = 'little'
EOF
  MESON_MACHINE_ARGS=(--cross-file "$MACHINE_FILE")
else
  FFMPEG_ARCH_ARGS+=(--cc=clang --pkg-config="$PKG_CONFIG_BIN")
  MACHINE_FILE="$BUILD_DIR/meson-native-${TARGET_ARCH}.ini"
  cat > "$MACHINE_FILE" <<EOF
[binaries]
c = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
cpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objc = ['clang', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
objcpp = ['clang++', '-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}']
ar = 'ar'
strip = 'strip'
pkg-config = '${PKG_CONFIG_BIN}'

[built-in options]
c_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
c_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']
cpp_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
cpp_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']
objc_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-I${DEPS_PREFIX}/include']
objc_link_args = ['-arch', '${TARGET_ARCH}', '-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET}', '-L${DEPS_PREFIX}/lib']
EOF
  MESON_MACHINE_ARGS=(--native-file "$MACHINE_FILE")
fi

echo "==> Building FFmpeg $FFMPEG_VERSION ($TARGET_ARCH, deps=$DEPS_PREFIX, cross=$IS_CROSS) from source..."
mkdir -p "$FFMPEG_BUILD_DIR"
(
  cd "$FFMPEG_BUILD_DIR"
  "$FFMPEG_SRC_DIR/configure" \
    --prefix="$OUT_DIR" \
    --enable-shared \
    --disable-static \
    --disable-programs \
    --disable-doc \
    --enable-pthreads \
    --enable-version3 \
    --enable-gpl \
    --extra-cflags="$EXTRA_ARCH_CFLAGS -I$DEPS_PREFIX/include -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" \
    --extra-ldflags="$EXTRA_ARCH_LDFLAGS -L$DEPS_PREFIX/lib -Wl,-rpath,$DEPS_PREFIX/lib -mmacosx-version-min=$MACOSX_DEPLOYMENT_TARGET" \
    --host-cflags= \
    --host-ldflags= \
    --enable-libsvtav1 \
    --enable-libopus \
    --enable-libx264 \
    --enable-libmp3lame \
    --enable-libdav1d \
    --enable-libjxl \
    --enable-libvmaf \
    --enable-libvpx \
    --enable-libx265 \
    --enable-openssl \
    --enable-vulkan \
    --enable-libplacebo \
    --enable-videotoolbox \
    --enable-audiotoolbox \
    --disable-debug \
    --disable-hwaccel='*_vulkan' \
    --disable-encoder='*_vulkan' \
    --disable-filter='*_vulkan' \
    --disable-sdl2 \
    --disable-libxcb \
    --disable-xlib \
    ${FFMPEG_ARCH_ARGS[@]+"${FFMPEG_ARCH_ARGS[@]}"}
  make -j"$(sysctl -n hw.ncpu)"
  make install
)

AVFILTER_PREFIX="$("$PKG_CONFIG_BIN" --variable=prefix libavfilter)"
if [ "$AVFILTER_PREFIX" != "$OUT_DIR" ]; then
  echo "error: expected libavfilter pkg-config prefix $OUT_DIR, got $AVFILTER_PREFIX" >&2
  exit 1
fi
if ! otool -L "$OUT_DIR/lib/libavfilter."*.dylib | grep -F "libplacebo" >/dev/null; then
  echo "error: built libavfilter does not link libplacebo" >&2
  exit 1
fi
if ! otool -L "$OUT_DIR/lib/libavcodec."*.dylib | grep -F "libjxl" >/dev/null; then
  echo "error: built libavcodec does not link libjxl" >&2
  exit 1
fi
mkdir -p "$OUT_DIR/share/licenses"
cp "$FFMPEG_SRC_DIR/COPYING.GPLv3" "$OUT_DIR/share/licenses/ffmpeg.txt"
echo "==> Installed FFmpeg $FFMPEG_VERSION (libavfilter $("$PKG_CONFIG_BIN" --modversion libavfilter)) into $OUT_DIR"

echo "==> Building libbluray $LIBBLURAY_TAG from source..."
BDJ_JAR_OPT="${BDJ_JAR_OPT:-auto}"
meson setup "$BLURAY_MESON_DIR" "$BLURAY_SRC_DIR" \
  --prefix="$OUT_DIR" \
  --libdir=lib \
  --buildtype=release \
  -Ddefault_library=shared \
  -Denable_docs=false \
  -Denable_tools=false \
  -Denable_devtools=false \
  -Denable_examples=false \
  -Dbdj_jar="$BDJ_JAR_OPT" \
  -Dfreetype=enabled \
  -Dfontconfig=enabled \
  -Dlibxml2=enabled \
  "${MESON_MACHINE_ARGS[@]}"
meson compile -C "$BLURAY_MESON_DIR"
meson install -C "$BLURAY_MESON_DIR"
cp "$BLURAY_SRC_DIR/COPYING" "$OUT_DIR/share/licenses/libbluray.txt"

BLURAY_VER="$("$PKG_CONFIG_BIN" --modversion libbluray)"
if [ "$BLURAY_VER" != "$LIBBLURAY_TAG" ]; then
  echo "error: expected libbluray $LIBBLURAY_TAG from pkg-config, got $BLURAY_VER" >&2
  exit 1
fi
echo "==> Installed libbluray $BLURAY_VER into $OUT_DIR"

echo "==> Configuring mpv with Meson..."
meson setup "$MESON_DIR" "$SRC_DIR" \
  --prefix="$OUT_DIR" \
  --libdir=lib \
  --buildtype=release \
  -Dlibmpv=true \
  -Dcplayer=true \
  -Dcocoa=enabled \
  -Dvulkan=enabled \
  -Dvideotoolbox-pl=enabled \
  -Dlibbluray=enabled \
  -Dlua=luajit \
  -Duchardet=enabled \
  -Dlcms2=enabled \
  -Dswift-build=enabled \
  -Dcoreaudio=enabled \
  -Dx11=disabled \
  -Dmanpage-build=disabled \
  -Dhtml-build=disabled \
  -Dpdf-build=disabled \
  -Dtests=false \
  "${MESON_MACHINE_ARGS[@]}" \
  "${MPV_EXTRA_ARGS[@]}"

echo "==> Building mpv & libmpv..."
meson compile -C "$MESON_DIR"

echo "==> Installing to $OUT_DIR..."
meson install -C "$MESON_DIR"
cp "$SRC_DIR/LICENSE.GPL" "$OUT_DIR/share/licenses/mpv.txt"

DYLIB="$OUT_DIR/lib/libmpv.2.dylib"
if [ ! -f "$DYLIB" ]; then
  echo "error: expected $DYLIB after install" >&2
  exit 1
fi

MARKER="Opening Blu-ray folder over HTTP."
if ! LC_ALL=C grep -aFq "$MARKER" "$DYLIB"; then
  echo "error: HTTP Blu-ray marker string not found in $DYLIB" >&2
  exit 1
fi
echo "==> Verified HTTP Blu-ray marker in $DYLIB"

if [ -x "$OUT_DIR/bin/mpv" ]; then
  if ! LC_ALL=C grep -aFq "$MARKER" "$OUT_DIR/bin/mpv"; then
    echo "error: HTTP Blu-ray marker string not found in $OUT_DIR/bin/mpv" >&2
    exit 1
  fi
  if [ "$IS_CROSS" -eq 0 ]; then
    if ! "$OUT_DIR/bin/mpv" --no-config --vf=help | grep -F "  libplacebo " >/dev/null; then
      echo "error: built mpv does not list libplacebo in --vf=help" >&2
      exit 1
    fi
    if ! "$OUT_DIR/bin/mpv" --no-config --vd=help | grep -F " libjxl " >/dev/null; then
      echo "error: built mpv does not list libjxl in --vd=help" >&2
      exit 1
    fi
    echo "==> Verified libplacebo avfilter and libjxl decoder in $OUT_DIR/bin/mpv"
    echo "==> Built mpv version:"
    "$OUT_DIR/bin/mpv" --version | head -n 3
  else
    if ! nm -u "$OUT_DIR/lib/libavfilter."*.dylib 2>/dev/null | grep -F "_pl_renderer_create" >/dev/null; then
      echo "error: libplacebo symbols not found in built libavfilter" >&2
      exit 1
    fi
    echo "==> Verified libplacebo symbols in cross-built libavfilter"
  fi
fi

echo "==> libmpv dynamic dependencies:"
otool -L "$DYLIB"
for target in "$DYLIB" "$OUT_DIR/bin/mpv" "$OUT_DIR/lib/libbluray."*.dylib "$OUT_DIR/lib/libav"*.dylib "$OUT_DIR/lib/libsw"*.dylib; do
  [ -f "$target" ] && [ ! -L "$target" ] || continue
  GOT_ARCHS="$(lipo -archs "$target")"
  if [ "$GOT_ARCHS" != "$TARGET_ARCH" ]; then
    echo "error: expected $target architecture '$TARGET_ARCH', got '$GOT_ARCHS'" >&2
    exit 1
  fi
  if otool -L "$target" | grep -E "(/opt/homebrew/|/usr/local/|$TOOLS_PREFIX/)" >/dev/null; then
    echo "error: $target unexpectedly linked Homebrew/local/host-tool libraries:" >&2
    otool -L "$target" | grep -E "(/opt/homebrew/|/usr/local/|$TOOLS_PREFIX/)" >&2
    exit 1
  fi
  if otool -l "$target" | grep -F "$TOOLS_PREFIX/" >/dev/null; then
    echo "error: $target unexpectedly has LC_RPATH pointing into $TOOLS_PREFIX:" >&2
    otool -l "$target" | grep -F "$TOOLS_PREFIX/" >&2
    exit 1
  fi
done
for target in "$DYLIB" "$OUT_DIR/bin/mpv"; do
  [ -f "$target" ] || continue
  if nm -mu "$target" 2>/dev/null | grep -E "_swift_coro|__from_chars_floating_point" | grep -v "weak external" >/dev/null; then
    echo "error: $target has a hard (non-weak) forbidden undefined symbol:" >&2
    nm -mu "$target" 2>/dev/null | grep -E "_swift_coro|__from_chars_floating_point" | grep -v "weak external" >&2
    exit 1
  fi
  if ! otool -L "$target" | grep -F "$OUT_DIR/lib/libbluray" >/dev/null; then
    if ! otool -L "$target" | grep -F "@rpath/libbluray" >/dev/null; then
      echo "error: $target is not linked against libbluray built in $OUT_DIR" >&2
      exit 1
    fi
  fi
  if ! otool -L "$target" | grep -F "$OUT_DIR/lib/libavfilter" >/dev/null; then
    if ! otool -L "$target" | grep -F "@rpath/libavfilter" >/dev/null; then
      echo "error: $target is not linked against FFmpeg built in $OUT_DIR" >&2
      exit 1
    fi
  fi
done
echo "==> Done: $OUT_DIR"
