#!/bin/bash
# Builds "dist/Music Organizer.app" and dist/MusicOrganizer.zip.
# Version: 1.0.<number of commits>, so a local build and the CI release of the same commit match.
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"
VERSION="1.0.$BUILD"

# Command Line Tools ship no SwiftUI macro plugins for the macOS 27 SDK: fall back to the newest 26.x SDK.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == *CommandLineTools* ]]; then
  SDK=$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -1 || true)
  [[ -n "$SDK" ]] && export SDKROOT="$SDK"
fi

swift build -c release --product MusicOrganizer
BIN="$(swift build -c release --show-bin-path)/MusicOrganizer"

APP="dist/Music Organizer.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MusicOrganizer"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Support/Info.plist > "$APP/Contents/Info.plist"
[[ -f Support/AppIcon.icns ]] && cp Support/AppIcon.icns "$APP/Contents/Resources/"

codesign --force --sign - --timestamp=none "$APP"
ditto -c -k --keepParent "$APP" dist/MusicOrganizer.zip
echo "Built $APP ($VERSION)"
