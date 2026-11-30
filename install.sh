#!/bin/bash
#
# Installs the latest Insomnix into /Applications.
#
#   curl -fsSL https://raw.githubusercontent.com/tornikegomareli/Insomnix/main/install.sh | bash

set -euo pipefail

URL="https://github.com/tornikegomareli/Insomnix/releases/latest/download/Insomnix.dmg"
APP="/Applications/Insomnix.app"

fail() { echo "error: $*" >&2; exit 1; }

[[ "$(uname -s)" == "Darwin" ]] || fail "Insomnix runs on macOS only."
MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[[ "$MAJOR" -ge 26 ]] || fail "Insomnix needs macOS 26 or later. This Mac runs $(sw_vers -productVersion)."

WORK="$(mktemp -d)"
MOUNT="$WORK/mount"
cleanup() {
  hdiutil detach "$MOUNT" -quiet 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "Downloading Insomnix..."
curl -fsSL "$URL" -o "$WORK/Insomnix.dmg"
hdiutil attach "$WORK/Insomnix.dmg" -mountpoint "$MOUNT" -nobrowse -readonly -quiet
[[ -d "$MOUNT/Insomnix.app" ]] || fail "the download holds no Insomnix.app"

# A running copy must quit before its bundle is replaced.
pkill -x Insomnix 2>/dev/null || true
rm -rf "$APP"
ditto "$MOUNT/Insomnix.app" "$APP"

open "$APP"
echo "Insomnix is installed. Look for the owl eyes in the menu bar."
