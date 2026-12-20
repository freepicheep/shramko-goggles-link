#!/bin/bash
# Makes the download for people who do not build: a signed, notarized "Shramko Goggles Link.app" in a ZIP.
#
#   GL_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
#   GL_NOTARY_PROFILE="goggles-link" \
#   scripts/release.sh
#
# Needs, once, on the Mac that makes the release:
#   - a "Developer ID Application" certificate in the keychain (Apple Developer Program)
#   - notarization credentials stored in the keychain under a profile name:
#       xcrun notarytool store-credentials "goggles-link" --apple-id YOU --team-id TEAMID
#     (asks for an app-specific password; nothing of it is kept in this repository)
#   - adb in Homebrew, so the build can copy it into the app (with --python-engine libusb too)
#
# Part of Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Shramko Goggles Link"
APP="$ROOT/dist/$APP_NAME.app"
RES="$APP/Contents/Resources"

say() { printf '\n== %s\n' "$1"; }
die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

[ -n "${GL_SIGN_IDENTITY:-}" ] || die "GL_SIGN_IDENTITY is not set (see the top of this script)"
[ -n "${GL_NOTARY_PROFILE:-}" ] || die "GL_NOTARY_PROFILE is not set (see the top of this script)"
case "$GL_SIGN_IDENTITY" in
  "Developer ID Application: "*) ;;
  *) die "GL_SIGN_IDENTITY must be a \"Developer ID Application: ...\" certificate" ;;
esac
security find-identity -v -p codesigning | grep -qF "\"$GL_SIGN_IDENTITY\"" \
  || die "the certificate \"$GL_SIGN_IDENTITY\" is not in the keychain"

say "Build"
GL_SIGN_IDENTITY="$GL_SIGN_IDENTITY" "$ROOT/scripts/build_app.sh" "$@"

say "The download must be complete: everything the app needs is inside"
PARTS=(bin/adb)
[ -x "$APP/Contents/MacOS/gl-engine" ] || PARTS+=(python/bin/python3 lib/libusb-1.0.dylib bin/ffmpeg)
for part in "${PARTS[@]}"; do
  [ -e "$RES/$part" ] || die "$part is not in the app; a download without it would not run"
done
codesign --verify --deep --strict "$APP" || die "the signature of the app does not verify"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ARCH="$(uname -m)"
ZIP="$ROOT/dist/ShramkoGogglesLink-macOS-app-$VERSION-$ARCH.zip"
UPLOAD="$ROOT/build/notarize.zip"

say "Notarization (Apple checks the app; usually a few minutes)"
rm -f "$UPLOAD" "$ZIP"
ditto -c -k --keepParent "$APP" "$UPLOAD"
xcrun notarytool submit "$UPLOAD" --keychain-profile "$GL_NOTARY_PROFILE" --wait \
  || die "notarization failed; see: xcrun notarytool log <id> --keychain-profile $GL_NOTARY_PROFILE"
rm -f "$UPLOAD"
xcrun stapler staple "$APP"          # the app then opens without asking Apple, also offline
spctl --assess --type execute "$APP" || die "Gatekeeper does not accept the app"

say "ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"       # after stapling, so the download carries the ticket
(cd "$ROOT/dist" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

printf '\nRelease: %s\n' "$ZIP"
