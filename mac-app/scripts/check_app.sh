#!/bin/bash
# Checks a built "Shramko Goggles Link.app" (best: unpacked from its ZIP). Needs no goggles.
#
#   scripts/check_app.sh "dist/Shramko Goggles Link.app" 1.8.0 arm64
#
# On a CI runner (CI is set, no goggles there) it also starts the window for a few seconds and asks gl-engine for
# goggles. On any other Mac those two are left out: with goggles on the cable they would not be read-only checks.
#
# Part of Shramko Goggles Link (AGPL-3.0-or-later).
set -euo pipefail

die() { printf 'ERROR: %s\n' "$1" >&2; exit 1; }
[ $# = 3 ] || die "usage: check_app.sh <app> <version> <arm64|x86_64>"
APP="$1"; VERSION="$2"; ARCH="$3"
[ -d "$APP" ] || die "no app at $APP"
APP="$(cd "$APP" && pwd)"
RES="$APP/Contents/Resources"
[ -x "$APP/Contents/MacOS/gl-engine" ] || die "gl-engine is missing from $APP/Contents/MacOS"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
[ "$(plist CFBundleIdentifier)" = "org.shramko.goggleslink" ] || die "bundle id $(plist CFBundleIdentifier)"
[ "$(plist CFBundleName)" = "Shramko Goggles Link" ] || die "name $(plist CFBundleName)"
[ "$(plist CFBundleShortVersionString)" = "$VERSION" ] || die "version $(plist CFBundleShortVersionString)"
echo "ok  $(plist CFBundleName) $VERSION; core: $(cat "$RES/upstream/CORE_COMMIT")"

codesign --verify --deep --strict "$APP" || die "the signature of the app does not verify"
COUNT=0
MINIMUM="$(plist LSMinimumSystemVersion)"
while IFS= read -r -d '' file; do
  case "$(file -b "$file")" in
    *Mach-O*)
      codesign --verify --strict "$file" || die "signature of ${file#"$APP"/}"
      lipo -archs "$file" | grep -qw "$ARCH" || die "${file#"$APP"/} is not built for $ARCH"
      if otool -L "$file" | grep -E '^[[:space:]]+(/opt/homebrew|/usr/local|/Users)/'; then
        die "${file#"$APP"/} needs a library of the build Mac"
      fi
      needs="$(otool -l "$file" | awk '$1 == "minos" { print $2 }' | sort -V | tail -1)"
      [ "${needs%%.*}" -le "${MINIMUM%%.*}" ] 2>/dev/null || echo "note: ${file#"$APP"/} is built for macOS ${needs:-?}"
      COUNT=$((COUNT + 1)) ;;
  esac
done < <(find "$APP" -type f -print0)
[ "$COUNT" -ge 3 ] || die "only $COUNT programs and libraries found"   # the window, gl-engine and adb
echo "ok  $COUNT programs and libraries: signed, built for $ARCH, nothing from the build Mac"

(cd "$RES/upstream/goggles-mods/dist" && shasum -a 256 -c SHA256SUMS.txt >/dev/null) || die "receiver checksums"
echo "ok  receiver checksums"

backend() {
  env -i HOME="$WORK" TMPDIR="$WORK" PATH="/usr/bin:/bin:/usr/sbin:/sbin" LANG=en_US.UTF-8 \
    GL_UPSTREAM="$RES/upstream" SHRAMKO_ADB="$RES/bin/adb" "$APP/Contents/MacOS/gl-engine" "$@"
}

[ ! -e "$RES/python" ] && [ ! -e "$RES/backend" ] || die "Python is in an app that does not use it"
"$RES/bin/adb" version >/dev/null || die "the adb in the app does not run"
code=0
backend no-such-command > "$WORK/usage.txt" 2>&1 || code=$?      # refused before it looks for goggles
[ "$code" = 1 ] && grep -q '"code":"bad_options"' "$WORK/usage.txt" \
  || { cat "$WORK/usage.txt"; die "gl-engine does not answer (exit $code)"; }
echo "ok  gl-engine answers; adb comes from the app"

cmp -s "$RES/community.json" "$(dirname "$0")/../../gui/ui/community/snapshot.json" \
  || die "the list of people in the app is not this repository's"
cmp -s "$RES/analog_channel_builtin.json" "$(dirname "$0")/../../gui/analog_channel_builtin.json" \
  || die "the built-in analog channel in the app is not this repository's"
cmp -s "$RES/analog_channel_builtin.json.sig" "$(dirname "$0")/../../gui/analog_channel_builtin.json.sig" \
  || die "the built-in analog channel signature in the app is not this repository's"
echo "ok  community list and signed built-in analog channel are in the app"

if [ -n "${CI:-}" ]; then
  backend detect > "$WORK/detect.txt" 2>&1 || { cat "$WORK/detect.txt"; die "detect"; }
  grep '"event":"device"' "$WORK/detect.txt" | grep -q '"connected":false' || { cat "$WORK/detect.txt"; die "detect"; }
  echo "ok  gl-engine detect: it looked, no goggles here"

  # The window gone (quit, crash, Force Quit) = its end of gl-engine's stdin closes: it must end by itself.
  # Until then a second copy is refused. There are no goggles here, so it only waits for them.
  backend --watch-parent run --source test < <(sleep 8) > "$WORK/gone.txt" 2>&1 &
  waiting=$!
  for _ in $(seq 30); do grep -q '"state":"waiting_usb"' "$WORK/gone.txt" && break; sleep 0.2; done
  code=0
  backend run --source test > "$WORK/second.txt" 2>&1 || code=$?
  [ "$code" = 3 ] && grep -q '"code":"second_copy"' "$WORK/second.txt" \
    || { cat "$WORK/second.txt"; die "a second copy was not refused (exit $code)"; }
  for _ in $(seq 60); do kill -0 "$waiting" 2>/dev/null || break; sleep 0.5; done
  ! kill -0 "$waiting" 2>/dev/null || { cat "$WORK/gone.txt"; die "gl-engine stays when the window is gone"; }
  code=0
  wait "$waiting" || code=$?
  [ "$code" = 0 ] && grep -q '"state":"waiting_usb"' "$WORK/gone.txt" && grep -q '"state":"stopped"' "$WORK/gone.txt" \
    || { cat "$WORK/gone.txt"; die "gl-engine ended with $code when the window was gone"; }
  echo "ok  gl-engine ends by itself when the window is gone; a second copy is refused"

  "$APP/Contents/MacOS/GogglesLink" > "$WORK/window.txt" 2>&1 &
  window=$!
  sleep 8
  if kill -0 "$window" 2>/dev/null; then
    kill "$window" 2>/dev/null || true
    echo "ok  the window starts and stays"
  elif [ "$ARCH" = x86_64 ] && grep -q 'MTLLoader.*Target device architecture is nil' "$WORK/window.txt"; then
    # GitHub's Intel runners: macOS's own Metal gives up, there is no graphics card it knows. Nothing to see here.
    echo "SKIPPED  the window: no graphics device on this Intel runner"
  else
    cat "$WORK/window.txt"; die "the window ended within 8 s"
  fi
fi
