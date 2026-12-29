#!/usr/bin/env bash
# Build an amd64 .deb that installs LanLink under /opt/lan-link.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/app"
VERSION="$(awk '/^version:/{print $2}' "$APP/pubspec.yaml" | cut -d+ -f1)"
ARCH="${ARCH:-amd64}"
STAGE="$(mktemp -d)"
OUT="$ROOT/dist"
DEB="$OUT/lan-link_${VERSION}_${ARCH}.deb"

cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

need() {
  command -v "$1" >/dev/null || {
    echo "missing $1" >&2
    exit 1
  }
}

if [[ -n "${FLUTTER_ROOT:-}" ]]; then
  export PATH="$FLUTTER_ROOT/bin:$PATH"
fi
need flutter
need dpkg-deb
need python3

cd "$APP"
flutter pub get
flutter build linux --release

install -d \
  "$STAGE/DEBIAN" \
  "$STAGE/opt/lan-link/gui" \
  "$STAGE/opt/lan-link/daemon" \
  "$STAGE/opt/lan-link/systemd" \
  "$STAGE/usr/bin" \
  "$STAGE/usr/lib/systemd/user" \
  "$STAGE/usr/share/applications" \
  "$STAGE/usr/share/icons/hicolor/256x256/apps" \
  "$STAGE/usr/share/doc/lan-link"

cp -a "$APP/build/linux/x64/release/bundle/." "$STAGE/opt/lan-link/gui/"
cp -a "$ROOT/daemon/." "$STAGE/opt/lan-link/daemon/"
find "$STAGE/opt/lan-link/daemon" -name '__pycache__' -o -name '*.pyc' | xargs rm -rf
install -m 0755 "$ROOT/lan-link" "$STAGE/opt/lan-link/lan-link"
install -m 0644 "$ROOT/systemd/lan-link.service" "$STAGE/opt/lan-link/systemd/lan-link.service"
install -m 0644 "$ROOT/packaging/lan-link.service" "$STAGE/usr/lib/systemd/user/lan-link.service"
install -m 0644 "$ROOT/packaging/lan-link.desktop" "$STAGE/usr/share/applications/lan-link.desktop"
install -m 0644 "$ROOT/packaging/icons/lan-link-256.png" \
  "$STAGE/usr/share/icons/hicolor/256x256/apps/lan-link.png"
install -m 0644 "$ROOT/README.md" "$STAGE/usr/share/doc/lan-link/README.md"

cat > "$STAGE/usr/bin/lan-link" <<'EOF'
#!/bin/sh
export LANLINK_ROOT=/opt/lan-link
exec /opt/lan-link/lan-link "$@"
EOF
chmod 0755 "$STAGE/usr/bin/lan-link"

cat > "$STAGE/usr/bin/lan-link-gui" <<'EOF'
#!/bin/sh
export LANLINK_ROOT=/opt/lan-link
exec /opt/lan-link/gui/lan_link "$@"
EOF
chmod 0755 "$STAGE/usr/bin/lan-link-gui"

cat > "$STAGE/DEBIAN/control" <<EOF
Package: lan-link
Version: $VERSION
Section: net
Priority: optional
Architecture: $ARCH
Depends: python3, openssl, libgtk-3-0t64 | libgtk-3-0, libayatana-appindicator3-1
Maintainer: Nhlaluko
Description: Same-WiFi access to this Linux machine
 LanLink serves this user's home directory over TLS on the local network.
 The Android app logs in with the Linux account, browses ~, and transfers files.
EOF

cat > "$STAGE/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q /usr/share/icons/hicolor || true
fi
if command -v systemctl >/dev/null 2>&1; then
  systemctl daemon-reload || true
fi
echo "LanLink installed. File root defaults to ~."
echo "Start the desktop app with: lan-link-gui"
echo "Or enable the user daemon with: lan-link setup"
EOF
chmod 0755 "$STAGE/DEBIAN/postinst"

install -d "$OUT"
dpkg-deb --root-owner-group --build "$STAGE" "$DEB"
echo "$DEB"
