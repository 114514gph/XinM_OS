#!/bin/bash
# Build and install KRunner for XinM_OS.
#
# Two pieces are needed at runtime:
#   * krunner (plasma-workspace 6.2.91) - the search-and-run overlay;
#   * org.kde.milou - the QML result model/view module that RunCommand.qml
#     imports. It is a separate upstream repository, not part of
#     plasma-workspace, so it has to be cloned and built here.
#
# Everything lands in the kf6-install prefix; no system installation is done.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
JOBS="${JOBS:-$(nproc)}"

# --- 1. milou (QML module org.kde.milou) --------------------------------------
if [ ! -d "$ROOT/third_party/milou" ]; then
    git clone --depth 1 -b v6.2.91 https://invent.kde.org/plasma/milou.git "$ROOT/third_party/milou"
fi
# Plasma 6.2.91 asks for KF6 6.10.0; the prefix ships 6.9.0. The Runner/QML API
# used here is identical, so relax the version gate instead of upgrading KF6.
grep -q 'set(KF6_MIN_VERSION "6.9.0")' "$ROOT/third_party/milou/CMakeLists.txt" || {
    sed -i 's/set(KF6_MIN_VERSION "[0-9.]*")/set(KF6_MIN_VERSION "6.9.0")/' "$ROOT/third_party/milou/CMakeLists.txt"
}

cmake -G Ninja -S "$ROOT/third_party/milou" -B "$ROOT/build-persist/milou" \
    -DCMAKE_BUILD_TYPE=Debug \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DCMAKE_PREFIX_PATH="$PREFIX;$QT"
ninja -C "$ROOT/build-persist/milou" -j "$JOBS"
ninja -C "$ROOT/build-persist/milou" install

# --- 2. krunner + the runner plugins -----------------------------------------
ninja -C "$ROOT/build-persist/plasma-workspace" -j "$JOBS" \
    bin/krunner \
    bin/kf6/krunner/krunner_services.so \
    bin/kf6/krunner/krunner_shell.so \
    bin/kf6/krunner/krunner_placesrunner.so \
    bin/kf6/krunner/krunner_bookmarksrunner.so \
    bin/kf6/krunner/krunner_sessions.so

install -Dm755 "$ROOT/build-persist/plasma-workspace/bin/krunner" "$PREFIX/bin/krunner"
mkdir -p "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner"
install -m755 "$ROOT"/build-persist/plasma-workspace/bin/kf6/krunner/*.so \
    "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner/"
install -Dm644 "$ROOT/build-persist/plasma-workspace/krunner/org.kde.krunner.service" \
    "$PREFIX/share/dbus-1/services/org.kde.krunner.service"
# KGlobalAccelD reads this file with KDesktopFile, which rejects non-root-owned
# files unless they are executable, and its Exec line is what Alt+Space launches.
DESKTOP_SRC="$ROOT/build-persist/plasma-workspace/krunner/org.kde.krunner.desktop"
# KIO's DBus activation path calls Activate with a signature KDBusService does not
# accept in this stack, so the port launches the binary (see the patch / comment).
sed -i 's/^DBusActivatable=True$/DBusActivatable=False/' "$DESKTOP_SRC"
install -Dm755 "$DESKTOP_SRC" "$PREFIX/share/kglobalaccel/org.kde.krunner.desktop"

echo "krunner installed to $PREFIX/bin/krunner"
"$PREFIX/bin/krunner" --list 2>&1 | head -12 || true
