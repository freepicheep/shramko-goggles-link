#!/bin/bash
# Builds "Shramko Goggles Link.app" into dist/, using the Swift engine (`gl-engine` from swift-core/)
# and the on-goggles receiver (`goggles-mods/dist`). Downloads nothing.
#
#   scripts/build_app.sh              build and run Swift tests
#   scripts/build_app.sh --no-tests   the tests ran already (CI runs them as steps of their own)
#
# Needs: Xcode or the Command Line Tools (swift), and adb in Homebrew (copied into the app;
# brew install --cask android-platform-tools), or SHRAMKO_MAC_DEPS pointing to a folder with adb.
#
# Part of Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$ROOT/.." && pwd)"
APP_NAME="Shramko Goggles Link"
BUNDLE_ID="org.shramko.goggleslink"
VERSION="$(tr -d ' \t\r\n' < "$CORE/VERSION")"
COMMIT="${SHRAMKO_COMMIT:-$(git -C "$CORE" rev-parse --short=7 HEAD 2>/dev/null || echo local)}"
FINAL_APP="$ROOT/dist/$APP_NAME.app"
APP="$ROOT/build/stage/$APP_NAME.app"     # assembled here; moved to dist/ only after every check passed
RES="$APP/Contents/Resources"
TESTS=1

say() { printf '\n== %s\n' "$1"; }
die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

for option in "$@"; do
  case "$option" in
    --no-tests) TESTS=0 ;;
    *) die "unknown option: $option" ;;
  esac
done
[ -n "$VERSION" ] || die "no version in $CORE/VERSION"

DEPS="${SHRAMKO_MAC_DEPS:-}"
if [ -n "$DEPS" ]; then
  DEPS="$(cd "$DEPS" && pwd)" || die "SHRAMKO_MAC_DEPS is not a folder"
  [ -f "$DEPS/adb" ] || die "adb is not in SHRAMKO_MAC_DEPS ($DEPS)"
fi

say "Receiver files: checksums"
(cd "$CORE/goggles-mods/dist" && shasum -a 256 -c SHA256SUMS.txt) \
  || die "a receiver file does not match SHA256SUMS.txt; not building"

say "Localization: German translation is complete"
"$ROOT/scripts/check_localization.sh"

# Prefer Apple's Xcode / CLT /usr/bin/swift over open-source Swift.org toolchains (e.g. swiftly):
# open-source toolchains embed a ~/Library/Developer/Toolchains/... LC_RPATH into the binaries.
SWIFT_BIN="swift"
if [ -x /usr/bin/swift ]; then
  SWIFT_BIN="/usr/bin/swift"
fi
run_swift() { env -u TOOLCHAINS "$SWIFT_BIN" "$@"; }

if [ "$TESTS" = 1 ]; then
  say "Tests"
  (cd "$CORE/core" && run_swift test 2>&1 | tail -1)
  (cd "$ROOT/app" && run_swift test 2>&1 | tail -1)
fi

say "Swift build (release)"
# The compiler writes source paths into the programs (for #file and the debugger). Mapped to ".",
# the build Mac's folders and account name stay out of what is published.
SWIFT_FLAGS=(-c release -Xswiftc -file-prefix-map -Xswiftc "$ROOT=."
             -Xswiftc -file-prefix-map -Xswiftc "$CORE/core=core")
(cd "$ROOT/app" && run_swift build "${SWIFT_FLAGS[@]}" 2>&1 | tail -1)
BINARY="$(cd "$ROOT/app" && run_swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/GogglesLink"
HELPER=gl-engine
HELPER_ID="$BUNDLE_ID.engine"
[ -x "$BINARY" ] || die "the app binary was not built"
[ -x "$(dirname "$BINARY")/$HELPER" ] || die "$HELPER was not built"

say "App bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES/upstream/goggles-mods" "$RES/licenses"
cp "$BINARY" "$APP/Contents/MacOS/GogglesLink"
cp "$(dirname "$BINARY")/$HELPER" "$APP/Contents/MacOS/$HELPER"
# Without the debugger's list of object files, which names the build folder too.
strip -S "$APP/Contents/MacOS/GogglesLink" "$APP/Contents/MacOS/$HELPER" 2>/dev/null \
  || die "the programs could not be stripped"

rsync -a "$CORE/goggles-mods/dist" "$RES/upstream/goggles-mods/"
cp "$CORE"/{LICENSE,NOTICE,THIRD_PARTY.md} "$RES/upstream/"
printf 'Shramko Goggles Link %s, commit %s of https://github.com/AndriiShramko/shramko-goggles-link\n' \
  "$VERSION" "$COMMIT" > "$RES/upstream/CORE_COMMIT"
cp "$CORE"/packaging/licenses/goggles-bridge-LICENSE.GPLv3.txt "$RES/licenses/"
cp "$ROOT/NOTICE" "$RES/NOTICE"

if [ -n "$DEPS" ]; then
  # adb keeps Google's signature.
  mkdir -p "$RES/bin"
  cp "$DEPS/adb" "$RES/bin/"
  cp "$CORE/packaging/licenses/PLATFORM-TOOLS-NOTICE.txt" "$RES/licenses/"
else
  # adb: Google's own build from Android SDK Platform-Tools (Homebrew cask android-platform-tools).
  ADB=""
  for prefix in /opt/homebrew /usr/local; do
    [ -z "$ADB" ] && [ -x "$prefix/bin/adb" ] && ADB="$(realpath "$prefix/bin/adb")"
  done
  if [ -n "$ADB" ]; then
    ADB_HOME="$(dirname "$ADB")"
    [ -f "$ADB_HOME/NOTICE.txt" ] || die "the notices of adb are not next to it: $ADB_HOME/NOTICE.txt"
    mkdir -p "$RES/bin" "$RES/licenses"
    cp "$ADB" "$RES/bin/adb"
    cp "$ADB_HOME/NOTICE.txt" "$RES/licenses/adb-NOTICE.txt"
    printf '%s\nUnmodified, from Android SDK Platform-Tools: https://developer.android.com/tools/releases/platform-tools\nSource: https://android.googlesource.com/platform/packages/modules/adb\n' \
      "$("$ADB" version | sed -n 2p)" > "$RES/licenses/adb-SOURCE.txt"
  fi
fi

cp "$ROOT/app/Resources/AppIcon.icns" "$RES/AppIcon.icns"     # drawn by scripts/make_icon.swift
cp "$CORE/assets/community.json" "$RES/community.json"     # the people; the window shows them
cp "$CORE/assets/analog_channel_builtin.json" "$CORE/assets/analog_channel_builtin.json.sig" "$RES/"     # signed built-in analog channel floor
cp -R "$ROOT/app/Resources/en.lproj" "$ROOT/app/Resources/de.lproj" "$RES/"   # English source, German translation
cp "$ROOT/LICENSE" "$RES/LICENSE"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>$APP_NAME</string>
	<key>CFBundleDisplayName</key><string>$APP_NAME</string>
	<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
	<key>CFBundleExecutable</key><string>GogglesLink</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSHumanReadableCopyright</key><string>AGPL-3.0-or-later. (c) Andrii Shramko and contributors; Mac app by swissgenfpv. Not affiliated with DJI.</string>
</dict>
</plist>
PLIST

say "Receiver files in the bundle: checksums"
(cd "$RES/upstream/goggles-mods/dist" && shasum -a 256 -c SHA256SUMS.txt >/dev/null) \
  || die "receiver files changed while copying"

say "Nothing of the build Mac in the bundle (home folder, account name)"
LEAKS=""
[ -n "${CI:-}" ] || LEAKS="$(grep -rlaF -e "$HOME" -e "/Users/$(id -un)" "$APP" || true)"
[ -z "$LEAKS" ] || die "these files name the build Mac's folders: $LEAKS"

# GL_SIGN_IDENTITY names a "Developer ID Application: ..." certificate in the keychain (set by
# scripts/release.sh). Without it the signature is ad hoc: the app runs on this Mac only.
SIGN_IDENTITY="${GL_SIGN_IDENTITY:--}"
SIGN_OPTIONS=""
if [ "$SIGN_IDENTITY" = "-" ]; then
  say "Code signature (ad hoc: runs on this Mac; not notarized)"
else
  say "Code signature ($SIGN_IDENTITY, hardened runtime)"
  SIGN_OPTIONS="--options runtime --timestamp"      # both are required for notarization
fi
# adb keeps Google's own signature. Everything else is signed here, inner parts first.
# shellcheck disable=SC2086  # SIGN_OPTIONS is a list of options on purpose
{
  codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" --identifier "$HELPER_ID" "$APP/Contents/MacOS/$HELPER"
  codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
}
codesign --verify --strict "$APP"

mkdir -p "$ROOT/dist"
rm -rf "$FINAL_APP"
mv "$APP" "$FINAL_APP"

say "Runtime tools"
if [ -x "$FINAL_APP/Contents/Resources/bin/adb" ]; then
  echo "ok       adb (in the app)"
elif command -v adb >/dev/null; then echo "ok       adb"; else echo "MISSING  adb"; fi

printf '\nBuilt: %s\n' "$FINAL_APP"
