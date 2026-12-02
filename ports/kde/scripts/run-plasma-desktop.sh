#!/bin/bash
# Run Plasma 6.2.91 shell under the XinM QPA plugin.
# Prefixes are copied from ports/kde/host-build/{qt-official,kf6-install} into /tmp/user per session.
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
QT_PREFIX="${QT_PREFIX:-/tmp/user/qt}"
KF6_PREFIX="${KF6_PREFIX:-/tmp/user/kf6}"
QPA_DIR="${QPA_DIR:-$ROOT/host-build/qpa}"
RUNTIME="${XDG_RUNTIME_DIR:-/tmp/xdg-runtime}"
mkdir -p "$RUNTIME"

export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$QPA_DIR:$QT_PREFIX/plugins:$KF6_PREFIX/lib/x86_64-linux-gnu/plugins"
export QT_QPA_PLATFORM=xinm
export QT_QPA_PLATFORM_PLUGIN_PATH="$QPA_DIR"
export QT_QPA_FONTDIR="$QT_PREFIX/lib/fonts"
export QML2_IMPORT_PATH="$KF6_PREFIX/lib/x86_64-linux-gnu/qml:$QT_PREFIX/qml"
export XDG_DATA_DIRS="$KF6_PREFIX/share:/usr/share"
export XDG_CONFIG_DIRS="$KF6_PREFIX/etc/xdg:/etc/xdg"
export XINM_ICON_DIRS="$KF6_PREFIX/share/icons"
export XDG_RUNTIME_DIR="$RUNTIME"

"$KF6_PREFIX/lib/x86_64-linux-gnu/libexec/kactivitymanagerd" >"$RUNTIME/kamd.log" 2>&1 &
sleep 3
"$KF6_PREFIX/bin/plasmashell" >"$RUNTIME/plasmashell.log" 2>&1 &
PS=$!
sleep "${PLASMA_RUN_SECONDS:-25}"
kill $PS 2>/dev/null || true
