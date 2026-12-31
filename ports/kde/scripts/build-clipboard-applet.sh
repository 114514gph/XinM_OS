#!/bin/bash
# Build and install the private Clipboard QML module for the system tray
# Clipboard applet (org.kde.plasma.private.clipboard 0.1).
#
# plasma-workspace's klipper plugin is part of the upstream tree but was never
# built in this port, so expanding the Clipboard applet from the system tray
# (or triggering its shortcut) showed "Sorry! There was an error loading
# Clipboard." Building the plugin produces:
#   * libklipper.so.6.2.91 - history model, X11/Wayland clipboard monitor,
#     klipper D-Bus service (org.kde.klipper);
#   * libklipperplugin.so + QML files - the org.kde.plasma.private.clipboard
#     QML module imported by applets/clipboard/contents/ui/main.qml.
#
# Host prerequisites (the host /usr resets between rounds):
#   sudo apt-get install libwayland-dev libxcb-util-dev libqrencode4 libdmtx0b libzxingcore1
# libqrencode.so.4, libdmtx.so.0 and libZXing.so.1 are runtime dependencies of
# Prison's barcode generators (built via scripts/build-prison.sh with
# HAVE_DMTX=1 and HAVE_ZXING=1); the tray test additionally uses xclip to seed
# the X11 clipboard (see check-session-deps.sh). Everything is installed into
# the kf6-install prefix, never /usr.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
BUILD="$ROOT/build-persist/plasma-workspace"
JOBS="${JOBS:-$(nproc)}"

missing=0
for header in /usr/include/wayland-client-core.h /usr/include/xcb/xcb_event.h; do
    if [ ! -f "$header" ]; then
        echo "missing header: $header -> apt-get install libwayland-dev libxcb-util-dev" >&2
        missing=$((missing + 1))
    fi
done
[ -e /usr/lib/x86_64-linux-gnu/libwayland-client.so ] || {
    echo "missing: /usr/lib/x86_64-linux-gnu/libwayland-client.so -> apt-get install libwayland-dev" >&2
    missing=$((missing + 1))
}
[ "$missing" -eq 0 ] || exit 1

export LD_LIBRARY_PATH="$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib:$BUILD/bin:$ROOT/build-persist/qtwayland/lib"
export PATH="$QT/bin:$PREFIX/bin:$PATH"

# Building the QML plugin target also builds its dependency libklipper.
ninja -C "$BUILD" -j "$JOBS" bin/org/kde/plasma/private/clipboard/libklipperplugin.so

# Install libklipper (the declarative CMake install script expects it in the
# prefix and only installs the plugin module + QML sources).
install -Dm755 "$BUILD/bin/libklipper.so.6.2.91" "$PREFIX/lib/x86_64-linux-gnu/libklipper.so.6.2.91"
ln -sfn libklipper.so.6.2.91 "$PREFIX/lib/x86_64-linux-gnu/libklipper.so.6"
ln -sfn libklipper.so.6 "$PREFIX/lib/x86_64-linux-gnu/libklipper.so"
cmake -DCMAKE_INSTALL_PREFIX="$PREFIX" -P "$BUILD/klipper/declarative/cmake_install.cmake"

# The plasmoid shell (fullRepresentation, contextual Clear History action and
# its search-field cleanup) lives outside the private QML module. Install the
# edited source alongside the plugin so a rebuilt libklipperplugin.so can
# never run against a stale main.qml.
CLIPBOARD_APPLET_DIR="$PREFIX/share/plasma/plasmoids/org.kde.plasma.clipboard/contents/ui"
install -Dm644 "$ROOT/third_party/plasma-workspace/applets/clipboard/contents/ui/main.qml" "$CLIPBOARD_APPLET_DIR/main.qml"
cmp -s "$ROOT/third_party/plasma-workspace/applets/clipboard/contents/ui/main.qml" "$CLIPBOARD_APPLET_DIR/main.qml" || {
    echo "clipboard applet main.qml was not installed intact" >&2
    exit 1
}

# The applet's KConfig schema (barcodeType, barcodeForegroundColor,
# barcodeBackgroundColor) lives in contents/config/main.xml. Install it too
# so the new barcode colour defaults cannot be hidden by a stale prefix copy.
CLIPBOARD_CONFIG_DIR="$PREFIX/share/plasma/plasmoids/org.kde.plasma.clipboard/contents/config"
install -Dm644 "$ROOT/third_party/plasma-workspace/applets/clipboard/contents/config/main.xml" "$CLIPBOARD_CONFIG_DIR/main.xml"
cmp -s "$ROOT/third_party/plasma-workspace/applets/clipboard/contents/config/main.xml" "$CLIPBOARD_CONFIG_DIR/main.xml" || {
    echo "clipboard applet config/main.xml was not installed intact" >&2
    exit 1
}

MODULE_DIR="$PREFIX/lib/x86_64-linux-gnu/qml/org/kde/plasma/private/clipboard"
test -f "$MODULE_DIR/libklipperplugin.so"
test -f "$MODULE_DIR/qmldir"
test -f "$MODULE_DIR/ClipboardMenu.qml"
# Fail loudly instead of leaving a module that QML cannot load at runtime.
plugin_missing=$(ldd "$MODULE_DIR/libklipperplugin.so" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')
if [ -n "$plugin_missing" ]; then
    echo "libklipperplugin.so has unresolved libraries: $plugin_missing" >&2
    exit 1
fi
klipper_missing=$(ldd "$PREFIX/lib/x86_64-linux-gnu/libklipper.so.6" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')
if [ -n "$klipper_missing" ]; then
    echo "libklipper.so.6 has unresolved libraries: $klipper_missing" >&2
    exit 1
fi
echo "clipboard-applet installed: $MODULE_DIR"