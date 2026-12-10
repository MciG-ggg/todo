#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/scripts/build.sh"

DEST="$HOME/Applications"
mkdir -p "$DEST"
pkill -f "$DEST/TodoDesk.app/Contents/MacOS/TodoDesk" 2>/dev/null || true
rm -rf "$DEST/TodoDesk.app"
cp -R "$ROOT/dist/TodoDesk.app" "$DEST/TodoDesk.app"
open "$DEST/TodoDesk.app"
echo "installed $DEST/TodoDesk.app"
