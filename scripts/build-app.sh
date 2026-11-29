#!/usr/bin/env bash
# Build FocusStack.app (no Xcode needed). Pass --install to copy it into ~/Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/FocusStack.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/FocusStack "$APP/Contents/MacOS/FocusStack"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  pkill -x FocusStack 2>/dev/null || true
  rm -rf "$HOME/Applications/FocusStack.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed to ~/Applications/FocusStack.app"
fi
