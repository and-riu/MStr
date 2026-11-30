#!/bin/bash
# Builds "MStr.app" in ~/Library/Caches/MStr-build (outside iCloud, which adds file
# metadata that codesign refuses), runs the self-test, and with --install copies it to /Applications.
# Signs with your Apple Development certificate so the Screen Recording permission survives rebuilds
# (an ad-hoc signature changes every build and macOS would ask again each time).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
.build/release/MStr --selftest tests/images/*.png

APP="$HOME/Library/Caches/MStr-build/MStr.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MStr "$APP/Contents/MacOS/MStr"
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
    pkill -x MapleEXP 2>/dev/null || true      # the app's old name
    pkill -x MStr 2>/dev/null || true
    rm -rf "/Applications/Maple EXP.app" "/Applications/MStr.app"
    ditto "$APP" "/Applications/MStr.app"
    echo "Installed /Applications/MStr.app"
fi
