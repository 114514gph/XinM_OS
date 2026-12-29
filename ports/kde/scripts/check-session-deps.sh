#!/bin/bash
# Preflight check for the XinM Plasma session.
#
# The host in this environment resets /usr and /etc between rounds, so every
# apt package installed for the desktop disappears while the prefix under
# $HOME survives. Without a preflight, a missing libxcb-damage.so.0 silently
# kills xembedsniproxy: the tray then loses all legacy XEmbed icons and the
# session still "passes" with fewer items. This script turns that silent
# degradation into one explicit line per missing dependency plus the package
# to install.
#
# usage: check-session-deps.sh [--strict]
#   exit 0  everything present
#   exit 1  something missing (and --strict was given)
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PREFIX="${PREFIX:-$ROOT/host-build/kf6-install}"
QT="${QT:-$ROOT/host-build/qt-official}"
STRICT=${1:-}
missing=0

# Our binaries link against the prefix KF6/Qt and against the host XCB stack.
# ldd must see the prefix first, or every KF6 library looks missing.
export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib}"

have() {
    command -v "$1" >/dev/null 2>&1
}

need_bin() {
    local bin=$1 pkg=$2 what=$3
    if ! have "$bin"; then
        echo "missing: $what ($bin) -> apt-get install $pkg"
        missing=$((missing + 1))
    fi
}

need_bin Xvfb xvfb "X server for the headless session"
need_bin xdpyinfo x11-utils "display probing"
need_bin dbus-run-session dbus-daemon "session bus"
need_bin xdotool xdotool "synthetic input"
need_bin import imagemagick "screenshots"
# notifications-test.sh skips itself (status=skipped) without notify-send, so a
# reset /usr silently drops the toast check from the session results.
need_bin notify-send libnotify-bin "notification toast test"
need_bin gtk-update-icon-cache gtk-update-icon-cache "icon theme cache"
need_bin xclip xclip "X11 clipboard marker for the Clipboard applet test"
need_bin python3 python3 "verification helpers"
if have python3 && ! python3 -c 'import PIL' >/dev/null 2>&1; then
    echo "missing: Pillow for the tray click test -> apt-get install python3-pil"
    missing=$((missing + 1))
fi
if have python3 && ! python3 -c 'import Xlib' >/dev/null 2>&1; then
    echo "missing: python-xlib for the root-message watcher (Ctrl+F12 show-desktop request) -> apt-get install python3-xlib"
    missing=$((missing + 1))
fi
if have python3 && ! python3 -c 'import PySide6.QtWidgets' >/dev/null 2>&1; then
    echo "missing: PySide6 for the Clipboard URL-list owner -> pip install PySide6"
    missing=$((missing + 1))
fi
if [ ! -x "$ROOT/scripts/clipboard-seed-url.py" ]; then
    echo "missing: $ROOT/scripts/clipboard-seed-url.py (Clipboard URL delegate test helper)"
    missing=$((missing + 1))
fi

# Runtime libraries: the binaries are linked against the host XCB stack.
pkg_for_lib() {
    case "$1" in
        libxcb-damage.so.0) echo libxcb-damage0 ;;
        libxcb-composite.so.0) echo libxcb-composite0 ;;
        libxcb-res.so.0) echo libxcb-res0 ;;
        libxcb-record.so.0) echo libxcb-record0 ;;
        libxcb-xfixes.so.0) echo libxcb-xfixes0 ;;
        libxcb-randr.so.0) echo libxcb-randr0 ;;
        libxcb-shm.so.0) echo libxcb-shm0 ;;
        libxcb-image.so.0) echo libxcb-image0 ;;
        libxcb-util.so.1) echo libxcb-util1 ;;
        libX11-xcb.so.1) echo libx11-xcb1 ;;
        libXtst.so.6) echo libxtst6 ;;
        libqrencode.so.4) echo libqrencode4 ;;
        libdmtx.so.0) echo libdmtx0b ;;
        libZXing.so.1) echo libzxingcore1 ;;
        libqalculate.so.22) echo libqalculate22 ;;
        *) echo "" ;;
    esac
}

for bin in "$PREFIX/bin/xembedsniproxy" "$PREFIX/bin/xinm-xembed-probe" \
           "$PREFIX/bin/xinm-sni-test" "$PREFIX/bin/xmterm" \
           "$PREFIX/bin/krunner" \
           "$PREFIX/lib/x86_64-linux-gnu/plugins/org.kde.kglobalacceld.platforms/KGlobalAccelDXcb.so" \
           "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner/calculator.so" \
           "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner/helprunner.so" \
           "$PREFIX/lib/x86_64-linux-gnu/libKF6Prison.so.6" \
           "$PREFIX/lib/x86_64-linux-gnu/qml/org/kde/prison/libprisonquickplugin.so" \
           "$PREFIX/lib/x86_64-linux-gnu/qml/org/kde/plasma/private/clipboard/libklipperplugin.so"; do
    [ -e "$bin" ] || continue
    while read -r lib; do
        [ -n "$lib" ] || continue
        pkg=$(pkg_for_lib "$lib")
        if [ -n "$pkg" ]; then
            echo "missing: $lib for $(basename "$bin") -> apt-get install $pkg"
        else
            echo "missing: $lib for $(basename "$bin") (no known package)"
        fi
        missing=$((missing + 1))
    done < <(ldd "$bin" 2>/dev/null | awk '/not found/ {print $1}')
done

if [ "$missing" -eq 0 ]; then
    echo "session-deps=ok"
    exit 0
fi
echo "session-deps=missing count=$missing"
[ "$STRICT" = "--strict" ] && exit 1
exit 0