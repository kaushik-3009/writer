#!/bin/sh
# Builds a release Writer.app into ./build
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/Writer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Writer" "$APP/Contents/MacOS/Writer"
strip -x "$APP/Contents/MacOS/Writer"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($(du -sh "$APP" | cut -f1))"
echo "Install: cp -R $APP /Applications/"
