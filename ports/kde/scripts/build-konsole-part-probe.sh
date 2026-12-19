#!/bin/sh
# Build the XinM KonsolePart probe against the installed KF6 prefix and install
# it as `xinm-konsole-part-probe`.
#
# The probe embeds the Konsole KParts component (`konsolepart`, installed by
# build-konsole.sh into $KF6_PREFIX/lib/x86_64-linux-gnu/plugins/kf6/parts)
# in a plain QMainWindow, drives the embedded terminal through
# TerminalInterface and enumerates the `konsoleplugins` (Quick Commands, SSH
# Manager). The Xvfb session runs it to prove that both the part and the
# plugins load in this port, not just that the files were copied.
#
# Usage: ./scripts/build-konsole-part-probe.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_DIR=${BUILD_DIR:-/tmp/xinm-konsole-part-probe-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

SRC="$ROOT/tools/konsole-part-probe/konsole-part-probe.cpp"
mkdir -p "$BUILD_DIR"
cat > "$BUILD_DIR/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(xinm-konsole-part-probe LANGUAGES CXX)
set(CMAKE_AUTOMOC ON)
find_package(KF6Parts REQUIRED)
find_package(KF6CoreAddons REQUIRED)
find_package(KF6I18n REQUIRED)
find_package(Qt6 REQUIRED COMPONENTS Widgets)
add_executable(xinm-konsole-part-probe "$SRC")
target_link_libraries(xinm-konsole-part-probe KF6::Parts KF6::CoreAddons KF6::I18n Qt6::Widgets)
EOF

"$CMAKE" -S "$BUILD_DIR" -B "$BUILD_DIR/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX"
"$CMAKE" --build "$BUILD_DIR/build" -j"${JOBS:-4}"
install -Dm755 "$BUILD_DIR/build/xinm-konsole-part-probe" "$KF6_PREFIX/bin/xinm-konsole-part-probe"
echo "installed $KF6_PREFIX/bin/xinm-konsole-part-probe"