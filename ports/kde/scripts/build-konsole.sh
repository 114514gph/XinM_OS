#!/bin/sh
# Build Konsole 24.08.3 against the host Qt 6.8 / KF6 6.9 prefix and install it
# into $KF6_PREFIX. X11/Wayland integrations and DBus are disabled: this port
# targets the XinM QPA software surface, which has neither.
#
# Four targets are built and installed:
#   konsole                     -> bin/xmterm, libkonsoleapp/libkonsoleprivate
#   konsolepart                 -> lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so
#   konsole_quickcommandsplugin -> lib/x86_64-linux-gnu/plugins/konsoleplugins/
#   konsole_sshmanagerplugin    -> lib/x86_64-linux-gnu/plugins/konsoleplugins/
#
# Usage: ./scripts/build-konsole.sh
#   BUILD_DIR  build tree (default /tmp/konsole-build - /tmp is a local overlay
#              disk; the workspace is FUSE, where a full ninja run takes over
#              100 minutes instead of ~90 seconds)
#   SRC        Konsole source checkout (default $ROOT/third_party/konsole; point
#              it at a local-disk copy, e.g. /tmp/konsole-src, for the same
#              reason)
#   QT_PREFIX / KF6_PREFIX   prefixes to build against / install into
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

SRC=${SRC:-$ROOT/third_party/konsole}

# XinM branding plus the non-fatal feature_summary treatment: the executable
# is installed as `xmterm` (OUTPUT_NAME in src/CMakeLists.txt), its desktop
# entry (Exec/TryExec/Name/StartupWMClass) and KAboutData identity follow,
# the KPart component is named `xmterm`, and feature_summary() must not abort
# configure when an optional package is missing. third_party/ is git-ignored,
# so patches/konsole-xinm-xmterm-branding.patch is the tracked copy; apply it
# once to a pristine checkout.
BRANDING_PATCH="$ROOT/patches/konsole-xinm-xmterm-branding.patch"
if [ -f "$SRC/src/CMakeLists.txt" ] && ! grep -q 'OUTPUT_NAME xmterm' "$SRC/src/CMakeLists.txt"; then
  patch -p1 -d "$SRC" < "$BRANDING_PATCH"
fi

"$CMAKE" -S "$SRC" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
  -DBUILD_TESTING=OFF -DBUILD_QCH=OFF \
  -DWITH_X11=OFF -DUSE_DBUS=OFF \
  -DENABLE_PLUGIN_SSHMANAGER=ON -DENABLE_PLUGIN_QUICKCOMMANDS=ON

"$CMAKE" --build "$BUILD_DIR" \
  --target konsole konsolepart konsole_quickcommandsplugin konsole_sshmanagerplugin \
  -j"${JOBS:-8}"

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
# XMLGUI layouts. KXMLGUIClient (KF6 6.9 kxmlguiclient.cpp) resolves them from
# $XDG_DATA_DIRS/kxmlgui5/<componentName>/ plus the compiled-in
# :/kxmlgui5/<componentName>/ resource - the tree's desktop/konsole.qrc only
# carries the unprefixed `konsole` name, which no longer matches once the XinM
# branding names the component `xmterm`. Without these files Konsole logs
# `kf.xmlgui: cannot find .rc file "partui.rc" for component "xmterm"` and the
# menus have no layout.
for rc in konsoleui.rc sessionui.rc partui.rc; do
    install -Dm644 "$SRC/desktop/$rc" "$KF6_PREFIX/share/kxmlgui5/xmterm/$rc"
done
# MainWindow.cpp builds its XMLGUI file name as componentName() + "ui.rc",
# so the main window asks for `xmtermui.rc`; ship the konsoleui.rc layout
# under that name as well or the app logs `cannot find .rc file "xmtermui.rc"`.
install -Dm644 "$SRC/desktop/konsoleui.rc" "$KF6_PREFIX/share/kxmlgui5/xmterm/xmtermui.rc"
# The rest of what upstream's desktop/CMakeLists.txt installs. The
# share/kglobalaccel copy must be executable: KConfig refuses to parse a
# desktop file there that is neither owned by root nor +x (`kf.config.core:
# Access to ... denied, not owned by root and executable flag not set`).
install -Dm755 "$SRC/desktop/org.kde.konsole.desktop" "$KF6_PREFIX/share/kglobalaccel/org.kde.konsole.desktop"
install -Dm644 "$SRC/desktop/konsole.notifyrc" "$KF6_PREFIX/share/knotifications6/konsole.notifyrc"
install -Dm755 "$SRC/desktop/konsolerun.desktop" "$KF6_PREFIX/share/kio/servicemenus/konsolerun.desktop"
install -Dm644 "$SRC/desktop/org.kde.konsole.appdata.xml" "$KF6_PREFIX/share/metainfo/org.kde.konsole.appdata.xml"
for size in 16 22 32 48 64 128; do
    src_icon="$SRC/data/icons/${size}-apps-utilities-terminal.png"
    [ -f "$src_icon" ] || continue
    install -Dm644 "$src_icon" "$KF6_PREFIX/share/icons/hicolor/${size}x${size}/apps/utilities-terminal.png"
done
if [ ! -f "$KF6_PREFIX/share/icons/hicolor/index.theme" ] && [ -f /usr/share/icons/hicolor/index.theme ]; then
    install -Dm644 /usr/share/icons/hicolor/index.theme "$KF6_PREFIX/share/icons/hicolor/index.theme"
fi
"$ROOT/scripts/refresh-icon-cache.sh"

# Embedded Konsole KPart: other applications (and the XinM KonsolePart probe,
# scripts/build-konsole-part-probe.sh) load it by plugin id `konsolepart`
# from the kf6/parts plugin directory.
install -Dm755 "$BUILD_DIR/bin/konsolepart.so" "$KF6_PREFIX/lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so"
# Konsole's two optional plugins; MainWindow adds their menu actions to the
# Plugins menu when KPluginMetaData::findPlugins("konsoleplugins") finds them
# and their version matches the release (24.08).
for plugin in konsole_quickcommandsplugin konsole_sshmanagerplugin; do
    install -Dm755 "$BUILD_DIR/bin/konsoleplugins/$plugin.so" "$KF6_PREFIX/lib/x86_64-linux-gnu/plugins/konsoleplugins/$plugin.so"
done

echo "konsole binary: $KF6_PREFIX/bin/xmterm"
echo "konsolepart: $KF6_PREFIX/lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so"
echo "konsoleplugins: $KF6_PREFIX/lib/x86_64-linux-gnu/plugins/konsoleplugins"
