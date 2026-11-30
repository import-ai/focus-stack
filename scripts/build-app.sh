#!/usr/bin/env bash
# Build FocusStack.app (no Xcode needed for the default single-arch build).
#
#   ./scripts/build-app.sh             build/FocusStack.app, ad-hoc signed
#   ./scripts/build-app.sh --install   also copy into ~/Applications
#
# Environment:
#   FOCUSSTACK_UNIVERSAL=1             build arm64 + x86_64 (needs full Xcode)
#   FOCUSSTACK_SIGN_IDENTITY=<id>      sign with this identity (hardened runtime + timestamp);
#                                      defaults to "-" (ad-hoc)
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${FOCUSSTACK_SIGN_IDENTITY:--}"

if [[ -n "${FOCUSSTACK_UNIVERSAL:-}" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  bin=.build/apple/Products/Release/FocusStack
else
  swift build -c release
  bin=.build/release/FocusStack
fi

APP=build/FocusStack.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$bin" "$APP/Contents/MacOS/FocusStack"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ "$identity" == "-" ]]; then
  codesign --force --sign - "$APP" >/dev/null
else
  codesign --force --options runtime --timestamp --sign "$identity" "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  pkill -x FocusStack 2>/dev/null || true
  rm -rf "$HOME/Applications/FocusStack.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed to ~/Applications/FocusStack.app"
fi
