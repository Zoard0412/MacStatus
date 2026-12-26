#!/bin/zsh
# Builds MacStatus.app. Usage:
#   ./build.sh            → build into ./build/MacStatus.app
#   ./build.sh install    → build, copy to /Applications and (re)start it
#   ./build.sh release    → build and pack ./build/MacStatus-<version>.zip
set -euo pipefail
cd "$(dirname "$0")"

APP=build/MacStatus.app
echo "▸ Fordítás (release)…"
# Stop on a failed build; otherwise an older binary would be packaged silently.
swift build -c release --arch arm64 || { echo "✗ Fordítási hiba"; exit 1; }
BIN="$(swift build -c release --arch arm64 --show-bin-path)/MacStatus"

echo "▸ Önellenőrzés…"
"$BIN" --selftest || { echo "✗ Az önellenőrzés hibát talált"; exit 1; }

echo "▸ App csomag összeállítása…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MacStatus"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [[ ! -f build/AppIcon.icns ]]; then
    swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
    rm -rf build/AppIcon.iconset
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - --options runtime "$APP"
echo "✓ Kész: $APP"

if [[ "${1:-}" == "install" ]]; then
    DEST=/Applications/MacStatus.app
    pkill -x MacStatus 2>/dev/null && sleep 0.5 || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "✓ Telepítve és elindítva: $DEST"
fi

if [[ "${1:-}" == "release" ]]; then
    VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
    ZIP="build/MacStatus-$VERSION.zip"
    codesign --verify --strict "$APP"
    rm -f "$ZIP"
    ditto -c -k --keepParent --norsrc --noextattr "$APP" "$ZIP"
    echo "✓ Kiadási csomag: $ZIP"
fi
