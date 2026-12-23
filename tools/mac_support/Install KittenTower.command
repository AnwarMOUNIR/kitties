#!/bin/bash
# Kitten Tower — one-step installer for the ZIP download (macOS 11+ / Intel 10.15+).
# Copies the bundled signed app into /Applications, clears Gatekeeper's quarantine flag
# and re-applies a local ad-hoc signature (the app is not Developer-ID notarized), then opens it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HERE/KittenTower.app"
DEST="/Applications/KittenTower.app"

if [ ! -d "$APP" ]; then
  echo "KittenTower.app was not found next to this installer."
  echo "Please unzip the whole archive first, then double-click Install KittenTower.command again."
  read -r -p "Press Return to close..." _ || true
  exit 1
fi

echo "Installing Kitten Tower into /Applications ..."
/usr/bin/pkill -x KittenTower 2>/dev/null || true
if [ -w "/Applications" ]; then
  rm -rf "$DEST"
  /bin/cp -R "$APP" "$DEST"
else
  sudo rm -rf "$DEST"
  sudo /bin/cp -R "$APP" "$DEST"
fi

# The app is ad-hoc signed (no paid Apple Developer ID). Remove the browser quarantine
# flag and re-sign locally so macOS 11–15+ Apple Silicon & Intel will run it.
/usr/bin/xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
if [ -w "$DEST" ]; then
  /usr/bin/codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
else
  sudo /usr/bin/codesign --force --deep --sign - "$DEST" >/dev/null 2>&1 || true
fi
/usr/bin/touch "$DEST"

echo "Done — opening Kitten Tower."
/usr/bin/open "$DEST"
