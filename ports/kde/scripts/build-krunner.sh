#!/bin/bash
# Build and install KRunner for XinM_OS.
#
# Two pieces are needed at runtime:
#   * krunner (plasma-workspace 6.2.91) - the search-and-run overlay;
#   * org.kde.milou - the QML result model/view module that RunCommand.qml
#     imports. It is a separate upstream repository, not part of
#     plasma-workspace, so it has to be cloned and built here.
#
# Besides the original five runners (services, shell, places, bookmarks,
# sessions) this builds the calculator, locations, recentdocuments,
# webshortcuts and helprunner runners (10 plugins total). Build dependencies
# on a reset host:
#   libqalculate-dev (pkg-config libqalculate > 2.0; runtime libqalculate22),
#   libwayland-dev + libwayland-bin + libxcb-util-dev + libxcb-randr0-dev
#   (needed to rebuild libkworkspace, which krunner_webshortcuts links).
# krunner_kill is intentionally not built: its process-list scan blocks
# single-runner queries on this unprivileged test host and running a match
# sends a real signal to a process, which the smoke session must not do.
#
# Everything lands in the kf6-install prefix; no system installation is done.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
JOBS="${JOBS:-$(nproc)}"

if ! pkg-config --exists 'libqalculate > 2.0'; then
    echo "missing build dependency: libqalculate > 2.0 -> apt-get install libqalculate-dev libqalculate22" >&2
    exit 1
fi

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
    bin/kf6/krunner/krunner_sessions.so \
    bin/kf6/krunner/calculator.so \
    bin/kf6/krunner/locations.so \
    bin/kf6/krunner/krunner_recentdocuments.so \
    bin/kf6/krunner/krunner_webshortcuts.so \
    bin/kf6/krunner/helprunner.so

install -Dm755 "$ROOT/build-persist/plasma-workspace/bin/krunner" "$PREFIX/bin/krunner"
mkdir -p "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner"
# Install only the ten supported runners explicitly; this avoids picking up
# stale or experimental plugins (such as a previously built krunner_kill.so)
# that may still sit in the shared build tree.
for runner in krunner_services.so krunner_shell.so krunner_placesrunner.so \
              krunner_bookmarksrunner.so krunner_sessions.so calculator.so \
              locations.so krunner_recentdocuments.so krunner_webshortcuts.so \
              helprunner.so; do
    install -Dm755 "$ROOT/build-persist/plasma-workspace/bin/kf6/krunner/$runner" \
        "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/krunner/$runner"
done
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
env LD_LIBRARY_PATH="$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" \
    QT_PLUGIN_PATH="$QT/plugins:$PREFIX/lib/x86_64-linux-gnu/plugins" \
    QML2_IMPORT_PATH="$PREFIX/lib/x86_64-linux-gnu/qml:$QT/qml" \
    XDG_DATA_DIRS="$PREFIX/share:/usr/share${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}" \
    QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}" \
    "$PREFIX/bin/krunner" --list 2>&1 | sed -n '1,30p'
