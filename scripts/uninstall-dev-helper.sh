#!/usr/bin/env bash
set -euo pipefail

LABEL="network.dillon.candisk.privileged-helper"
HELPER_DST="/Library/PrivilegedHelperTools/$LABEL"
PLIST_DST="/Library/LaunchDaemons/$LABEL.plist"

sudo launchctl bootout system "$PLIST_DST" 2>/dev/null || true
sudo launchctl bootout "system/$LABEL" 2>/dev/null || true
sudo rm -f "$PLIST_DST" "$HELPER_DST"

echo "Removed development privileged helper: $LABEL"
