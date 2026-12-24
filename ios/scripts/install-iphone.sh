#!/bin/bash
# 编译、用你的 Apple ID 签名，并装到用数据线连着的 iPhone 或 iPad 上。
#   ios/scripts/install-iphone.sh            编译并安装
#   ios/scripts/install-iphone.sh --check    只检查准备好了没有，什么都不做
# 可选：TEAM=ABCDE12345 指定团队，DEVICE=<名称或标识符> 指定设备。
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
dd=${MPG_BUILD_DIR:-$here/build/xcode/phone}
check=; [ "${1:-}" = --check ] && check=1
say() { printf '%s\n' "$*"; }
stop() { say "✗ $1"; shift; for l in "$@"; do say "  $l"; done; exit 1; }

# 0. 装的是哪个提交
commit=$(git -C "$here" log -1 --format='%h %cd' --date=format:'%m-%d %H:%M')
[ -z "$(git -C "$here/.." status --porcelain)" ] || { say "! 有没提交的改动，装上去的会和提交 $commit 不同："; git -C "$here/.." status --short; }
say "✓ 提交：$commit"

# 1. 设备
json=$(mktemp); trap 'rm -f "$json"' EXIT
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true
found=$(DEVICE="${DEVICE:-}" /usr/bin/python3 -I - "$json" <<'PY'
import json, os, sys
try: devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: devices = []
want = os.environ.get("DEVICE", "")
for d in devices:
    h, p, c = d.get("hardwareProperties", {}), d.get("deviceProperties", {}), d.get("connectionProperties", {})
    if h.get("platform") not in ("iOS", "iPadOS") or h.get("reality") == "simulated": continue
    if want and want not in (d.get("identifier"), h.get("udid"), p.get("name")): continue
    if c.get("tunnelState") == "unavailable" and not want: continue
    print("|".join(str(x or "").replace("|", " ") for x in [d["identifier"], h.get("udid", ""), p.get("name", ""), h.get("marketingName", ""), p.get("osVersionNumber", ""), p.get("developerModeStatus", ""), c.get("pairingState", "")]))
    break
PY
)
[ -n "$found" ] || stop "没有找到 iPhone" "用数据线连上，解锁手机，在手机上点「信任」。"
IFS='|' read -r id udid name model os devmode paired <<< "$found"
say "✓ 设备：${name}，${model}，iOS $os"
[ "$paired" = paired ] || stop "手机还没有信任这台 Mac" "解锁手机，在弹窗里点「信任」，再运行一次。"
[ "$devmode" = enabled ] || stop "手机没有打开开发者模式" "设置 › 隐私与安全性 › 开发者模式，打开后手机会重启。" "（没有这一项时，先打开 Xcode › Window › Devices and Simulators，看到手机后就会出现。）"

# 2. 团队：Xcode 里登录的 Apple ID
team=${TEAM:-}
if [ -z "$team" ]; then
  team=$(defaults export com.apple.dt.Xcode - 2>/dev/null | /usr/bin/python3 -I -c '
import plistlib, sys
try: p = plistlib.loads(sys.stdin.buffer.read())
except Exception: p = {}
teams = [t for l in (p.get("IDEProvisioningTeams") or p.get("IDEProvisioningTeamByIdentifier") or {}).values() for t in l]
teams.sort(key=lambda t: bool(t.get("isFreeProvisioningTeam")))
print(teams[0].get("teamID", "") if teams else "")')
fi
[ -n "$team" ] || stop "Xcode 里还没有登录 Apple ID" "打开 Xcode › Settings › Apple Accounts，点 + 登录（免费账户就可以），再运行一次。"
say "✓ 团队：$team"
bundle=io.github.whitebr1ck.myplayergo.ios.$(echo "$team" | tr 'A-Z' 'a-z')
[ -n "$check" ] && { say "✓ 可以安装了"; exit 0; }

# 3. 编译和签名
"$here/scripts/build-libass.sh"
mkdir -p "$dd"
say "… 正在编译（第一次约 5 到 10 分钟）。如果弹出钥匙串密码，输入 Mac 的登录密码并点「始终允许」。"
if ! xcodebuild -project "$here/MyPlayerGO.xcodeproj" -scheme MyPlayerGO -configuration Release \
  -destination "id=$udid" -derivedDataPath "$dd" -clonedSourcePackagesDirPath "$dd/spm" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration -skipPackagePluginValidation \
  COMPILER_INDEX_STORE_ENABLE=NO DEVELOPMENT_TEAM="$team" MPG_BUNDLE_ID="$bundle" build > "$dd/build.log" 2>&1; then
  { grep -E "error:" "$dd/build.log" || tail -5 "$dd/build.log"; } | sort -u | cut -c1-300 | head -12
  stop "没有编译成功" "完整记录：$dd/build.log" \
    "提到 maximum number of apps：免费账户一台手机最多装 3 个，删掉一个自己签名的应用。" \
    "提到 bundle identifier / App ID：免费账户每 7 天最多注册 10 个，过几天再试，或者换一个 Apple ID。"
fi
say "✓ 编译完成"

# 4. 安装和打开
xcrun devicectl device install app --device "$id" "$dd/Build/Products/Release-iphoneos/MyPlayerGO.app" >"$dd/install.log" 2>&1 || { tail -5 "$dd/install.log"; stop "没有装上" "解锁手机再运行一次。完整记录：$dd/install.log"; }
printf '%s\n%s\n' "$id" "$bundle" > "$dd/installed" # for copy-films.sh
say "✓ 已经装到 $name"
if xcrun devicectl device process launch --device "$id" "$bundle" >"$dd/launch.log" 2>&1; then say "✓ 已打开"; else
  say "手机上第一次打开前：设置 › 通用 › VPN 与设备管理，点你的 Apple ID，点「信任」。"
fi
say "免费 Apple ID 签名的应用 7 天后打不开：再运行一次这个脚本，数据还在。"
