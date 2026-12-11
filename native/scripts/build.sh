#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-release}"

swift build --package-path "$ROOT" -c "$CONFIGURATION"
BIN_DIR="$(swift build --package-path "$ROOT" -c "$CONFIGURATION" --show-bin-path)"

APP="$ROOT/dist/TodoDesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/TodoDesk" "$APP/Contents/MacOS/TodoDesk"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# The header animation is the web page's own canvas code. It is copied in so the window can draw it without logging in.
mkdir -p "$APP/Contents/Resources/hero"
cp -R "$ROOT/../web/lib/heroes" "$APP/Contents/Resources/hero/heroes"
cp -R "$ROOT/../web/fonts" "$APP/Contents/Resources/hero/fonts"

ICONSET="$ROOT/.build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
swift "$ROOT/scripts/icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "$APP"
