#!/bin/sh
# Build the upstream KStatusNotifierItem test client against the installed
# KF6 prefix and install it as `xinm-sni-test`. It is verification tooling for
# the native system tray: it registers a StatusNotifierItem over DBus, so the
# tray applet has a real item to show instead of a hand-drawn placeholder.
#
# Usage: ./scripts/build-sni-test.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_DIR=${BUILD_DIR:-/tmp/xinm-sni-test-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

SRC="$ROOT/third_party/kstatusnotifieritem/tests"
mkdir -p "$BUILD_DIR"
cat > "$BUILD_DIR/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(xinm-sni-test LANGUAGES CXX)
set(CMAKE_AUTOMOC ON)
find_package(KF6StatusNotifierItem REQUIRED)
find_package(Qt6 REQUIRED COMPONENTS Widgets)
add_executable(xinm-sni-test "$SRC/kstatusnotifieritemtest.cpp" "$SRC/kstatusnotifieritemtest.h")
target_link_libraries(xinm-sni-test KF6::StatusNotifierItem Qt6::Widgets)
EOF

"$CMAKE" -S "$BUILD_DIR" -B "$BUILD_DIR/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX"
"$CMAKE" --build "$BUILD_DIR/build" -j"${JOBS:-4}"
install -Dm755 "$BUILD_DIR/build/xinm-sni-test" "$KF6_PREFIX/bin/xinm-sni-test"
# A dedicated icon makes the probe item identifiable in a tray that may also
# contain klipper/notification items; utilities-terminal is too generic.
if [ -f "$ROOT/tools/sni-probe/xinm-sni-probe.png" ]; then
  install -Dm644 "$ROOT/tools/sni-probe/xinm-sni-probe.png" \
    "$KF6_PREFIX/share/icons/hicolor/64x64/apps/xinm-sni-probe.png"
  if [ -x "$ROOT/scripts/refresh-icon-cache.sh" ]; then
    "$ROOT/scripts/refresh-icon-cache.sh" || true
  fi
fi
echo "installed $KF6_PREFIX/bin/xinm-sni-test"
