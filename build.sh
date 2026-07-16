#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

APP="MacSpoof.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/WiFiChanger"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# The SPM target is still WiFiChanger; the shipped executable is MacSpoof to
# match CFBundleExecutable.
cp "$BIN" "$APP/Contents/MacOS/MacSpoof"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Location Services keys the scan against the code signature, so an unsigned
# bundle silently returns zero networks. Ad-hoc is enough for local use, but the
# identity changes on every rebuild and macOS re-asks for permission.
codesign --force --sign - --identifier com.gceoale.macspoof "$APP"

echo "Built $APP"
