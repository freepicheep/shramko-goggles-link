#!/bin/bash
# Rebuild goggles-mods/dist-n3-video0/n3_video0_rx from the sources next to it (src/) and check that
# the result is byte for byte the committed file.
#
# Sources: src/n3_video0_rx.c and src/v0_link.h are nitinbngowda/OpenN3Display device/video0-rx/
#          at commit 38f6c0dcd09d975707f760bfec55e35827adbafa (tag v0.4.2), unmodified,
#          GPL-3.0-or-later (LICENSE next to this script). Their SHA-256 are checked below.
# Toolchain: the official Android NDK r26b (Pkg.Revision 26.1.10909125) for Windows,
#          https://dl.google.com/android/repository/android-ndk-r26b-windows.zip
#          size 661624075, SHA-1 17453c61a59e848cffb8634f2c7b322417f1732e (Google's repository2-3.xml),
#          SHA-256 a478d43d4a45d0d345cda6be50d79642b92fb175868d9dc0dfc86181d80f691e.
#          Only r26b gives these bytes: the binary carries r26b's clang id (Android 10552028, clang
#          17.0.2) in .comment and the NDK note "r26b 10909125". NDK r26d builds other bytes.
# Command: the compiler line of upstream device/video0-rx/build.sh, without its manifest rewrite.
#
#   NDKBIN   = the r26b toolchain bin folder (default below)
#   OUT      = output folder (default: a temporary folder, removed afterwards; the committed
#              file is never overwritten)
#   UPSTREAM = optional OpenN3Display checkout (scripts/fetch_upstreams.ps1 puts one in _upstream/):
#              src/ is first compared with its device/video0-rx/ files at the pinned commit
# Part of Shramko Goggles Link (AGPL-3.0-or-later); the sources it builds are GPL-3.0-or-later.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PIN=38f6c0dcd09d975707f760bfec55e35827adbafa
EXPECT=ae4ce5954c2e276a8f70bfc94bfac1fafdebd27c56ab4fa68e697ab7f94949eb
NDKBIN="${NDKBIN:-/c/dev/_tools/android-ndk-r26b/toolchains/llvm/prebuilt/windows-x86_64/bin}"
CLANG="$NDKBIN/aarch64-linux-android28-clang.cmd"
[ -e "$CLANG" ] || CLANG="$NDKBIN/aarch64-linux-android28-clang"

echo "== sources (OpenN3Display $PIN, device/video0-rx/) =="
(cd "$HERE/src" && sha256sum -c <<'SUMS'
2f4239a658b9ec0b80b73e50c07d2268dc557a4804f02c2ef1adece385a4cdae  n3_video0_rx.c
19df41528e2734ecf4c29d21c9d15f6aa37022556f0f10e565a80783ae9ce67c  v0_link.h
SUMS
)
if [ -n "${UPSTREAM:-}" ]; then
  for f in n3_video0_rx.c v0_link.h; do
    git -C "$UPSTREAM" show "$PIN:device/video0-rx/$f" | cmp - "$HERE/src/$f"
  done
  echo "src/ equals $UPSTREAM at $PIN"
fi

echo "== toolchain =="
"$CLANG" --version | head -1

if [ -z "${OUT:-}" ]; then
  OUT="$(mktemp -d)"
  trap 'rm -rf "$OUT"' EXIT
fi
mkdir -p "$OUT"

echo "== n3_video0_rx =="
cd "$HERE/src"
"$CLANG" -O2 -Wall -Wextra -fPIE -pie -Wl,--export-dynamic n3_video0_rx.c -o "$OUT/n3_video0_rx" -ldl

GOT="$(sha256sum "$OUT/n3_video0_rx" | awk '{print $1}')"
echo "built     $GOT"
echo "committed $(sha256sum "$HERE/n3_video0_rx" | awk '{print $1}')"
if [ "$GOT" = "$EXPECT" ] && cmp -s "$OUT/n3_video0_rx" "$HERE/n3_video0_rx"; then
  echo "IDENTICAL: the committed n3_video0_rx is this build, byte for byte"
else
  echo "DIFFERENT: expected $EXPECT (NDK r26b); see README.md" >&2
  exit 1
fi
