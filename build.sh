#!/bin/bash
# Builds "MStr.app" in ~/Library/Caches/MStr-build (outside iCloud, which adds file metadata that codesign
# refuses) and runs the self-test.
#
#   ./build.sh            build + self-test, signed with your Apple Development certificate (so the Screen
#                         Recording permission survives rebuilds; an ad hoc signature changes every build)
#   ./build.sh --install  ...and copy it to /Applications
#   ./build.sh --release  Apple Silicon build signed ad hoc (no certificate, nothing personal in it),
#                         packed as dist/MStr-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")"
MODE="${1:-}"

if [[ "$MODE" == "--release" ]]; then
    swift build -c release --arch arm64
    BIN="$(swift build -c release --arch arm64 --show-bin-path)/MStr"
else
    swift build -c release
    BIN=".build/release/MStr"
fi
"$BIN" --selftest tests/images/*.png

OUT="$HOME/Library/Caches/MStr-build"
APP="$OUT/MStr.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MStr"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/* "$APP/Contents/Resources/"
xattr -cr "$APP"

if [[ "$MODE" == "--release" ]]; then
    strip -S "$APP/Contents/MacOS/MStr"        # debug symbols carry this Mac's build paths
    codesign --force --options runtime --sign - "$APP"
else
    IDENTITY="${SIGN_IDENTITY:-Apple Development}"
    if ! codesign --force --options runtime --sign "$IDENTITY" "$APP"; then
        echo "No '$IDENTITY' certificate: signing ad hoc (macOS will ask for Screen Recording again after each build)."
        codesign --force --sign - "$APP"
    fi
fi
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "$MODE" == "--install" ]]; then
    pkill -x MapleEXP 2>/dev/null || true      # the app's old name
    pkill -x MStr 2>/dev/null || true
    rm -rf "/Applications/Maple EXP.app" "/Applications/MStr.app"
    ditto "$APP" "/Applications/MStr.app"
    echo "Installed /Applications/MStr.app"
fi

if [[ "$MODE" == "--release" ]]; then
    VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
    STAGE="$OUT/dmg"
    rm -rf "$STAGE"
    mkdir -p "$STAGE" dist
    ditto "$APP" "$STAGE/MStr.app"
    ln -s /Applications "$STAGE/Applications"
    DMG="dist/MStr-$VERSION.dmg"
    rm -f "$DMG"
    hdiutil create -volname "MStr $VERSION" -srcfolder "$STAGE" -format UDZO -quiet "$DMG"
    shasum -a 256 "$DMG"
fi
