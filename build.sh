#!/bin/bash
# Builds "Maple EXP.app" in ~/Library/Caches/MapleEXP-build (outside iCloud, which adds file
# metadata that codesign refuses), runs the self-test, and with --install copies it to /Applications.
# Signs with your Apple Development certificate so the Screen Recording permission survives rebuilds
# (an ad-hoc signature changes every build and macOS would ask again each time).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
.build/release/MapleEXP --selftest tests/images/*.png

APP="$HOME/Library/Caches/MapleEXP-build/Maple EXP.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MapleEXP "$APP/Contents/MacOS/MapleEXP"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/* "$APP/Contents/Resources/"

xattr -cr "$APP"
IDENTITY="${SIGN_IDENTITY:-Apple Development}"
if ! codesign --force --options runtime --sign "$IDENTITY" "$APP"; then
    echo "No '$IDENTITY' certificate: signing ad hoc (macOS will ask for Screen Recording again after each build)."
    codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x MapleEXP 2>/dev/null || true
    rm -rf "/Applications/Maple EXP.app"
    ditto "$APP" "/Applications/Maple EXP.app"
    echo "Installed /Applications/Maple EXP.app"
fi
