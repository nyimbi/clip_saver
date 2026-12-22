#!/bin/bash
# Builds and installs everything: the app, the browser host and the Quick Actions.
# The previous app is kept. Pass the Chrome extension ID the first time.
set -euo pipefail

cd "$(dirname "$0")/.."
DERIVED="$(mktemp -d)"
APP="/Applications/Clipboard_saver.app"
BACKUPS="$HOME/Library/Application Support/Clipboard_saver/app-backups"
MANIFEST="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts/datacraft.Clipboard_saver.json"

# The ID given, or the one already installed.
ID="${1:-}"
if [ -z "$ID" ] && [ -f "$MANIFEST" ]; then
	ID="$(sed -n 's|.*chrome-extension://\([a-p]\{32\}\)/.*|\1|p' "$MANIFEST" | head -n1)"
fi

echo "--- app"
xcodebuild -project Clipboard_saver.xcodeproj -scheme Clipboard_saver -configuration Release \
	-destination 'platform=macOS' -derivedDataPath "$DERIVED" build >"$DERIVED/build.log" 2>&1 || {
	echo "the build failed; log: $DERIVED/build.log" >&2
	exit 1
}
BUILT="$DERIVED/Build/Products/Release/Clipboard_saver.app"

pkill -x Clipboard_saver || true
if [ -d "$APP" ]; then
	mkdir -p "$BACKUPS"
	mv "$APP" "$BACKUPS/Clipboard_saver.$(date +%Y%m%d-%H%M%S).app"
fi
cp -R "$BUILT" "$APP"

echo "--- browser host"
./bridge/host/build.sh
if [ -n "$ID" ]; then
	./bridge/host/install.sh "$ID"
else
	echo "No extension ID yet. Load bridge/extension in chrome://extensions,"
	echo "then run: scripts/install.sh <extension id>"
fi

echo "--- quick actions"
./quickactions/install.sh

open "$APP"
echo "installed"
