#!/bin/sh
# Build Konsole 24.08.3 against the host Qt 6.8 / KF6 6.9 prefix and install it
# into $KF6_PREFIX. X11/Wayland integrations and DBus are disabled: this port
# targets the XinM QPA software surface, which has neither.
#
# Usage: ./scripts/build-konsole.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_DIR=${BUILD_DIR:-/tmp/konsole-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

SRC="$ROOT/third_party/konsole"

# Same non-fatal feature_summary treatment used for the frameworks.
patch="$ROOT/patches/konsole-feature-summary.patch"
if [ ! -f "$patch" ]; then
  : > "$patch"
  cp "$SRC/CMakeLists.txt" /tmp/.konsole-cmake-orig
  perl -0pi -e 's/feature_summary\((WHAT [^)]*?)\s*FATAL_ON_MISSING_REQUIRED_PACKAGES\s*\)/feature_summary($1)/g; s/ecm_feature_summary\((WHAT [^)]*?)\s*FATAL_ON_MISSING_REQUIRED_PACKAGES\s*\)/ecm_feature_summary($1)/g' "$SRC/CMakeLists.txt"
  diff -u --label a/CMakeLists.txt --label b/CMakeLists.txt /tmp/.konsole-cmake-orig "$SRC/CMakeLists.txt" >> "$patch" || true
fi

"$CMAKE" -S "$SRC" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
  -DBUILD_TESTING=OFF -DBUILD_QCH=OFF \
  -DWITH_X11=OFF -DUSE_DBUS=OFF \
  -DENABLE_PLUGIN_SSHMANAGER=ON -DENABLE_PLUGIN_QUICKCOMMANDS=ON

"$CMAKE" --build "$BUILD_DIR" --target konsole -j"${JOBS:-8}"

# Install the runtime bits. Konsole is branded `xmterm` in this tree
# (OUTPUT_NAME in src/CMakeLists.txt), so the desktop entry's Exec= matches
# the installed binary name. Icons go into hicolor; the theme cache step is
# what keeps KIconLoader from walking the whole fallback tree on hpvs_fs.
install -Dm755 "$BUILD_DIR/bin/xmterm" "$KF6_PREFIX/bin/xmterm"
# The binary links two build-tree libraries. Installing just the executable
# leaves a RUNPATH into /tmp, which disappears across boots; put the libraries
# into the prefix so $KF6_PREFIX/lib (already first in LD_LIBRARY_PATH) is
# enough to launch the terminal.
for lib in libkonsoleapp libkonsoleprivate; do
    install -Dm644 "$BUILD_DIR/bin/$lib.so.24.08.3" "$KF6_PREFIX/lib/x86_64-linux-gnu/$lib.so.24.08.3"
    ln -sf "$lib.so.24.08.3" "$KF6_PREFIX/lib/x86_64-linux-gnu/$lib.so"
done
install -Dm644 "$SRC/desktop/org.kde.konsole.desktop" "$KF6_PREFIX/share/applications/org.kde.konsole.desktop"
for size in 16 22 32 48 64 128; do
    src_icon="$SRC/data/icons/${size}-apps-utilities-terminal.png"
    [ -f "$src_icon" ] || continue
    install -Dm644 "$src_icon" "$KF6_PREFIX/share/icons/hicolor/${size}x${size}/apps/utilities-terminal.png"
done
if [ ! -f "$KF6_PREFIX/share/icons/hicolor/index.theme" ] && [ -f /usr/share/icons/hicolor/index.theme ]; then
    install -Dm644 /usr/share/icons/hicolor/index.theme "$KF6_PREFIX/share/icons/hicolor/index.theme"
fi
"$ROOT/scripts/refresh-icon-cache.sh"
echo "konsole binary: $KF6_PREFIX/bin/xmterm"
