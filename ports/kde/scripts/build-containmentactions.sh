#!/bin/sh
# Build and install plasma-workspace's containmentactions plugins.
#
# A Plasma panel / desktop right click is handled by the org.kde.contextmenu
# containment action (fallback) through CurrentContainmentActionsModel, which
# loads plugins from lib/x86_64-linux-gnu/plugins/plasma/containmentactions.
# build-systemtray.sh never built them, so the prefix had no containmentactions
# directory at all: right-clicking the tray expander or the empty panel area
# did nothing (no "Configure System Tray...", no "Add or Manage Widgets...").
#
# The plasma-workspace build tree must already be configured (same tree as
# plasmashell / build-systemtray.sh). Usage: ./scripts/build-containmentactions.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_DIR=${BUILD_DIR:-$ROOT/build-persist/plasma-workspace}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
if [ ! -f "$BUILD_DIR/build.ninja" ]; then
  echo "missing configured build tree: $BUILD_DIR" >&2
  exit 1
fi

export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:$KF6_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$KF6_PREFIX/bin:$PATH"

ninja -C "$BUILD_DIR" \
  bin/plasma/containmentactions/org.kde.contextmenu.so \
  bin/plasma/containmentactions/org.kde.applauncher.so \
  bin/plasma/containmentactions/org.kde.paste.so \
  bin/plasma/containmentactions/org.kde.switchdesktop.so \
  bin/plasma/containmentactions/switchactivity.so \
  bin/plasma/containmentactions/switchwindow.so

# Install through each subdirectory's generated script instead of `ninja
# install`, which would also drag in unrelated Wayland helpers.
for d in contextmenu applauncher paste switchdesktop switchactivity switchwindow; do
  "$CMAKE" -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" -P "$BUILD_DIR/containmentactions/$d/cmake_install.cmake"
done
echo "installed containmentactions into $KF6_PREFIX/lib/x86_64-linux-gnu/plugins/plasma/containmentactions"