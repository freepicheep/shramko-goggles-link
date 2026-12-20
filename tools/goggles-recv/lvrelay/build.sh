#!/bin/bash
# Build the goggles-side LiveView relay (lvrelay.c beside this file) with the Android NDK clang (Windows or macOS).
# Part of Shramko Goggles Link (AGPL-3.0-or-later).
#
# Output: dist/ggl_lvrelay (git ignores dist/; nothing binary is committed, gate G6). The program checks the file
# against RELAY_SHA256 in gui/recv/source.py before it copies it to the goggles, and the installer build
# (packaging/ShramkoGogglesLink-Setup.spec) stops unless dist/ggl_lvrelay has that SHA-256. This script prints the
# SHA-256 and says whether it is the pinned one. A changed lvrelay.c gives a new SHA-256: the pin in
# gui/recv/source.py changes in the same commit, after review.
#
# Dynamic on purpose: -static builds run on the goggles fail with "executable's TLS segment is underaligned".
#   NDKBIN = the NDK's llvm bin folder (default: C:/dev/_tools/android-ndk-r26d, the NDK the pin is known for)
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
NDKBIN="${NDKBIN:-/c/dev/_tools/android-ndk-r26d/toolchains/llvm/prebuilt/windows-x86_64/bin}"
CLANG="$NDKBIN/aarch64-linux-android24-clang.cmd"
[ -x "$CLANG" ] || [ -f "$CLANG" ] || CLANG="$NDKBIN/aarch64-linux-android24-clang"
[ -f "$CLANG" ] || { echo "build: no aarch64-linux-android24-clang in $NDKBIN (Android NDK r26d)" >&2; exit 1; }
OUT="${OUT:-$HERE/dist}"
mkdir -p "$OUT"
# Relative paths only: nothing of this PC's folders goes into the file.
# -fno-ident: without it the Windows clang adds its own version string to .comment next to the crt objects' one
# (macOS clang merges them), so the Windows and Mac builds differed while the machine code was identical
# (measured 18.12.2026, NDK r26d, llvm-objdump -d equal). With it every host gives the same bytes.
(cd "$HERE" && "$CLANG" -O2 -s -fno-ident -Wall -Wextra -o "$OUT/ggl_lvrelay" lvrelay.c)
# sha256sum on Windows (Git Bash) and Linux; macOS may have only shasum.
sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi; }
GOT="$(sha256 "$OUT/ggl_lvrelay" | cut -d' ' -f1)"
PIN="$(sed -n "s/^RELAY_SHA256 = '\([0-9a-f]\{64\}\)'.*/\1/p" "$ROOT/gui/recv/source.py")"
echo "ggl_lvrelay sha256 $GOT"
if [ "$GOT" = "$PIN" ]; then
  echo "matches RELAY_SHA256 in gui/recv/source.py"
else
  echo "differs from RELAY_SHA256 in gui/recv/source.py ($PIN): the program will refuse this file" >&2
  exit 3
fi
