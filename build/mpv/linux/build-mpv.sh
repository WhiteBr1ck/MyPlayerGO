#!/usr/bin/env bash
# Build MyPlayerGO's mpv for Linux x86-64: mpv with our patches, FFmpeg,
# libbluray, and the few libraries conda-forge lacks, plus MediaInfo's CLI.
#
# Compilers and libraries are pinned conda-forge packages (the .lock files
# beside this script), so the result does not depend on the machine it is
# built on and needs no newer glibc than the sysroot they were made for
# (2.28; scripts/build-linux.sh checks the finished package).
#
#   BUILD_DIR=<folder> ./build/mpv/linux/build-mpv.sh   (output: <folder>/work/out)
#
# BUILD_DIR (about 6 GB) should be on a Linux file system.
#
# Refreshing the lock files, with micromamba (zimg from 3.0.6 on needs a newer
# libstdc++ than Ubuntu 22.04 and Debian 12 have):
#   export CONDA_OVERRIDE_GLIBC=2.28
#   micromamba create -y --no-rc -p <tmp>/deps --platform linux-64 \
#     -c conda-forge --override-channels \
#     dav1d-devel libjpeg-turbo openssl libopus xz libplacebo shaderc \
#     libvulkan-loader libvulkan-headers libass luajit freetype fontconfig \
#     expat harfbuzz lcms2 libpng zlib libxml2-devel libcurl uchardet libva \
#     libdrm ffnvcodec-headers alsa-lib pulseaudio-client xorg-libx11 \
#     xorg-libxext xorg-libxrandr xorg-libxscrnsaver xorg-libxfixes \
#     xorg-libxrender xorg-xorgproto libxcb libgl-devel libegl-devel \
#     wayland wayland-protocols libxkbcommon libvpx zimg=3.0.5 libjxl \
#     "sysroot_linux-64=2.28"
#   micromamba create -y --no-rc -p <tmp>/tools --platform linux-64 \
#     -c conda-forge --override-channels nasm cmake meson ninja pkg-config \
#     make patch patchelf squashfs-tools git gcc_linux-64 gxx_linux-64 \
#     "sysroot_linux-64=2.28"
#   { printf '# platform: linux-64\n@EXPLICIT\n'; micromamba list -p <tmp>/deps \
#     --explicit --sha256 | grep '^https://'; } > conda-deps-linux-64.lock
#   (the same for tools)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
BUILD_DIR="${BUILD_DIR:-${TMPDIR:-/tmp}/myplayergo-mpv-linux}"
JOBS="${JOBS:-$(nproc)}"

# micromamba: the archive's own SHA-256 (the .sha256 file beside it on
# GitHub is that of the standalone binary).
MICROMAMBA_VERSION=2.10.0-1
MICROMAMBA_SHA256=ac4e93e4e20c41525042e7c789efc6a3a615a954dfed52afebe83ddafe4199ad

# The same mpv, FFmpeg and libbluray as build/mpv/macos/build-libmpv.sh.
MPV_REPO=https://github.com/mpv-player/mpv.git
MPV_COMMIT=ec87451370bfe19ad36976bc27658cce1648828d
FFMPEG_VERSION=9.1
FFMPEG_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
LIBBLURAY_REPO=https://code.videolan.org/videolan/libbluray.git
LIBBLURAY_COMMIT=a24f4fad4d62893de647abc8671397747b2359dd # 1.5.1
# conda-forge's libplacebo is built without OpenGL, which plays everything on
# machines without a usable Vulkan driver.
LIBPLACEBO_REPO=https://code.videolan.org/videolan/libplacebo.git
LIBPLACEBO_COMMIT=275f7dea27924cdd34ab2e6c20e448b6bc4fab65 # 7.387.0
LIBUDFREAD_VERSION=1.2.0
LIBUDFREAD_SHA256=b7febc6c05af412d0dac20039a76438739986be9b22f8451a4babe69e06a2543
MEDIAINFO_VERSION=26.12
MEDIAINFO_SHA256=be2186e2588c39b534c5dc0d0e80dac91673e4a282f505a6d3b2f8262530c5dc
LIBXPRESENT_VERSION=1.0.2
LIBXPRESENT_SHA256=4e5b21b4812206a4b223013606ae31170502c1043038777a1ef8f70c09d37602

# Everything of the build happens in here, by fixed names.
mkdir -p "$BUILD_DIR"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
cd "$BUILD_DIR"
rm -rf ./bin ./prefix ./work
mkdir -p src home bin prefix work
SRC="$BUILD_DIR/src"
DEPS="$BUILD_DIR/deps"
TOOLS="$BUILD_DIR/tools"
PREFIX="$BUILD_DIR/prefix"

# conda keeps caches in the home folder: not in the user's.
export HOME="$BUILD_DIR/home" MAMBA_ROOT_PREFIX="$BUILD_DIR/mamba-root"
unset LD_LIBRARY_PATH PKG_CONFIG_PATH CFLAGS CXXFLAGS CPPFLAGS LDFLAGS CONDA_PREFIX || true

fetch() { # url file sha256
  if [ ! -f "$2" ]; then
    echo "==> Downloading $(basename "$2")"
    curl -fsSL --retry 5 --retry-all-errors "$1" -o "$2.tmp"
    mv "$2.tmp" "$2"
  fi
  echo "$3  $2" | sha256sum -c --quiet || { echo "error: wrong SHA-256: $2" >&2; exit 1; }
}

clone() { # repo dir commit
  [ -d "$2/.git" ] || git clone -q --filter=blob:none "$1" "$2"
  git -C "$2" fetch -q origin "$3" 2>/dev/null || git -C "$2" fetch -q --tags origin
  git -C "$2" reset -q --hard "$3"
  git -C "$2" clean -qfdx
}

# 1. Compilers and libraries.
MAMBA="$BUILD_DIR/micromamba-$MICROMAMBA_VERSION"
if [ ! -x "$MAMBA" ]; then
  tarball="$SRC/micromamba-$MICROMAMBA_VERSION.tar.bz2"
  fetch "https://github.com/mamba-org/micromamba-releases/releases/download/$MICROMAMBA_VERSION/micromamba-linux-64.tar.bz2" \
    "$tarball" "$MICROMAMBA_SHA256"
  tar -xjf "$tarball" -C work bin/micromamba
  mv work/bin/micromamba "$MAMBA"
fi
# A changed lock file gets a new environment beside a stamp of the lock.
install_env() { # deps|tools
  local lock="$SCRIPT_DIR/conda-$1-linux-64.lock" stamp
  stamp="$(sha256sum < "$lock")"
  [ -f "$1/.lock-stamp" ] && [ "$(cat "$1/.lock-stamp")" = "$stamp" ] && return 0
  if [ -e "$1" ]; then
    echo "error: $BUILD_DIR/$1 is unfinished or of another lock file: delete it" >&2
    exit 1
  fi
  CONDA_OVERRIDE_GLIBC=2.28 "$MAMBA" create -y --no-rc -q -p "$BUILD_DIR/$1" --file "$lock"
  echo "$stamp" > "$1/.lock-stamp"
}
install_env deps
install_env tools

# Only the tools themselves: their libraries must not reach the build.
for t in nasm cmake meson ninja make patch patchelf git; do ln -s "$TOOLS/bin/$t" "bin/$t"; done
if [ -x "$TOOLS/bin/pkg-config.bin" ]; then ln -s "$TOOLS/bin/pkg-config.bin" bin/pkg-config
else ln -s "$TOOLS/bin/pkg-config" bin/pkg-config; fi
ln -s "$DEPS/bin/wayland-scanner" bin/wayland-scanner
T="$TOOLS/bin/x86_64-conda-linux-gnu"
export PATH="$BUILD_DIR/bin:/usr/bin:/bin"
export CC="$T-gcc" CXX="$T-g++" AR="$T-gcc-ar" NM="$T-gcc-nm" RANLIB="$T-gcc-ranlib" STRIP="$T-strip" LD="$T-ld"
export CFLAGS="-O2 -I$PREFIX/include -isystem $DEPS/include" CXXFLAGS="-O2 -I$PREFIX/include -isystem $DEPS/include"
export LDFLAGS="-L$PREFIX/lib -L$DEPS/lib -Wl,-rpath-link,$PREFIX/lib -Wl,-rpath-link,$DEPS/lib -Wl,--as-needed"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$DEPS/lib/pkgconfig:$DEPS/share/pkgconfig"
cd "$BUILD_DIR/work"

# 2. Small libraries conda-forge has no package of.
fetch "https://www.x.org/releases/individual/lib/libXpresent-$LIBXPRESENT_VERSION.tar.xz" \
  "$SRC/libXpresent-$LIBXPRESENT_VERSION.tar.xz" "$LIBXPRESENT_SHA256"
tar -xJf "$SRC/libXpresent-$LIBXPRESENT_VERSION.tar.xz"
(cd "libXpresent-$LIBXPRESENT_VERSION" && ./configure --prefix="$PREFIX" --disable-static && make -j"$JOBS" && make install) > xpresent.log 2>&1 \
  || { tail -30 xpresent.log >&2; exit 1; }

fetch "https://code.videolan.org/videolan/libudfread/-/archive/$LIBUDFREAD_VERSION/libudfread-$LIBUDFREAD_VERSION.tar.bz2" \
  "$SRC/libudfread-$LIBUDFREAD_VERSION.tar.bz2" "$LIBUDFREAD_SHA256"
tar -xjf "$SRC/libudfread-$LIBUDFREAD_VERSION.tar.bz2"
meson setup b-udfread "libudfread-$LIBUDFREAD_VERSION" --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Ddefault_library=shared -Denable_examples=false
meson install -C b-udfread --quiet

clone "$LIBPLACEBO_REPO" "$SRC/libplacebo" "$LIBPLACEBO_COMMIT"
git -C "$SRC/libplacebo" submodule update -q --init 3rdparty/glad 3rdparty/jinja 3rdparty/markupsafe 3rdparty/fast_float
meson setup b-placebo "$SRC/libplacebo" --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Ddefault_library=shared -Dopengl=enabled -Dgl-proc-addr=enabled -Dvulkan=enabled -Dvk-proc-addr=enabled \
  -Dvulkan-registry="$DEPS/share/vulkan/registry/vk.xml" \
  -Dshaderc=enabled -Dglslang=disabled -Dlcms=enabled -Ddovi=enabled -Dlibdovi=enabled \
  -Dd3d11=disabled -Ddemos=false -Dtests=false -Dbench=false
meson install -C b-placebo --quiet

# 3. libbluray. Its Java part comes with the 蓝光菜单 extension.
clone "$LIBBLURAY_REPO" "$SRC/libbluray" "$LIBBLURAY_COMMIT"
meson setup b-bluray "$SRC/libbluray" --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Ddefault_library=shared -Denable_docs=false -Denable_tools=false -Denable_devtools=false \
  -Denable_examples=false -Dbdj_jar=disabled -Dfreetype=enabled -Dfontconfig=enabled -Dlibxml2=enabled
meson install -C b-bluray --quiet

# 4. FFmpeg. libvpx and zimg are for the previews on the library's
# cards, libjxl reads JPEG XL pictures.
fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" "$SRC/ffmpeg-$FFMPEG_VERSION.tar.xz" "$FFMPEG_SHA256"
tar -xJf "$SRC/ffmpeg-$FFMPEG_VERSION.tar.xz"
# Needed with these Vulkan headers on every system, not only on macOS.
tr -d '\r' < "$REPO_ROOT/build/mpv/macos/patches/ffmpeg-0001-vulkan-portability-subset.patch" | patch -p1 -d "ffmpeg-$FFMPEG_VERSION"
mkdir b-ffmpeg
(
  cd b-ffmpeg
  "../ffmpeg-$FFMPEG_VERSION/configure" --prefix="$PREFIX" \
    --cc="$CC" --cxx="$CXX" --ar="$AR" --nm="$NM" --ranlib="$RANLIB" --strip="$STRIP" \
    --extra-cflags="$CFLAGS" --extra-ldflags="$LDFLAGS" --host-cc="$CC" --host-cflags= --host-ldflags= \
    --enable-shared --disable-static --disable-programs --disable-doc --disable-debug \
    --enable-gpl --enable-version3 --disable-autodetect \
    --enable-zlib --enable-bzlib --enable-lzma --enable-iconv --enable-openssl --enable-libxml2 \
    --enable-libdav1d --enable-libvpx --enable-libzimg --enable-libjxl --enable-libplacebo --enable-vulkan \
    --enable-vaapi --enable-ffnvcodec --enable-cuvid --enable-nvdec \
    --disable-hwaccel='ffv1_vulkan,prores_vulkan,prores_raw_vulkan,dpx_vulkan,apv_vulkan' \
    --disable-encoder='*_vulkan,*_vaapi,*_nvenc' --disable-filter='*_vulkan'
  make -j"$JOBS"
  make install
) > ffmpeg.log 2>&1 || { tail -40 ffmpeg.log >&2; tail -20 b-ffmpeg/ffbuild/config.log >&2; exit 1; }

# 5. mpv. Our window is an X11 window (XWayland on Wayland desktops), or on an
# HDR screen a Wayland surface (internal/wlhost). drm=auto:
# libdrm for passing decoded frames to OpenGL, without output to a bare console.
clone "$MPV_REPO" "$SRC/mpv" "$MPV_COMMIT"
for p in "$REPO_ROOT"/build/mpv/patches/*.patch; do
  tr -d '\r' < "$p" | git -C "$SRC/mpv" apply -
done
meson setup b-mpv "$SRC/mpv" --prefix="$PREFIX" --libdir=lib --buildtype=release \
  -Dlibmpv=false -Dcplayer=true -Dtests=false \
  -Dx11=enabled -Dgl=enabled -Degl=enabled -Degl-x11=enabled -Dvulkan=enabled \
  -Dvaapi=enabled -Dvaapi-x11=enabled -Dvaapi-drm=disabled -Ddrm=auto -Dlibcurl=enabled \
  -Dcuda-hwaccel=enabled -Dcuda-interop=enabled \
  -Dwayland=enabled -Degl-wayland=enabled -Dvaapi-wayland=enabled -Ddmabuf-wayland=disabled \
  -Dalsa=enabled -Dpulse=enabled -Dpipewire=disabled \
  -Dlibbluray=enabled -Dlua=luajit -Duchardet=enabled -Dlcms2=enabled -Djpeg=enabled \
  -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
meson install -C b-mpv --quiet
grep -aFq "Opening Blu-ray folder over HTTP." "$PREFIX/bin/mpv" || { echo "error: the disc patch is not in mpv" >&2; exit 1; }

# 6. The program and its libraries in one folder, and MediaInfo's official
# CLI (BSD-2-Clause), which brings its own libcurl.
fetch "https://mediaarea.net/download/binary/mediainfo/$MEDIAINFO_VERSION/MediaInfo_CLI_${MEDIAINFO_VERSION}_Lambda_x86_64.zip" \
  "$SRC/MediaInfo_CLI_${MEDIAINFO_VERSION}_Lambda_x86_64.zip" "$MEDIAINFO_SHA256"
mkdir out
python3 "$SCRIPT_DIR/collect.py" --mpv "$PREFIX/bin/mpv" --lib "$PREFIX/lib" --lib "$DEPS/lib" --lib "$DEPS/lib/pulseaudio" \
  --conda "$DEPS" --conda-pkgs "$MAMBA_ROOT_PREFIX/pkgs" --patchelf "$TOOLS/bin/patchelf" --strip "$STRIP" \
  --launcher "$SCRIPT_DIR/mpv-launcher.sh" --out out/mpv
cp "$SRC/mpv/LICENSE.GPL" out/mpv/licenses/mpv.txt
cp "ffmpeg-$FFMPEG_VERSION/COPYING.GPLv3" out/mpv/licenses/ffmpeg.txt
cp "$SRC/libplacebo/LICENSE" out/mpv/licenses/libplacebo.txt
cp "$SRC/libbluray/COPYING" out/mpv/licenses/libbluray.txt
cp "libudfread-$LIBUDFREAD_VERSION/COPYING" out/mpv/licenses/libudfread.txt
cp "libXpresent-$LIBXPRESENT_VERSION/COPYING" out/mpv/licenses/libXpresent.txt
mkdir -p out/mediainfo/licenses mi
python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall("mi")' "$SRC/MediaInfo_CLI_${MEDIAINFO_VERSION}_Lambda_x86_64.zip"
cp mi/LICENSE* out/mediainfo/licenses/
cp mi/bin/mediainfo out/mediainfo/mediainfo
chmod 755 out/mediainfo/mediainfo
# libpsl is all it lacks: mpv's.
patchelf --set-rpath '$ORIGIN/../mpv/lib' out/mediainfo/mediainfo
echo "==> $BUILD_DIR/work/out: runtime files for scripts/build-linux.sh"
out/mpv/mpv --no-config --version | head -3
