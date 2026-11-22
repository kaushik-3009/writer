#!/bin/sh
# Builds a release Writer.app into ./build
#   ./build.sh            build only
#   ./build.sh install    build and copy to /Applications
#   ./build.sh dist       build, then package build/Writer-<version>.zip (for in-app updates)
#                         and build/Writer-<version>.dmg (drag to Applications)
set -e
cd "$(dirname "$0")"
swift build -c release
APP=build/Writer.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Writer" "$APP/Contents/MacOS/Writer"
strip -x "$APP/Contents/MacOS/Writer"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/Renderers "$APP/Contents/Resources/Renderers"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($(du -sh "$APP" | cut -f1))"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
case "$1" in
  install)
    pkill -x Writer 2>/dev/null && sleep 0.5 || true
    rm -rf /Applications/Writer.app
    cp -R "$APP" /Applications/
    echo "Installed /Applications/Writer.app ($VERSION)"
    ;;
  dist)
    ZIP="build/Writer-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Packaged $ZIP ($(du -sh "$ZIP" | cut -f1))"
    DMG="build/Writer-$VERSION.dmg"
    STAGE=$(mktemp -d)
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    rm -f "$DMG"
    hdiutil create -quiet -volname "Writer $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"
    rm -rf "$STAGE"
    echo "Packaged $DMG ($(du -sh "$DMG" | cut -f1))"
    ;;
esac
