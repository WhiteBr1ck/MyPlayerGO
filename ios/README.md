# MyPlayerGO for iPhone and iPad

SwiftUI app, iOS 26 or later. The desktop app's Go services run inside it (`ios/backend`), films are played by [AetherEngine](https://github.com/superuser404notfound/AetherEngine) behind a protocol of our own (`ios/Packages/PlayerEngine`). How it looks and behaves: [DESIGN.md](DESIGN.md). What is done and open, and why it is built this way: [PROGRESS.md](PROGRESS.md).

## 装到自己的 iPhone 上

需要：这台 Mac 上的 Xcode 27、一个 Apple ID（免费的就可以）、一根数据线。

1. 打开 Xcode › Settings › Apple Accounts，点 + 登录 Apple ID。只用做一次。
2. 用数据线连上 iPhone，解锁，点「信任」。
3. iPhone 上打开 设置 › 隐私与安全性 › 开发者模式，手机会重启一次。没有这一项时，先让 Xcode 看到手机（Window › Devices and Simulators）。
4. 在仓库根目录运行：

   ```sh
   ios/scripts/install-iphone.sh --check   # 只检查准备好了没有
   ios/scripts/install-iphone.sh           # 编译、签名、安装、打开
   ```

   第一次大约 5 到 10 分钟。钥匙串要密码时，输入 Mac 的登录密码并点「始终允许」。
5. 第一次打开前，iPhone 上到 设置 › 通用 › VPN 与设备管理，点自己的 Apple ID，点「信任」。

到手机上以后按 [CHECKLIST.md](CHECKLIST.md) 试。测试片用数据线拷：`ios/scripts/copy-films.sh`。

免费 Apple ID 的限制：签名 7 天后失效，再运行一次脚本就好，数据还在；一台手机最多同时装 3 个这样签名的应用；7 天内最多登记 10 个应用标识。应用没有用到免费账户不允许的功能（没有推送、iCloud 和扩展）。

也可以在 Xcode 里直接打开 `ios/MyPlayerGO.xcodeproj` 运行：先运行一次 `ios/scripts/build-libass.sh`，再在 Signing & Capabilities 里选自己的团队，把 Bundle Identifier 改成自己的（构建设置 `MPG_BUNDLE_ID`）。

## Building

| | |
|---|---|
| `scripts/sim.sh create\|build\|run\|shot\|test <simulator>` | everything for the simulator |
| `scripts/build-ipa.sh` | an unsigned IPA, checked: `ios/build/MyPlayerGO-<version>-ios-arm64-unsigned.ipa` |
| `scripts/copy-films.sh` | films into the app on the phone, over the cable |
| `scripts/build-go.sh iphoneos\|iphonesimulator` | the Go services as a C archive (Xcode runs it by itself) |
| `scripts/build-libass.sh` | libass as a framework (needs meson and ninja; kept in `ios/build/libass` or `$MPG_LIBASS_DIR`) |
| `scripts/gen-api.sh` | the typed Swift calls from the Go code, after a change of it |
| `node --experimental-strip-types ios/tools/gen-strings.mjs` | the desktop app's texts |
| `tools/gen-licenses.py <SwiftPM checkouts> <libass folder>` | the acknowledgements, the Rust crates in libdovi among them |
| `testlab/lab.sh start\|stop\|status` | servers and films for tests, only on 127.0.0.1 ([TESTMEDIA.md](TESTMEDIA.md)) |

Needs Go 1.27, Xcode 27 with the iOS 27 SDK. The package versions are pinned in `Package.resolved`. Builds are kept in `ios/build` or `$MPG_BUILD_DIR`. The built-in TMDB key is read from `secrets/tmdb.key` of the repository (for a worktree, of the main checkout) or `$MPG_TMDB_KEY_FILE`; without one the app needs the user's own.

`MPG_DUAL_LAYER=1` in the environment builds the experimental composition of both layers of Dolby Vision Profile 7 FEL. It is off in every normal build.

Debug builds take `-fresh` (empty data), `-lab SMB,Jellyfin` (the test servers), `-home`, `-gallery` (the design kit). With any of them the 欢迎引导 of a first start stays away; `-fresh -guide` shows it.
