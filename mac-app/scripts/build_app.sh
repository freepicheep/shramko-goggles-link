#!/bin/bash
# Builds "Shramko Goggles Link.app" into dist/, with the core of this repository (orchestrator/, eyepiece-pc/,
# goggles-mods/dist) and its version.
#
#   scripts/build_app.sh              build, with gl-engine (swift-core/) as the app's helper; downloads nothing
#   scripts/build_app.sh --no-tests   the tests ran already (CI runs them as steps of their own)
#   scripts/build_app.sh --python-engine  with the Python helper (backend/), pyusb, ffmpeg and libusb in place of
#                                     gl-engine; fetches Python and pyusb if they are not there yet
#   scripts/build_app.sh --python-engine --offline   without any download (both must already be in build/)
#
# Needs: Xcode or the Command Line Tools (swift), and adb in Homebrew, which is copied into the app
# (brew install --cask android-platform-tools).
# SHRAMKO_MAC_DEPS names a folder with the tools to put into the app instead: adb, and for the Python helper also
# ffmpeg, libusb-1.0.dylib and libusb-COPYING.txt. These are the pinned downloads of packaging/macos (fetch_deps.py,
# deps.lock), as .github/workflows/macos.yml uses them.
# Python helper only: Python comes from python-build-standalone, is checked against a pinned SHA-256 and goes into
# the app; libusb is copied from Homebrew (brew install libusb), and ffmpeg is built from source by
# scripts/build_ffmpeg.sh (takes a few minutes the first time).
# With all of them inside, the app needs nothing installed on the Mac it runs on.
#
# Part of Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$ROOT/.." && pwd)"           # this repository: the core the app runs
APP_NAME="Shramko Goggles Link"
BUNDLE_ID="org.shramko.goggleslink"
VERSION="$(sed -n "s/^__version__ = '\([0-9.]*\)'$/\1/p" "$CORE/shramko_goggles_link.py")"
COMMIT="${SHRAMKO_COMMIT:-$(git -C "$CORE" rev-parse --short=7 HEAD 2>/dev/null || echo local)}"
PYUSB_VERSION="1.2.1"          # the version this repository's CI tests against
PYUSB_SHA256="2b4c7cb86dbadf044dfb9d3a4ff69fd217013dbe78a792177a3feb172449ea36"
PYTHON_VERSION="3.13.18"
PYTHON_RELEASE="20261201"      # release tag of github.com/astral-sh/python-build-standalone
FINAL_APP="$ROOT/dist/$APP_NAME.app"
APP="$ROOT/build/stage/$APP_NAME.app"     # assembled here; moved to dist/ only after every check passed
RES="$APP/Contents/Resources"
PYDEPS="$ROOT/build/pydeps"
OFFLINE=0
TESTS=1
ENGINE=swift

say() { printf '\n== %s\n' "$1"; }
die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }

for option in "$@"; do
  case "$option" in
    --offline) OFFLINE=1 ;;
    --no-tests) TESTS=0 ;;
    --python-engine) ENGINE=python ;;
    *) die "unknown option: $option" ;;
  esac
done
[ -n "$VERSION" ] || die "no __version__ in $CORE/shramko_goggles_link.py"
DEPS="${SHRAMKO_MAC_DEPS:-}"
if [ -n "$DEPS" ]; then
  DEPS="$(cd "$DEPS" && pwd)" || die "SHRAMKO_MAC_DEPS is not a folder"
  NEEDED=(adb)
  [ "$ENGINE" = swift ] || NEEDED+=(ffmpeg libusb-1.0.dylib libusb-COPYING.txt)
  for file in "${NEEDED[@]}"; do
    [ -f "$DEPS/$file" ] || die "$file is not in SHRAMKO_MAC_DEPS ($DEPS)"
  done
fi

case "$(uname -m)" in
  arm64)  PYTHON_ARCH="aarch64"
          PYTHON_SHA256="268742d897c489ab565f7d6d00079ddf27cf5960abae4901dfb9abe51a774474" ;;
  x86_64) PYTHON_ARCH="x86_64"
          PYTHON_SHA256="da5273ffab2c8ea9dcade58c3f9fbf9df8cc43c7838b7d1e65b0a00b8c2e4e06" ;;
  *) die "unknown processor: $(uname -m)" ;;
esac
PYTHON_FILE="cpython-$PYTHON_VERSION+$PYTHON_RELEASE-$PYTHON_ARCH-apple-darwin-install_only_stripped.tar.gz"
PYTHON_URL="https://github.com/astral-sh/python-build-standalone/releases/download/$PYTHON_RELEASE/${PYTHON_FILE/+/%2B}"
PYRUNTIME="$ROOT/build/pyruntime/$PYTHON_VERSION-$PYTHON_ARCH"    # the unpacked archive: $PYRUNTIME/python
PYTHON="$PYRUNTIME/python/bin/python3"
export PYTHONDONTWRITEBYTECODE=1      # keep the unpacked Python as it came

if [ "$ENGINE" = python ]; then
say "Python $PYTHON_VERSION ($PYTHON_ARCH), bundled into the app"
if [ ! -x "$PYTHON" ]; then
  [ "$OFFLINE" = 0 ] || die "Python is not in build/pyruntime and --offline was given"
  DOWNLOAD="$ROOT/build/download"
  mkdir -p "$DOWNLOAD"
  curl --fail --location --silent --show-error --output "$DOWNLOAD/$PYTHON_FILE" "$PYTHON_URL" \
    || die "could not download $PYTHON_URL"
  echo "$PYTHON_SHA256  $DOWNLOAD/$PYTHON_FILE" | shasum -a 256 -c - >/dev/null \
    || die "$PYTHON_FILE does not match the pinned SHA-256; not unpacking it"
  rm -rf "$PYRUNTIME"
  mkdir -p "$PYRUNTIME"
  tar -xzf "$DOWNLOAD/$PYTHON_FILE" -C "$PYRUNTIME"
fi
[ "$("$PYTHON" -I -c 'import platform; print(platform.python_version())')" = "$PYTHON_VERSION" ] \
  || die "the Python in build/pyruntime does not run or is not $PYTHON_VERSION"
fi

say "Receiver files: checksums"
(cd "$CORE/goggles-mods/dist" && shasum -a 256 -c SHA256SUMS.txt) \
  || die "a receiver file does not match SHA256SUMS.txt; not building"

say "Localization: German translation is complete"
"$ROOT/scripts/check_localization.sh"

if [ "$TESTS" = 1 ]; then
  say "Tests"
  if [ "$ENGINE" = python ]; then (cd "$ROOT/backend/tests" && "$PYTHON" -m unittest -q)
  else (cd "$CORE/swift-core" && swift test 2>&1 | tail -1); fi
  (cd "$ROOT/app" && swift test 2>&1 | tail -1)
fi

if [ "$ENGINE" = python ]; then
say "ffmpeg (bundled into the app)"
if [ -n "$DEPS" ]; then echo "pinned build from SHRAMKO_MAC_DEPS"
elif [ "$OFFLINE" = 1 ]; then "$ROOT/scripts/build_ffmpeg.sh" --offline; else "$ROOT/scripts/build_ffmpeg.sh"; fi

say "pyusb $PYUSB_VERSION"
if [ ! -f "$PYDEPS/usb/core.py" ]; then
  [ "$OFFLINE" = 0 ] || die "pyusb is not in build/pydeps and --offline was given"
  mkdir -p "$PYDEPS"
  echo "pyusb==$PYUSB_VERSION --hash=sha256:$PYUSB_SHA256" > "$ROOT/build/pyusb.txt"
  "$PYTHON" -m pip install --quiet --disable-pip-version-check --no-deps --no-compile --only-binary :all: \
    --require-hashes --target "$PYDEPS" -r "$ROOT/build/pyusb.txt"
fi
[ -f "$PYDEPS/usb/core.py" ] || die "pyusb was not installed into build/pydeps"
fi

say "Swift build (release)"
# The compiler writes source paths into the programs (for #file and the debugger). Mapped to ".",
# the build Mac's folders and account name stay out of what is published.
SWIFT_FLAGS=(-c release -Xswiftc -file-prefix-map -Xswiftc "$ROOT=."
             -Xswiftc -file-prefix-map -Xswiftc "$CORE/swift-core=swift-core")
(cd "$ROOT/app" && swift build "${SWIFT_FLAGS[@]}" 2>&1 | tail -1)
BINARY="$(cd "$ROOT/app" && swift build "${SWIFT_FLAGS[@]}" --show-bin-path)/GogglesLink"
# The app's helper: screen capture for the Python backend (backend/gl_capture.py), or the whole engine.
if [ "$ENGINE" = python ]; then HELPER=gl-capture; HELPER_ID="$BUNDLE_ID.capture"
else HELPER=gl-engine; HELPER_ID="$BUNDLE_ID.engine"; fi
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
if [ "$ENGINE" = python ]; then
  mkdir -p "$RES/backend"
  cp "$ROOT"/backend/*.py "$RES/backend/"
  for part in orchestrator eyepiece-pc; do
    rsync -a --exclude '__pycache__' "$CORE/$part" "$RES/upstream/"
  done
fi
rsync -a "$CORE/goggles-mods/dist" "$RES/upstream/goggles-mods/"
cp "$CORE"/{LICENSE,NOTICE,THIRD_PARTY.md} "$RES/upstream/"
printf 'Shramko Goggles Link %s, commit %s of https://github.com/AndriiShramko/shramko-goggles-link\n' \
  "$VERSION" "$COMMIT" > "$RES/upstream/CORE_COMMIT"
cp "$CORE"/packaging/licenses/goggles-bridge-LICENSE.GPLv3.txt "$RES/licenses/"
cp "$ROOT/NOTICE" "$RES/NOTICE"
if [ "$ENGINE" = python ]; then
rsync -a --exclude '__pycache__' --exclude '*.dist-info' "$PYDEPS" "$RES/"
# Python without what the backend never uses: tests, Tk, pip, headers.
rsync -a --exclude '__pycache__' \
  --exclude '/include' --exclude '/share' --exclude '/lib/pkgconfig' \
  --exclude '/lib/tcl*' --exclude '/lib/tk*' --exclude '/lib/libtcl*' --exclude '/lib/libtk*' \
  --exclude '/lib/itcl*' --exclude '/lib/thread*' \
  --exclude '/lib/python*/test' --exclude '/lib/python*/idlelib' --exclude '/lib/python*/tkinter' \
  --exclude '/lib/python*/turtledemo' --exclude '/lib/python*/ensurepip' --exclude '/lib/python*/config-*' \
  --exclude '/lib/python*/site-packages/*' \
  --exclude '/bin/pip*' --exclude '/bin/idle*' --exclude '/bin/pydoc*' --exclude '/bin/*-config' \
  "$PYRUNTIME/python/" "$RES/python/"
[ -x "$RES/python/bin/python3" ] || die "Python was not copied into the bundle"
fi

if [ -n "$DEPS" ]; then
  # The tools of this repository's macOS package. adb keeps Google's signature; the rest is signed below.
  mkdir -p "$RES/lib" "$RES/bin"
  cp "$DEPS/adb" "$RES/bin/"
  cp "$CORE/packaging/licenses/PLATFORM-TOOLS-NOTICE.txt" "$RES/licenses/"
  if [ "$ENGINE" = python ]; then
    cp "$DEPS/ffmpeg" "$RES/bin/"
    cp "$DEPS/libusb-1.0.dylib" "$RES/lib/"
    chmod u+w "$RES/lib/libusb-1.0.dylib"
    install_name_tool -id "@rpath/libusb-1.0.dylib" "$RES/lib/libusb-1.0.dylib" 2>/dev/null
    cp "$DEPS/libusb-COPYING.txt" "$CORE"/packaging/licenses/ffmpeg-* "$RES/licenses/"
  fi
else
# libusb (LGPL-2.1-or-later): a copy of Homebrew's, with its licence. It only links system libraries.
# Without Homebrew's libusb on the build Mac the app looks for it in Homebrew at run time.
if [ "$ENGINE" = python ]; then
LIBUSB=""
for prefix in /opt/homebrew /usr/local; do
  [ -z "$LIBUSB" ] && [ -f "$prefix/lib/libusb-1.0.dylib" ] && LIBUSB="$(realpath "$prefix/lib/libusb-1.0.dylib")"
done
if [ -n "$LIBUSB" ]; then
  LIBUSB_HOME="$(dirname "$(dirname "$LIBUSB")")"            # .../Cellar/libusb/<version>
  [ -f "$LIBUSB_HOME/COPYING" ] || die "libusb's licence text is not next to it: $LIBUSB_HOME/COPYING"
  mkdir -p "$RES/lib" "$RES/licenses"
  cp "$LIBUSB" "$RES/lib/libusb-1.0.dylib"
  chmod u+w "$RES/lib/libusb-1.0.dylib"
  install_name_tool -id "@rpath/libusb-1.0.dylib" "$RES/lib/libusb-1.0.dylib" 2>/dev/null
  cp "$LIBUSB_HOME/COPYING" "$RES/licenses/libusb-COPYING.txt"
  printf 'libusb %s, unmodified, from Homebrew. Source: https://github.com/libusb/libusb/releases\n' \
    "$(basename "$LIBUSB_HOME")" > "$RES/licenses/libusb-SOURCE.txt"
fi
fi

# adb: Google's own build from Android SDK Platform-Tools (Homebrew cask android-platform-tools),
# unmodified and with Google's signature, next to the notices Google ships with it. adb's source is
# Apache-2.0 (Android Open Source Project). Without it on the build Mac the app looks in Homebrew.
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

# ffmpeg: built from source by scripts/build_ffmpeg.sh (GPL-2.0-or-later, with x264).
if [ "$ENGINE" = python ]; then
FFMPEG_PREFIX="$("$ROOT/scripts/build_ffmpeg.sh" --path)"
FFMPEG_BUILT="$FFMPEG_PREFIX/ffmpeg"
[ -x "$FFMPEG_BUILT" ] || die "ffmpeg was not built"
mkdir -p "$RES/bin" "$RES/licenses"
cp "$FFMPEG_BUILT" "$RES/bin/ffmpeg"
cp "$FFMPEG_PREFIX/ffmpeg-COPYING.GPLv2.txt" "$FFMPEG_PREFIX/x264-COPYING.txt" "$RES/licenses/"
printf 'ffmpeg and x264, built from unmodified source by scripts/build_ffmpeg.sh of this project;\nthe versions, download addresses and build options are in that script.\n%s\n' \
  "$("$FFMPEG_BUILT" -hide_banner -version | sed -n 1p)" > "$RES/licenses/ffmpeg-SOURCE.txt"
fi
fi       # SHRAMKO_MAC_DEPS or the build Mac's own tools
cp "$ROOT/app/Resources/AppIcon.icns" "$RES/AppIcon.icns"     # drawn by scripts/make_icon.swift
cp "$CORE/gui/ui/community/snapshot.json" "$RES/community.json"     # the people; the window shows them
cp "$CORE/gui/analog_channel_builtin.json" "$CORE/gui/analog_channel_builtin.json.sig" "$RES/"     # signed built-in analog channel floor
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
# On a CI runner the home folder is nobody's and other builds (Python's) name the same one.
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
  [ "$ENGINE" != python ] || find "$RES/python" -type f \( -name '*.dylib' -o -name '*.so' -o -path '*/bin/python3*' \) \
    -exec codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" {} +
  [ ! -f "$RES/lib/libusb-1.0.dylib" ] \
    || codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" "$RES/lib/libusb-1.0.dylib"
  [ "$ENGINE" != python ] \
    || codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID.ffmpeg" "$RES/bin/ffmpeg"
  codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" --identifier "$HELPER_ID" "$APP/Contents/MacOS/$HELPER"
  codesign --force $SIGN_OPTIONS --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
}
codesign --verify --strict "$APP"

mkdir -p "$ROOT/dist"
rm -rf "$FINAL_APP"
mv "$APP" "$FINAL_APP"

say "Runtime tools"
[ "$ENGINE" != python ] || echo "ok       ffmpeg (in the app)"
if [ -x "$FINAL_APP/Contents/Resources/bin/adb" ]; then
  echo "ok       adb (in the app)"
elif command -v adb >/dev/null; then echo "ok       adb"; else echo "MISSING  adb"; fi
if [ "$ENGINE" != python ]; then :
elif [ -f "$FINAL_APP/Contents/Resources/lib/libusb-1.0.dylib" ]; then
  echo "ok       libusb (in the app)"
else
  echo "MISSING  libusb"
fi

printf '\nBuilt: %s\n' "$FINAL_APP"
