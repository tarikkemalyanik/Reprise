#!/bin/bash
# Package Reprise.app into a drag-to-install DMG (the app plus an
# Applications shortcut). Uses only the built-in hdiutil, so it runs on any
# Mac and on GitHub's macOS runners without extra tools.
#
# Usage: scripts/make_dmg.sh [path/to/Reprise.app] [output.dmg]
#   defaults: /Applications/Reprise.app  →  dist/Reprise-<version>.dmg
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-/Applications/Reprise.app}"

if [ ! -d "$APP" ]; then
    echo "✗ $APP not found. Run ./build.sh first." >&2
    exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="${2:-$ROOT/dist/Reprise-$VERSION.dmg}"

STAGE="$(mktemp -d)/Reprise"
mkdir -p "$STAGE" "$(dirname "$OUT")"
trap 'rm -rf "$(dirname "$STAGE")"' EXIT

# ditto (unlike cp) preserves the code signature and extended attributes.
ditto "$APP" "$STAGE/Reprise.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT"
echo "→ Creating $(basename "$OUT")..."
# hdiutil occasionally fails on CI runners with "Resource busy"; retry.
for attempt in 1 2 3; do
    if hdiutil create -volname "Reprise" -srcfolder "$STAGE" -ov -fs HFS+ -format UDZO "$OUT"; then
        break
    fi
    if [ "$attempt" = 3 ]; then
        echo "✗ hdiutil failed three times." >&2
        exit 1
    fi
    echo "  …hdiutil failed, retrying in 5 s ($attempt/3)"
    sleep 5
done

hdiutil verify "$OUT"
echo "✅ $OUT"
