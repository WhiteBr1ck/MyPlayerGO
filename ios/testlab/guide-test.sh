#!/bin/bash
# Signing in to a cloud account in the 欢迎引导: "the PC" (cmd/labsync) puts an
# account into a folder of its own on the lab's WebDAV, a fresh phone finds it.
# usage: guide-test.sh <command that runs GuideTests/testCloudSignIn with CLOUD=1>
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
export PATH="$PATH:$HOME/.local/bin:/usr/local/go/bin:/opt/homebrew/bin"
work=$(mktemp -d); folder=/labsync-guide
(cd "$here" && go build -o "$work/labsync" ./cmd/labsync) || exit 1
pc() { "$work/labsync" -data "$work/pc" -proto WebDAV -folder $folder "$@" > "$work/pc.json"; }
end() { pc clean 2>/dev/null; rmdir "${LAB:-$(dirname "$here")/build/lab}/media$folder" 2>/dev/null; rm -rf "$work"; }
trap end EXIT
pc clean 2>/dev/null
pc new anna geheim7 || { echo "the account couldn't be made"; exit 1; }
TEST_RUNNER_CLOUD=1 "$@"
