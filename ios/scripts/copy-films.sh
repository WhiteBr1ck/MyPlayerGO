#!/bin/bash
# 用数据线把测试片拷进手机上 MyPlayerGO 的文件夹，不经过任何网络。先运行 install-iphone.sh。
#   ios/scripts/copy-films.sh          HDR、音频、字幕、格式（约 1.2 GB）
#   ios/scripts/copy-films.sh --disc   再加一部 Profile 7 FEL 原盘（多 2.1 GB）
#   ios/scripts/copy-films.sh --list   只列出会拷什么
#   ios/scripts/copy-films.sh <文件或文件夹>…   拷自己的片子
# 手机上：媒体库 › + › 列表最下面「在这台 iPhone 上」里点「测试片」。
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
lab=${LAB:-$here/build/lab}/media
last=${MPG_BUILD_DIR:-$here/build/xcode/phone}/installed
list=; from=()
case "${1:-}" in
  --list) list=1; set -- ;;
  --disc) from=("$lab/电影/银翼杀手2049 (2017)"); set -- ;;
esac
if [ $# -gt 0 ]; then from=("$@"); else from=("$lab/测试/HDR" "$lab/测试/音频" "$lab/测试/字幕" "$lab/测试/格式" ${from[@]+"${from[@]}"}); fi
for f in "${from[@]}"; do [ -e "$f" ] || { echo "✗ 没有 $f"; exit 1; }; du -sh "$f"; done
[ -z "$list" ] || exit 0
[ -f "$last" ] || { echo "✗ 先运行 ios/scripts/install-iphone.sh"; exit 1; }
{ read -r id; read -r bundle; } < "$last"
for f in "${from[@]}"; do
  xcrun devicectl device copy to --device "$id" --domain-type appDataContainer --domain-identifier "$bundle" \
    --source "$f" --destination "Documents/测试片/$(basename "$f")" --timeout 1800 --quiet || { echo "✗ 没有拷成：$(basename "$f")。手机解锁了吗？也可以在访达里选中 iPhone › 文件，把片子拖到 MyPlayerGO 上。"; exit 1; }
  echo "✓ $(basename "$f")"
done
