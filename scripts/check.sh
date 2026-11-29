#!/usr/bin/env bash
# Compile Store.swift together with the check script and run it against a temp data dir.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp Sources/FocusStack/Store.swift "$tmp/Store.swift"
cp scripts/store-check.swift "$tmp/main.swift"
swiftc -o "$tmp/check" "$tmp/Store.swift" "$tmp/main.swift"
FOCUSSTACK_DATA_DIR="$tmp/data" "$tmp/check"
