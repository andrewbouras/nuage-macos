#!/bin/bash
# Downloads the newest successful CI build of the muse-event-logger branch,
# ad-hoc signs it and installs it as /Applications/Nuage Muse.app.
# Usage: scripts/fetch-latest-build.sh [--no-install]   (--no-install stops after unpacking to ~/Developer/nuage-build)
set -euo pipefail

REPO="${NUAGE_MUSE_REPO:-andrewbouras/nuage-macos}"
BRANCH="muse-event-logger"
BUILD_DIR="$HOME/Developer/nuage-build"
DEST="/Applications/Nuage Muse.app"

RUN_ID=$(gh run list -R "$REPO" -b "$BRANCH" -w "Build Nuage Muse" -s success -L 1 --json databaseId --jq '.[0].databaseId')
if [ -z "$RUN_ID" ] || [ "$RUN_ID" = "null" ]; then
    echo "No successful build found for $BRANCH" >&2
    exit 1
fi
echo "Using CI run https://github.com/$REPO/actions/runs/$RUN_ID"

if pgrep -f "$BUILD_DIR/Nuage.app/Contents/MacOS/" >/dev/null; then
    echo "Quit the Nuage copy running from $BUILD_DIR first, then run this again." >&2
    exit 1
fi
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"
gh run download "$RUN_ID" -R "$REPO" -n Nuage-app -D "$BUILD_DIR"
ditto -x -k "$BUILD_DIR/Nuage.app.zip" "$BUILD_DIR"
rm "$BUILD_DIR/Nuage.app.zip"

APP="$BUILD_DIR/Nuage.app"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP"
echo "Minimum macOS: $(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"

if [ "${1:-}" = "--no-install" ]; then
    echo "Unpacked to $APP"
    exit 0
fi

if pgrep -f "$DEST/Contents/MacOS/" >/dev/null; then
    echo "Quit Nuage Muse first, then run this again." >&2
    exit 1
fi
rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "Installed $DEST"
