#!/bin/sh
# Build the XinM StatusNotifierItem state probe against the installed KF6
# prefix and install it as `xinm-sni-passive-probe`.
#
# The upstream KStatusNotifierItem test client can only register Active items,
# which the tray keeps in the panel. The expander ("Show hidden icons") only
# lists Passive items (plus forced-hidden ones), so exercising the multi-entry
# hidden grid needs real Passive StatusNotifierItems. The probe registers N of
# them with distinct ids/titles and no window.
#
# Usage: ./scripts/build-sni-passive-probe.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_DIR=${BUILD_DIR:-/tmp/xinm-sni-passive-probe-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

SRC="$ROOT/tools/sni-passive-probe/sni-passive-probe.cpp"
mkdir -p "$BUILD_DIR"
cat > "$BUILD_DIR/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.16)
project(xinm-sni-passive-probe LANGUAGES CXX)
set(CMAKE_AUTOMOC ON)
find_package(KF6StatusNotifierItem REQUIRED)
find_package(Qt6 REQUIRED COMPONENTS Widgets)
add_executable(xinm-sni-passive-probe "$SRC")
target_link_libraries(xinm-sni-passive-probe KF6::StatusNotifierItem Qt6::Widgets)
EOF

"$CMAKE" -S "$BUILD_DIR" -B "$BUILD_DIR/build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX"
"$CMAKE" --build "$BUILD_DIR/build" -j"${JOBS:-4}"
install -Dm755 "$BUILD_DIR/build/xinm-sni-passive-probe" "$KF6_PREFIX/bin/xinm-sni-passive-probe"
echo "installed $KF6_PREFIX/bin/xinm-sni-passive-probe"