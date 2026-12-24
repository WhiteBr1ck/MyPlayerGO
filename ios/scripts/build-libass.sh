#!/bin/bash
# Builds libass (ASS effects) for iOS as one dynamic framework:
# ios/Packages/Ass/build/Ass.xcframework, for the iPhone and the simulator.
# FreeType, HarfBuzz, FriBidi and libunibreak are inside. FriBidi is LGPL: the framework
# stays a file of its own in the app, and this script makes another one.
# Needs meson, ninja and pkg-config. usage: build-libass.sh
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=${MPG_LIBASS_DIR:-$here/build/libass}
# Kept in $work, so that another checkout only copies it.
stamp=$(shasum -a 256 "$0" | cut -d' ' -f1)
out=$work/out-${stamp:0:12}
put=$here/Packages/Ass/build
min=26.0
export PATH="$PATH:/opt/homebrew/bin"
mkdir -p "$work/src" "$out"

# name, version, sha256, address
sources="
fribidi 1.0.18 1de5e8073d035388b71d0b2d452b1da1f8caeea8a7702997b401fe1b6250727f https://github.com/fribidi/fribidi/releases/download/v1.0.18/fribidi-1.0.18.tar.xz
freetype 2.15.0 93cd47eb719c325107f2d3cf087d06299e944c3b48a40b55537302304dea1dd5 https://download.savannah.gnu.org/releases/freetype/freetype-2.15.0.tar.xz
harfbuzz 15.2.0 e2ec49090744383cdbe7df808c1cedaafba06a97be8dc4211fe546ba585f12cb https://github.com/harfbuzz/harfbuzz/releases/download/15.2.0/harfbuzz-15.2.0.tar.xz
libunibreak 6.1 cc4de0099cf7ff05005ceabff4afed4c582a736abc38033e70fdac86335ce93f https://github.com/adah1972/libunibreak/releases/download/libunibreak_6_1/libunibreak-6.1.tar.gz
libass 0.17.5 2dca25c0e0c837ddf00b52011b3f82cac1e4ddd3ad018227806b0c2288864acc https://github.com/libass/libass/releases/download/0.17.5/libass-0.17.5.tar.xz
"
install() {
  [ "$(cat "$put/stamp" 2>/dev/null)" = "$stamp" ] && return
  mkdir -p "$put"; rm -rf "$put/Ass.xcframework"
  cp -R "$out/Ass.xcframework" "$put/"; echo "$stamp" > "$put/stamp"
}
if [ "$(cat "$out/stamp" 2>/dev/null)" = "$stamp" ] && [ -d "$out/Ass.xcframework" ]; then install; exit 0; fi

while read -r name version sum url; do
  [ -n "$name" ] || continue
  f=$work/src/$(basename "$url")
  [ -s "$f" ] || curl -fL --retry 3 -o "$f" "$url"
  echo "$sum  $f" | shasum -a 256 -c - >/dev/null || { echo "$f isn't what it should be"; exit 1; }
  rm -rf "$work/$name"; mkdir -p "$work/$name"
  tar xf "$f" -C "$work/$name" --strip-components 1
done <<< "$sources"

build() { # sdk
  local sdk=$1 root triple prefix=$work/prefix-$1
  root=$(xcrun --sdk "$sdk" --show-sdk-path)
  triple=arm64-apple-ios$min; [ "$sdk" = iphoneos ] || triple=$triple-simulator
  rm -rf "$prefix" "$work/build-$sdk"
  cat > "$work/$sdk.ini" <<INI
[binaries]
c = ['xcrun', '--sdk', '$sdk', 'clang']
cpp = ['xcrun', '--sdk', '$sdk', 'clang++']
objc = ['xcrun', '--sdk', '$sdk', 'clang']
ar = ['xcrun', '--sdk', '$sdk', 'ar']
strip = ['xcrun', '--sdk', '$sdk', 'strip']
pkg-config = 'pkg-config'
[built-in options]
c_args = ['-target', '$triple', '-isysroot', '$root']
cpp_args = ['-target', '$triple', '-isysroot', '$root']
objc_args = ['-target', '$triple', '-isysroot', '$root']
c_link_args = ['-target', '$triple', '-isysroot', '$root']
cpp_link_args = ['-target', '$triple', '-isysroot', '$root']
[properties]
pkg_config_libdir = '$prefix/lib/pkgconfig'
needs_exe_wrapper = true
[host_machine]
system = 'darwin'
subsystem = 'ios'
kernel = 'xnu'
cpu_family = 'aarch64'
cpu = 'arm64'
endian = 'little'
INI
  one() { # name, meson options
    local n=$1; shift
    meson setup "$work/build-$sdk/$n" "$work/$n" --cross-file "$work/$sdk.ini" --prefix "$prefix" --libdir lib \
      --buildtype release --default-library static --wrap-mode nofallback "$@" > "$work/$sdk-$n.log" 2>&1 \
      && ninja -C "$work/build-$sdk/$n" install >> "$work/$sdk-$n.log" 2>&1 || { tail -30 "$work/$sdk-$n.log"; exit 1; }
  }
  one fribidi -Ddocs=false -Dbin=false -Dtests=false
  one freetype -Dharfbuzz=disabled -Dpng=disabled -Dbzip2=disabled -Dbrotli=disabled -Dzlib=internal
  one harfbuzz -Dfreetype=disabled -Dglib=disabled -Dgobject=disabled -Dicu=disabled -Dcairo=disabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled -Dintrospection=disabled
  # libunibreak only has autotools: it is a handful of C files.
  local ub=$work/libunibreak/src obj=$work/build-$sdk/libunibreak c
  mkdir -p "$obj" "$prefix/include" "$prefix/lib/pkgconfig"
  for c in "$ub"/*.c; do
    [ "$(basename "$c")" = tests.c ] || xcrun --sdk "$sdk" clang -c -O2 -target "$triple" -isysroot "$root" -I"$ub" -o "$obj/$(basename "$c" .c).o" "$c"
  done
  rm -f "$prefix/lib/libunibreak.a"; xcrun --sdk "$sdk" ar rcs "$prefix/lib/libunibreak.a" "$obj"/*.o
  cp "$ub"/{unibreakbase,unibreakdef,linebreak,linebreakdef,wordbreak,graphemebreak,eastasianwidthdef}.h "$prefix/include/"
  printf 'prefix=%s\nName: libunibreak\nDescription: line breaking\nVersion: 6.1\nLibs: -L${prefix}/lib -lunibreak\nCflags: -I${prefix}/include\n' "$prefix" > "$prefix/lib/pkgconfig/libunibreak.pc"
  one libass -Dfontconfig=disabled -Dcoretext=enabled -Dlibunibreak=enabled -Drequire-system-font-provider=true

  local fw=$out/$sdk/Ass.framework
  rm -rf "$fw"; mkdir -p "$fw/Headers/ass" "$fw/Modules"
  cp "$prefix"/include/ass/*.h "$fw/Headers/"
  printf 'framework module Ass {\n  header "ass.h"\n  header "ass_types.h"\n  export *\n}\n' > "$fw/Modules/module.modulemap"
  rmdir "$fw/Headers/ass"
  sed -i '' 's/#include "ass_types.h"/#include <Ass\/ass_types.h>/' "$fw/Headers/ass.h"
  xcrun nm -gU "$prefix/lib/libass.a" 2>/dev/null | awk '$3 ~ /^_ass_/ {print $3}' | grep -E "^_ass_(library|renderer|render_frame|set|new|free|read|process|flush|add|clear|alloc|step|get|configure|fonts|malloc|mangle|track|prune)" | sort -u > "$work/exports-$sdk"
  xcrun --sdk "$sdk" clang++ -dynamiclib -target "$triple" -isysroot "$root" -o "$fw/Ass" \
    -install_name @rpath/Ass.framework/Ass -Wl,-dead_strip -Wl,-exported_symbols_list,"$work/exports-$sdk" \
    -Wl,-force_load,"$prefix/lib/libass.a" "$prefix/lib/libharfbuzz.a" "$prefix/lib/libfreetype.a" "$prefix/lib/libfribidi.a" "$prefix/lib/libunibreak.a" \
    -framework CoreText -framework CoreGraphics -framework CoreFoundation -liconv -lhvf
  xcrun --sdk "$sdk" strip -x "$fw/Ass"
  local platform=iPhoneOS; [ "$sdk" = iphoneos ] || platform=iPhoneSimulator
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Ass</string>
<key>CFBundleIdentifier</key><string>io.github.whitebr1ck.Ass</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>Ass</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.17.5</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>$platform</string></array>
<key>MinimumOSVersion</key><string>$min</string>
</dict></plist>
PLIST
}
build iphonesimulator
build iphoneos
rm -rf "$out/Ass.xcframework"
xcodebuild -create-xcframework -framework "$out/iphoneos/Ass.framework" -framework "$out/iphonesimulator/Ass.framework" -output "$out/Ass.xcframework" >/dev/null
echo "$stamp" > "$out/stamp"
du -sh "$out"/iphone*/Ass.framework
install
