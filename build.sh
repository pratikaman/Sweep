#!/bin/bash
# Assembles Sweep.app from source. No Xcode project required.
set -euo pipefail
cd "$(dirname "$0")"

APP="Sweep.app"
BUILD="build"
# swiftc on this machine defaults its deployment target to the running OS. Pinning
# keeps the binary launchable if the OS is ever rolled back, and matches Info.plist.
TARGET="$(uname -m)-apple-macos14.0"

rm -rf "$APP" "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$BUILD"

# Shared sources — the CLI tools compile against exactly what the app runs.
CORE="Sources/Shell.swift Sources/Safety.swift Sources/Models.swift Sources/Discovery.swift Sources/Catalog.swift"

echo "▸ safety tests"
# shellcheck disable=SC2086
swiftc -target "$TARGET" -framework SwiftUI -framework AppKit \
    $CORE Tools/safetytest/main.swift -o "$BUILD/safetytest"
"$BUILD/safetytest" | tail -1

echo "▸ compiling"
swiftc -O -target "$TARGET" \
    -framework SwiftUI -framework AppKit \
    Sources/*.swift \
    -o "$APP/Contents/MacOS/Sweep"

echo "▸ icon"
swiftc -O -target "$TARGET" Tools/MakeIcon.swift -o "$BUILD/makeicon"
"$BUILD/makeicon" "$BUILD/AppIcon.iconset" >/dev/null
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

echo "▸ audit CLI"
# shellcheck disable=SC2086
swiftc -O -target "$TARGET" -framework SwiftUI -framework AppKit \
    $CORE Tools/audit/main.swift -o "$APP/Contents/MacOS/sweep-audit"

echo "▸ bundle"
cp Resources/Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▸ signing (ad-hoc)"
codesign --force --sign - --timestamp=none "$APP" 2>/dev/null

rm -rf "$BUILD"
echo "✓ built $(pwd)/$APP"

if [ "${1:-}" = "--install" ]; then
    DEST="/Applications/Sweep.app"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    echo "✓ installed $DEST"
fi
