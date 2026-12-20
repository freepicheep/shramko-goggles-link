#!/bin/bash
# Packages macOS release artifacts: drag-to-Applications .dmg and .zip with SHA-256 checksums.
# Reuses mac-app/scripts/build_app.sh and embeds shared assets/ (14 languages, community, analog channel).
# Part of Shramko Goggles Link (AGPL-3.0-or-later).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MAC_ROOT="$ROOT/mac-app"
OUT_DIR="${1:-$ROOT/release-out}"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
ARCH="$(uname -m)"
APP_NAME="Shramko Goggles Link"

mkdir -p "$OUT_DIR"

echo "== Building $APP_NAME.app ($VERSION, $ARCH)"
"$MAC_ROOT/scripts/build_app.sh"

APP="$MAC_ROOT/dist/$APP_NAME.app"
[ -d "$APP" ] || { echo "ERROR: $APP not produced" >&2; exit 1; }

# Ensure shared assets (i18n, community.json, signed analog channel) are bundled in Resources/assets.
mkdir -p "$APP/Contents/Resources/assets"
cp -R "$ROOT/assets/"* "$APP/Contents/Resources/assets/"

ZIP_NAME="ShramkoGogglesLink-${VERSION}-macOS-${ARCH}.zip"
DMG_NAME="ShramkoGogglesLink-${VERSION}-macOS-${ARCH}.dmg"

echo "== Creating $ZIP_NAME"
rm -f "$OUT_DIR/$ZIP_NAME"
ditto -c -k --keepParent "$APP" "$OUT_DIR/$ZIP_NAME"

echo "== Creating $DMG_NAME"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
rm -f "$OUT_DIR/$DMG_NAME"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGING" -ov -format UDZO "$OUT_DIR/$DMG_NAME"

(cd "$OUT_DIR" && shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > "SHA256SUMS-macOS-${ARCH}.txt")
echo "== Done: $OUT_DIR/$DMG_NAME and $OUT_DIR/$ZIP_NAME"
