#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CONFIGURATION="${CONFIGURATION:-debug}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"

case "$CONFIGURATION" in
    debug|release)
        ;;
    *)
        echo "Unsupported CONFIGURATION '$CONFIGURATION'. Use 'debug' or 'release'." >&2
        exit 64
        ;;
esac

swift build -c "$CONFIGURATION"

BUILD_DIR="$ROOT_DIR/.build/$CONFIGURATION"
APP_PATH="$BUILD_DIR/CanDisk.app"
CONTENTS_PATH="$APP_PATH/Contents"
MACOS_PATH="$CONTENTS_PATH/MacOS"
RESOURCES_PATH="$CONTENTS_PATH/Resources"
LAUNCH_DAEMONS_PATH="$CONTENTS_PATH/Library/LaunchDaemons"

rm -rf "$APP_PATH"
mkdir -p "$MACOS_PATH" "$RESOURCES_PATH" "$LAUNCH_DAEMONS_PATH"

cp "$BUILD_DIR/CanDisk" "$MACOS_PATH/CanDisk"
cp "$BUILD_DIR/CanDiskPrivilegedHelper" "$RESOURCES_PATH/CanDiskPrivilegedHelper"
cp "$ROOT_DIR/Packaging/CanDisk.icns" "$RESOURCES_PATH/CanDisk.icns"
cp "$ROOT_DIR/Packaging/CanDisk-Info.plist" "$CONTENTS_PATH/Info.plist"
cp "$ROOT_DIR/Packaging/network.dillon.candisk.privileged-helper.plist" \
    "$LAUNCH_DAEMONS_PATH/network.dillon.candisk.privileged-helper.plist"

CODESIGN_FLAGS=(--force --sign "$CODESIGN_IDENTITY")
if [[ "$CODESIGN_IDENTITY" != "-" ]]; then
    CODESIGN_FLAGS+=(--options runtime --timestamp)
fi

xattr -cr "$APP_PATH"
/usr/bin/codesign "${CODESIGN_FLAGS[@]}" "$RESOURCES_PATH/CanDiskPrivilegedHelper"
xattr -cr "$APP_PATH"
/usr/bin/codesign "${CODESIGN_FLAGS[@]}" --deep "$APP_PATH"
xattr -cr "$APP_PATH"

echo "$APP_PATH"
