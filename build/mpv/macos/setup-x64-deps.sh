#!/usr/bin/env bash
# Compatibility wrapper for setup-deps.sh --arch x86_64.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
exec "$SCRIPT_DIR/setup-deps.sh" --arch x86_64 "$@"
