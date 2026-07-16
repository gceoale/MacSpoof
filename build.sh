#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

APP="WiFiChanger.app"

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/WiFiChanger" "$APP/Contents/MacOS/WiFiChanger"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Location Services keys the scan against the code signature, so an unsigned
# bundle silently returns zero networks. Ad-hoc is enough for local use, but the
# identity changes on every rebuild and macOS re-asks for permission.
codesign --force --sign - --identifier com.gceoale.wifichanger "$APP"

echo "Built $APP"
