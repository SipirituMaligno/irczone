#!/usr/bin/env bash
# Builds the Linux packages from the Flutter release build:
#   dist/irczone-<ver>-linux-<arch>.tar.gz
#   dist/irczone_<ver>_<debarch>.deb
#   dist/IRCzone-<ver>-<arch>.AppImage   (skipped if appimagetool can't be fetched)
# Run from the project root after:  flutter build linux --release
set -euo pipefail

VERSION="$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')"
case "$(uname -m)" in
  x86_64)  ARCH=x64;   DEBARCH=amd64; AIARCH=x86_64 ;;
  aarch64) ARCH=arm64; DEBARCH=arm64; AIARCH=aarch64 ;;
  *) echo "Unsupported CPU: $(uname -m)"; exit 1 ;;
esac
BUNDLE="build/linux/$ARCH/release/bundle"
[ -x "$BUNDLE/irczone" ] || { echo "Build first: flutter build linux --release"; exit 1; }
PKG="linux_packaging"
OUT="dist"
rm -rf "$OUT" && mkdir -p "$OUT"

# Libraries some distros don't install by default: ship them inside the
# tarball and AppImage so the app starts anywhere.
copy_extra_libs() {
  local dest="$1"
  mkdir -p "$dest"
  for lib in libjsoncpp libayatana-appindicator3 libayatana-indicator3 libayatana-ido3 libdbusmenu-glib libdbusmenu-gtk3; do
    for f in $(ldconfig -p | awk -v l="$lib" '$1 ~ "^"l {print $NF}' | sort -u); do
      cp -L "$f" "$dest/" 2>/dev/null || true
    done
  done
}

echo "== tar.gz"
T="$OUT/irczone-$VERSION"
mkdir -p "$T"
cp -r "$BUNDLE"/. "$T/"
copy_extra_libs "$T/lib"
cp "$PKG/org.irczone.irczone.desktop" "$T/"
cp "$PKG/icons/256.png" "$T/org.irczone.irczone.png"
tar -C "$OUT" -czf "$OUT/irczone-$VERSION-linux-$ARCH.tar.gz" "irczone-$VERSION"

echo "== .deb"
D="$OUT/deb"
mkdir -p "$D/DEBIAN" "$D/usr/lib/irczone" "$D/usr/bin" \
  "$D/usr/share/applications" "$D/usr/share/metainfo"
cp -r "$BUNDLE"/. "$D/usr/lib/irczone/"
ln -s ../lib/irczone/irczone "$D/usr/bin/irczone"
cp "$PKG/org.irczone.irczone.desktop" "$D/usr/share/applications/"
cp "$PKG/org.irczone.irczone.metainfo.xml" "$D/usr/share/metainfo/"
for s in 16 32 48 64 128 256 512; do
  mkdir -p "$D/usr/share/icons/hicolor/${s}x${s}/apps"
  cp "$PKG/icons/$s.png" "$D/usr/share/icons/hicolor/${s}x${s}/apps/org.irczone.irczone.png"
done
SIZE_KB=$(du -sk "$D/usr" | cut -f1)
cat > "$D/DEBIAN/control" <<EOF
Package: irczone
Version: $VERSION
Section: net
Priority: optional
Architecture: $DEBARCH
Installed-Size: $SIZE_KB
Depends: libgtk-3-0 | libgtk-3-0t64, libayatana-appindicator3-1, libsecret-1-0, libjsoncpp25 | libjsoncpp26 | libjsoncpp-dev
Maintainer: IRCzone.org <admin@irczone.org>
Homepage: https://irczone.org
Description: IRCzone - complete IRC client for Linux
 Fast, good-looking IRC client, free for every network. Several networks at
 once, saved logs with search, notifications, tray icon, themes, SASL, ZNC,
 aliases, ignore list and DCC file transfers.
EOF
chmod -R u+rwX,go+rX "$D"
dpkg-deb --root-owner-group --build "$D" "$OUT/irczone_${VERSION}_${DEBARCH}.deb"
rm -rf "$D"

echo "== AppImage"
A="$OUT/IRCzone.AppDir"
mkdir -p "$A/usr/bin"
cp -r "$BUNDLE"/. "$A/usr/bin/"
copy_extra_libs "$A/usr/bin/lib"
cp "$PKG/org.irczone.irczone.desktop" "$A/"
cp "$PKG/icons/256.png" "$A/org.irczone.irczone.png"
mkdir -p "$A/usr/share/metainfo"
cp "$PKG/org.irczone.irczone.metainfo.xml" "$A/usr/share/metainfo/org.irczone.irczone.appdata.xml"
cat > "$A/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export LD_LIBRARY_PATH="$HERE/usr/bin/lib:${LD_LIBRARY_PATH:-}"
exec "$HERE/usr/bin/irczone" "$@"
EOF
chmod +x "$A/AppRun"
TOOL="$OUT/appimagetool"
if curl -fsSL -o "$TOOL" "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$AIARCH.AppImage"; then
  chmod +x "$TOOL"
  ARCH="$AIARCH" APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" --no-appstream "$A" "$OUT/IRCzone-$VERSION-$AIARCH.AppImage"
  rm -f "$TOOL"
else
  echo "Could not download appimagetool; skipping the AppImage."
fi
rm -rf "$A" "$T"

echo
echo "Packages in $OUT/:"
ls -lh "$OUT"
