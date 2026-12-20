#!/bin/bash
# Builds Linux release artifacts: .deb package (with udev rules) and portable .tar.gz + SHA-256 checksums.
# Part of Shramko Goggles Link (AGPL-3.0-or-later).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT_DIR="${1:-$ROOT/release-out}"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
ARCH="$(uname -m)"
DEB_ARCH="amd64"
case "$ARCH" in
  aarch64|arm64) DEB_ARCH="arm64" ;;
  x86_64) DEB_ARCH="amd64" ;;
esac

mkdir -p "$OUT_DIR"

echo "== Building linux-app goggles-link (release, $ARCH)"
swift build --package-path "$ROOT/linux-app" -c release
BIN_PATH="$(swift build --package-path "$ROOT/linux-app" -c release --show-bin-path)/goggles-link"
[ -x "$BIN_PATH" ] || { echo "ERROR: $BIN_PATH not found" >&2; exit 1; }

# 1. Portable tar.gz
TAR_STAGE="$(mktemp -d)"
trap 'rm -rf "$TAR_STAGE"' EXIT
PKG_DIR="$TAR_STAGE/shramko-goggles-link-${VERSION}-linux-${ARCH}"
mkdir -p "$PKG_DIR/goggles-mods"
cp "$BIN_PATH" "$PKG_DIR/goggles-link"
cp -R "$ROOT/assets" "$PKG_DIR/assets"
cp -R "$ROOT/goggles-mods/dist" "$PKG_DIR/goggles-mods/dist"
cp "$ROOT/linux-app/70-dji-goggles.rules" "$PKG_DIR/"
cp "$ROOT/VERSION" "$ROOT/LICENSE" "$ROOT/NOTICE" "$PKG_DIR/"

TAR_NAME="ShramkoGogglesLink-${VERSION}-Linux-${ARCH}.tar.gz"
tar -czf "$OUT_DIR/$TAR_NAME" -C "$TAR_STAGE" "$(basename "$PKG_DIR")"
ARTIFACTS=("$TAR_NAME")

# 2. Debian .deb package (when dpkg-deb is available)
if command -v dpkg-deb >/dev/null 2>&1; then
  DEB_ROOT="$TAR_STAGE/deb"
  mkdir -p "$DEB_ROOT/DEBIAN" \
           "$DEB_ROOT/usr/bin" \
           "$DEB_ROOT/usr/share/shramko-goggles-link/goggles-mods" \
           "$DEB_ROOT/lib/udev/rules.d"

  cp "$BIN_PATH" "$DEB_ROOT/usr/bin/goggles-link"
  chmod 0755 "$DEB_ROOT/usr/bin/goggles-link"
  cp -R "$ROOT/assets" "$DEB_ROOT/usr/share/shramko-goggles-link/assets"
  cp -R "$ROOT/goggles-mods/dist" "$DEB_ROOT/usr/share/shramko-goggles-link/goggles-mods/dist"
  cp "$ROOT/VERSION" "$ROOT/LICENSE" "$ROOT/NOTICE" "$DEB_ROOT/usr/share/shramko-goggles-link/"
  cp "$ROOT/linux-app/70-dji-goggles.rules" "$DEB_ROOT/lib/udev/rules.d/70-dji-goggles.rules"

  cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: shramko-goggles-link
Version: ${VERSION}
Section: video
Priority: optional
Architecture: ${DEB_ARCH}
Depends: libusb-1.0-0, ffmpeg, adb
Recommends: gstreamer1.0-tools, gstreamer1.0-pipewire
Maintainer: Andrii Shramko <https://github.com/AndriiShramko/shramko-goggles-link>
Description: Stream your PC screen or FPV simulator into DJI Goggles over USB
 Native Swift CLI supporting DJI Goggles 3, DJI Goggles Integra, DJI Goggles 2,
 local-network phone streaming, Analog FPV, and read-only N3 diagnostics.
EOF

  cat > "$DEB_ROOT/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if command -v udevadm >/dev/null 2>&1; then
  udevadm control --reload-rules || true
  udevadm trigger || true
fi
EOF
  chmod 0755 "$DEB_ROOT/DEBIAN/postinst"

  DEB_NAME="shramko-goggles-link_${VERSION}_${DEB_ARCH}.deb"
  dpkg-deb --build --root-owner-group "$DEB_ROOT" "$OUT_DIR/$DEB_NAME"
  ARTIFACTS+=("$DEB_NAME")
fi

(cd "$OUT_DIR" && sha256sum "${ARTIFACTS[@]}" > "SHA256SUMS-Linux-${ARCH}.txt")
echo "== Linux release complete: ${ARTIFACTS[*]}"
