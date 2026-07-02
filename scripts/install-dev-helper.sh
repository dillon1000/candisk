#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LABEL="network.dillon.candisk.privileged-helper"
HELPER_SRC="$ROOT_DIR/.build/debug/CanDisk.app/Contents/Resources/CanDiskPrivilegedHelper"
HELPER_DST="/Library/PrivilegedHelperTools/$LABEL"
PLIST_DST="/Library/LaunchDaemons/$LABEL.plist"
TMP_PLIST="$(mktemp)"

cleanup() {
    rm -f "$TMP_PLIST"
}
trap cleanup EXIT

"$ROOT_DIR/scripts/build-app.sh" >/dev/null

if [[ ! -x "$HELPER_SRC" ]]; then
    echo "Missing helper at $HELPER_SRC" >&2
    exit 1
fi

cat >"$TMP_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$HELPER_DST</string>
    </array>
    <key>MachServices</key>
    <dict>
        <key>$LABEL</key>
        <true/>
    </dict>
    <key>RunAtLoad</key>
    <true/>
</dict>
</plist>
PLIST

plutil -lint "$TMP_PLIST" >/dev/null

sudo launchctl bootout system "$PLIST_DST" 2>/dev/null || true
sudo install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools
sudo install -o root -g wheel -m 755 "$HELPER_SRC" "$HELPER_DST"
sudo install -o root -g wheel -m 644 "$TMP_PLIST" "$PLIST_DST"
sudo launchctl bootstrap system "$PLIST_DST"
sudo launchctl enable "system/$LABEL"
sudo launchctl kickstart -k "system/$LABEL"

echo "Installed development privileged helper: $LABEL"
