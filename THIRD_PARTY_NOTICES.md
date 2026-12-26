# Third-party notices
MyPlayerGO is licensed under the GNU General Public License, version 3 or (at your option) any later version (see LICENSE). It bundles or links the components below, each under its own license. Their licenses are reproduced here, or shipped beside them, as their terms require.
## Bundled programs
These run as separate programs that MyPlayerGO starts. They are shipped unmodified in `runtime\`.
| Component | Version | License | Source |
|---|---|---|---|
| mpv (with FFmpeg, libplacebo, libass, libbluray and the other libraries of the mpv-winbuild-cmake build) | 0.42.0-297-gfe599d89b, FFmpeg N-130332-g6dcf0b21b | GPL-3.0-or-later as built (mpv GPL-2.0-or-later, built with its GPL features; FFmpeg configured with `--enable-gpl --enable-version3`) | https://github.com/mpv-player/mpv, https://ffmpeg.org, build recipe https://github.com/shinchiro/mpv-winbuild-cmake |
| Vulkan loader (`runtime\mpv\vulkan\vulkan-1.dll`, LunarG's Vulkan Runtime) | 1.4.370.0 | Apache-2.0 and MIT (`runtime\mpv\vulkan\LICENSE.txt`) | https://github.com/KhronosGroup/Vulkan-Loader, https://vulkan.lunarg.com |
| MediaInfo CLI (MediaInfoLib) | 26.10 | BSD-2-Clause (`runtime\mediainfo\LICENSE`) | https://mediaarea.net/en/MediaInfo |
| libcurl (`LIBCURL.DLL`, shipped with MediaInfo) | as shipped with MediaInfo 26.10 | curl license (below) | https://curl.se |
| libbluray BD-J (`libbluray-j2se-1.5.1.jar`, `libbluray-awt-j2se-1.5.1.jar`) | 1.5.1 | LGPL-2.1-or-later | https://code.videolan.org/videolan/libbluray |
| Eclipse Temurin JRE | 17.0.21.1+2 | GPL-2.0 with the Classpath Exception, plus the notices in `runtime\bdj\jre\legal\` and `runtime\bdj\jre\NOTICE` | https://adoptium.net |

The GNU GPL and LGPL require that the corresponding source code of these binaries be available. It is at the source addresses above; for the exact mpv build, use the mpv-winbuild-cmake revision of the date shown by `mpv --version`.
Downloaded on request (not bundled): Anime4K GLSL shaders v4.0.1, MIT License, https://github.com/bloc97/Anime4K (the app writes their license beside them).
网盘, also downloaded on request, is the official OpenList program (GNU AGPL v3.0, https://github.com/OpenListTeam/OpenList), unchanged, which MyPlayerGO runs as a program of its own; its license and the address of its source are in its folder.
字幕自动对轴, also downloaded on request, is the official LAPSE program (GNU GPL v3.0, https://github.com/Schwponaco-org/lapse), unchanged, which MyPlayerGO runs as a program of its own, with ONNX Runtime (MIT), the Silero VAD model (MIT) and, on Windows, the Microsoft C++ runtime; its license and the address of its source are in its folder.
实时生成字幕, also downloaded on request, holds the SenseVoice speech model (FunASR Model Open Source License Agreement, https://github.com/FunAudioLLM/SenseVoice), sherpa-onnx (Apache License 2.0, https://github.com/k2-fsa/sherpa-onnx), ONNX Runtime (MIT) and the Silero VAD model (MIT), unchanged; their licenses are in its folder.
NVIDIA AI 插帧, also downloaded on request, holds Python 3.15.2 (PSF License), VapourSynth R82 (LGPL-2.1-or-later) and the Microsoft C++ runtime, with their licenses and sources in its `NOTICE.txt` and `licenses\`. NVIDIA's Video Effects libraries are not part of MyPlayerGO or of that extension: the app downloads them from NVIDIA after the user accepts NVIDIA's license, and they run in a program of their own.

The Linux packages hold mpv built by `build/mpv/linux/build-mpv.sh` (mpv ec87451370bf with the patches in `build/mpv/patches`, FFmpeg 9.1, libplacebo 7.387.0, libbluray 1.5.1, libudfread 1.2.0, libXpresent 1.0.2) with libraries from conda-forge; the script and its lock files name every source and version. Their licenses are in `runtime/mpv/licenses`, with the list in `LIBRARIES.txt`. MediaInfo CLI 26.12 is MediaArea's own build, its licenses in `runtime/mediainfo/licenses`. The AppImage starts with the AppImage type 2 runtime (MIT, https://github.com/AppImage/type2-runtime).

## Go modules compiled into MyPlayerGO.exe
| Module | Version | License |
|---|---|---|
| Go standard library | go1.27.4 | BSD-3-Clause |
| github.com/egoist/mygo | v0.10.0 | MIT |
| github.com/dhowden/tag | v0.0.0-20240417053706-3d75831295e8 | BSD-2-Clause |
| github.com/hirochachacha/go-smb2 | v1.1.0 | BSD-2-Clause |
| github.com/geoffgarside/ber | v1.1.0 | BSD-3-Clause |
| github.com/jlaffaye/ftp | v0.2.4 | ISC |
| github.com/pkg/sftp | v1.13.13 | BSD-2-Clause |
| github.com/kr/fs | v0.1.0 | BSD-3-Clause |
| github.com/ebitengine/purego | v0.11.1 | Apache-2.0 |
| github.com/jezek/xgb (Linux only) | v1.3.1 | BSD-3-Clause |
| golang.org/x/crypto | v0.57.0 | BSD-3-Clause |
| golang.org/x/image | v0.48.0 | BSD-3-Clause |
| golang.org/x/net | v0.59.0 | BSD-3-Clause |
| golang.org/x/sys | v0.50.0 | BSD-3-Clause |
| golang.org/x/text | v0.44.0 | BSD-3-Clause |

## JavaScript packages in the user interface
| Package | Version | License |
|---|---|---|
| react | 19.3.1 | MIT |
| react-dom | 19.3.1 | MIT |
| scheduler | 0.28.0 | MIT |
| kubai-icons-react | 0.24.0 | MIT |

## The iOS app (`ios/`)
The iOS app compiles in the Go modules above (without mygo, for which `ios/backend/mygo` stands in) and brings these components. Their full texts are in the app (关于 › 致谢) and in `ios/App/Resources/Licenses.json`, which `ios/tools/gen-licenses.py` writes.

| Component | License | Source |
|---|---|---|
| AetherEngine 7.85.0 | LGPL-3.0 with App Store exception | https://github.com/superuser404notfound/AetherEngine/tree/7.85.0 |
| FFmpeg | LGPL-2.1-or-later | https://github.com/superuser404notfound/FFmpegBuild/tree/4.2.2 |
| dav1d | BSD-2-Clause | https://github.com/superuser404notfound/FFmpegBuild/tree/4.2.2 |
| zimg | WTFPL | https://github.com/superuser404notfound/FFmpegBuild/tree/4.2.2 |
| libzvbi | LGPL-2.0-or-later | https://github.com/superuser404notfound/FFmpegBuild/tree/4.2.2 |
| libdovi (LibDovi 2.2.0) | MIT | https://github.com/superuser404notfound/LibDovi/tree/2.2.0 |
| Anime4K | MIT | https://github.com/bloc97/Anime4K |
| libass 0.17.5 | ISC | https://github.com/libass/libass |
| FreeType 2.15.0 | FreeType License | https://freetype.org |
| HarfBuzz 15.2.0 | MIT | https://github.com/harfbuzz/harfbuzz |
| libunibreak 6.1 | zlib | https://github.com/adah1972/libunibreak |
| FriBidi 1.0.18 | LGPL-2.1-or-later | https://github.com/fribidi/fribidi |
| Kubai Icons | MIT | https://www.npmjs.com/package/kubai-icons-react |

libdovi is a static library made by cargo. These Rust crates are in it, as LibDovi's own build record (`BUILD-INFO.txt`) and the library itself list them; those with a choice of licences are used under the MIT license:

| Crate | License | Source |
|---|---|---|
| addr2line 0.25.1 | Apache-2.0 OR MIT | https://crates.io/crates/addr2line/0.25.1 |
| adler2 2.0.1 | 0BSD OR MIT OR Apache-2.0 | https://crates.io/crates/adler2/2.0.1 |
| anyhow 1.0.102 | MIT OR Apache-2.0 | https://crates.io/crates/anyhow/1.0.102 |
| bitstream-io 4.10.0 | MIT OR Apache-2.0 | https://crates.io/crates/bitstream-io/4.10.0 |
| bitvec 1.0.1 | MIT | https://crates.io/crates/bitvec/1.0.1 |
| bitvec_helpers 4.0.2 | MIT | https://crates.io/crates/bitvec_helpers/4.0.2 |
| cfg-if 1.0.4 | MIT OR Apache-2.0 | https://crates.io/crates/cfg-if/1.0.4 |
| crc 3.4.0 | MIT OR Apache-2.0 | https://crates.io/crates/crc/3.4.0 |
| crc-catalog 2.5.0 | MIT OR Apache-2.0 | https://crates.io/crates/crc-catalog/2.5.0 |
| equivalent 1.0.2 | Apache-2.0 OR MIT | https://crates.io/crates/equivalent/1.0.2 |
| funty 2.0.0 | MIT | https://crates.io/crates/funty/2.0.0 |
| gimli 0.32.3 | MIT OR Apache-2.0 | https://crates.io/crates/gimli/0.32.3 |
| hashbrown 0.16.1 | MIT OR Apache-2.0 | https://crates.io/crates/hashbrown/0.16.1 |
| hashbrown 0.17.1 | MIT OR Apache-2.0 | https://crates.io/crates/hashbrown/0.17.1 |
| indexmap 2.14.0 | Apache-2.0 OR MIT | https://crates.io/crates/indexmap/2.14.0 |
| itoa 1.0.18 | MIT OR Apache-2.0 | https://crates.io/crates/itoa/1.0.18 |
| libc 0.2.183 | MIT OR Apache-2.0 | https://crates.io/crates/libc/0.2.183 |
| libc 0.2.186 | MIT OR Apache-2.0 | https://crates.io/crates/libc/0.2.186 |
| memchr 2.7.6 | Unlicense OR MIT | https://crates.io/crates/memchr/2.7.6 |
| memchr 2.8.0 | Unlicense OR MIT | https://crates.io/crates/memchr/2.8.0 |
| miniz_oxide 0.8.9 | MIT OR Zlib OR Apache-2.0 | https://crates.io/crates/miniz_oxide/0.8.9 |
| no_std_io2 0.9.4 | Apache-2.0 OR MIT | https://crates.io/crates/no_std_io2/0.9.4 |
| object 0.37.3 | Apache-2.0 OR MIT | https://crates.io/crates/object/0.37.3 |
| radium 0.7.0 | MIT | https://crates.io/crates/radium/0.7.0 |
| rustc-demangle 0.1.27 | MIT OR Apache-2.0 | https://crates.io/crates/rustc-demangle/0.1.27 |
| serde 1.0.228 | MIT OR Apache-2.0 | https://crates.io/crates/serde/1.0.228 |
| serde_core 1.0.228 | MIT OR Apache-2.0 | https://crates.io/crates/serde_core/1.0.228 |
| serde_json 1.0.149 | MIT OR Apache-2.0 | https://crates.io/crates/serde_json/1.0.149 |
| tap 1.0.1 | MIT | https://crates.io/crates/tap/1.0.1 |
| tinyvec 1.11.0 | Zlib OR Apache-2.0 OR MIT | https://crates.io/crates/tinyvec/1.11.0 |
| wyz 0.5.1 | MIT | https://crates.io/crates/wyz/0.5.1 |
| zmij 1.0.21 | MIT | https://crates.io/crates/zmij/1.0.21 |
| Rust standard library 1.96.0 | MIT OR Apache-2.0 | https://github.com/rust-lang/rust |
| compiler-builtins 0.1.160 | MIT AND Apache-2.0 WITH LLVM-exception | https://github.com/rust-lang/compiler-builtins |

FFmpeg, dav1d, zimg and libzvbi are used unchanged as dynamic frameworks of their own, inside `MyPlayerGO.app/Frameworks`; the address above is the build they come from, with its scripts and patches. FriBidi is part of `Ass.framework`, also a dynamic framework, which `ios/scripts/build-libass.sh` builds from the original sources. AetherEngine is linked statically and unchanged, at the tag above; this repository has everything needed to link the app with another version of it.

## Fonts and artwork
| Item | License |
|---|---|
| Google Sans Flex (subset, instanced) | SIL Open Font License 1.1, https://openfontlicense.org. Copyright 2015 Google LLC. "Google Sans" is a trademark of Google. |
| OPPO Sans 4.0 (CJK subset) | Copyright 2019-2024 OPPO, all rights reserved; OPPO offers it free for personal and commercial use under its own terms (https://open.oppomobile.com). Bundled as a subset of its characters; glyph outlines are unchanged. |
| Jellyfin logo | CC BY-SA 4.0, copyright the Jellyfin contributors (https://github.com/jellyfin/jellyfin-ux). |
| Emby, Dolby, DTS, HDR10+, the cloud drives' and other marks | Trademarks of their owners, shown only to name the server type or the format of a file. |
| Kubai Icons | MIT (see below). |
| Landscape in the previews of the iOS settings | CC0 1.0, "Open Water During Sunset" by Ruston Youngblood (https://commons.wikimedia.org/wiki/File:Open_Water_During_Sunset_(Unsplash).jpg), cropped. |

## License texts

### Go standard library

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/egoist/mygo

```text
MIT License

Copyright (c) 2026 MyGo contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### github.com/dhowden/tag

```text
Copyright 2015, David Howden
All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

  Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

  Redistributions in binary form must reproduce the above copyright notice, this
  list of conditions and the following disclaimer in the documentation and/or
  other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/hirochachacha/go-smb2

```text
Copyright (c) 2016 Hiroshi Ioka. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/geoffgarside/ber

```text
Copyright (c) 2009 The Go Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/jlaffaye/ftp

```text
Copyright (c) 2011-2013, Julien Laffaye <jlaffaye@FreeBSD.org>

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
```

### github.com/pkg/sftp

```text
Copyright (c) 2013, Dave Cheney
All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

 * Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
 * Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/kr/fs

```text
Copyright (c) 2012 The Go Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### github.com/ebitengine/purego

Licensed under the Apache License, Version 2.0 (https://www.apache.org/licenses/LICENSE-2.0).

### github.com/jezek/xgb

```text
Copyright (c) 2009 The XGB Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google Inc. nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

Subject to the terms and conditions of this License, Google hereby
grants to You a perpetual, worldwide, non-exclusive, no-charge,
royalty-free, irrevocable (except as stated in this section) patent
license to make, have made, use, offer to sell, sell, import, and
otherwise transfer this implementation of XGB, where such license
applies only to those patent claims licensable by Google that are
necessarily infringed by use of this implementation of XGB. If You
institute patent litigation against any entity (including a
cross-claim or counterclaim in a lawsuit) alleging that this
implementation of XGB or a Contribution incorporated within this
implementation of XGB constitutes direct or contributory patent
infringement, then any patent licenses granted to You under this
License for this implementation of XGB shall terminate as of the date
such litigation is filed.
```

### golang.org/x/crypto

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### golang.org/x/image

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### golang.org/x/net

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### golang.org/x/sys

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### golang.org/x/text

```text
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### react

```text
MIT License

Copyright (c) Meta Platforms, Inc. and affiliates.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### react-dom

Same license as react above.

### scheduler

Same license as react above.

### kubai-icons-react

```text
MIT License

Copyright (c) 2026 Kubai087 and the Kubai Icons contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### MediaInfo

```text
BSD 2-Clause License

Copyright (c) 2002-2025, MediaArea.net SARL
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this
  list of conditions and the following disclaimer.

* Redistributions in binary form must reproduce the above copyright notice,
  this list of conditions and the following disclaimer in the documentation
  and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### libcurl

```text
COPYRIGHT AND PERMISSION NOTICE

Copyright (c) 1996 - 2026, Daniel Stenberg, <daniel@haxx.se>, and many
contributors, see the THANKS file.

All rights reserved.

Permission to use, copy, modify, and distribute this software for any purpose
with or without fee is hereby granted, provided that the above copyright
notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF THIRD PARTY RIGHTS. IN
NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE
OR OTHER DEALINGS IN THE SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall not
be used in advertising or otherwise to promote the sale, use or other dealings
in this Software without prior written authorization of the copyright holder.
```

### libbluray, mpv, FFmpeg, Temurin

GNU LGPL 2.1: https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html  
GNU GPL 2.0: https://www.gnu.org/licenses/old-licenses/gpl-2.0.html  
GNU GPL 3.0: see LICENSE  
Temurin: `runtime\bdj\jre\legal\` (GPL-2.0 with the Classpath Exception and third-party notices)
