#!/bin/bash
# Build and install kglobalaccel for XinM_OS: the daemon that owns global
# shortcuts (org.kde.kglobalaccel) and the X11 key grabber.
#
# The KF6 library (libKF6GlobalAccel) already ships with the prefix; what is
# missing is the daemon. In Plasma 6 it lives in its own repository
# (plasma/kglobalacceld), not in plasma-workspace, so it is cloned here.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
JOBS="${JOBS:-$(nproc)}"

# --- 1. source ---------------------------------------------------------------
if [ ! -d "$ROOT/third_party/kglobalacceld" ]; then
    git clone --depth 1 -b v6.2.91 https://invent.kde.org/plasma/kglobalacceld.git \
        "$ROOT/third_party/kglobalacceld"
fi
# Plasma 6.2.91 asks for KF6/ECM 6.10.0; the prefix ships 6.9.0. The daemon only
# uses stable DBus/ServiceAction APIs, so relax the gate instead of upgrading KF6.
grep -q 'set(KF6_MIN_VERSION "6.9.0")' "$ROOT/third_party/kglobalacceld/CMakeLists.txt" || {
    sed -i 's/set(KF6_MIN_VERSION "[0-9.]*")/set(KF6_MIN_VERSION "6.9.0")/' \
        "$ROOT/third_party/kglobalacceld/CMakeLists.txt"
}

# --- 2. build ---------------------------------------------------------------
cmake -G Ninja -S "$ROOT/third_party/kglobalacceld" -B "$ROOT/build-persist/kglobalacceld" \
    -DCMAKE_BUILD_TYPE=Debug \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DCMAKE_PREFIX_PATH="$PREFIX;$QT" \
    -DBUILD_TESTING=OFF
ninja -C "$ROOT/build-persist/kglobalacceld" -j "$JOBS"
ninja -C "$ROOT/build-persist/kglobalacceld" install

# --- 3. wiring ---------------------------------------------------------------
# The install target only ships a systemd unit and an autostart entry. This
# session has no systemd, and libKF6GlobalAccel auto-starts the daemon over
# DBus, so provide a session bus service file as well.
cat > "$PREFIX/share/dbus-1/services/org.kde.kglobalaccel.service" <<EOF
[D-BUS Service]
Name=org.kde.kglobalaccel
Exec=$PREFIX/lib/x86_64-linux-gnu/libexec/kglobalacceld
EOF

# KGlobalAccelD reads share/kglobalaccel/*.desktop through KDesktopFile, which
# refuses files that are not root-owned unless the executable bit is set
# ("Access to ... denied, not owned by root and executable flag not set").
chmod +x "$PREFIX"/share/kglobalaccel/*.desktop 2>/dev/null || true

# `ninja install` does not always refresh the platform plug-in: a build tree
# whose KGlobalAccelDXcb.so was produced before src/plugins/xcb/xcb.json
# existed leaves a copy without the {"platforms":["xcb"]} metadata installed.
# findPlugins() then finds no candidate, loadPlugin() warns
#
#   kf.globalaccel.kglobalacceld: Could not find any platform plugin
#
# and every global shortcut becomes a silent no-op (Alt+Space never starts
# KRunner). Copy the built plug-in over the installed one and refuse to finish
# if its metadata is still missing.
PLUGIN_BUILT="$ROOT/build-persist/kglobalacceld/bin/KGlobalAccelDXcb.so"
PLUGIN_INSTALLED="$PREFIX/lib/x86_64-linux-gnu/plugins/org.kde.kglobalacceld.platforms/KGlobalAccelDXcb.so"
if [ -f "$PLUGIN_BUILT" ]; then
    install -Dm755 "$PLUGIN_BUILT" "$PLUGIN_INSTALLED"
fi
if ! grep -qa 'platforms' "$PLUGIN_INSTALLED" 2>/dev/null; then
    echo "KGlobalAccelDXcb.so carries no platform metadata: $PLUGIN_INSTALLED" >&2
    exit 1
fi

echo "kglobalacceld installed to $PREFIX/lib/x86_64-linux-gnu/libexec/kglobalacceld"
"$PREFIX/lib/x86_64-linux-gnu/libexec/kglobalacceld" --version 2>&1 | head -2 || true
