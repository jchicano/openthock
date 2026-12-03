#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/OpenThock.app"

echo "Building OpenThock ($CONFIG)…"
swift build -c "$CONFIG" --product OpenThock

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/OpenThock"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/OpenThock"
cp Support/Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/OpenThock"

if [[ -f Support/AppIcon.icns ]]; then
    cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature. Enough for local use; a Developer ID signature is needed
# for distribution. Rebuilding changes the CDHash, so macOS may ask for
# Accessibility permission again after a rebuild.
codesign --force --sign - "$APP" >/dev/null 2>&1 || {
    echo "warning: ad-hoc codesign failed; the app will still run locally" >&2
}

echo "Built $APP"
echo "Run it with: open \"$APP\""
