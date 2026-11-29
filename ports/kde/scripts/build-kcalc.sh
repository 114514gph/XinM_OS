#!/bin/sh
# Build KCalc 24.08.3. Host prerequisites: libgmp-dev, libmpfr-dev.
# Usage:
#   QT_PREFIX=... KF6_PREFIX=... ./scripts/build-kcalc.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kcalc-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

if [ -d "$ROOT/third_party/kcalc" ]; then
  if git -C "$ROOT/third_party/kcalc" apply --check "$ROOT/patches/kcalc-feature-summary.patch" 2>/dev/null; then
    git -C "$ROOT/third_party/kcalc" apply "$ROOT/patches/kcalc-feature-summary.patch"
    echo "patched kcalc"
  fi
else
  echo "run scripts/fetch.sh first" >&2
  exit 1
fi

"$CMAKE" -S "$ROOT/third_party/kcalc" -B "$BUILD_ROOT" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
  -DBUILD_TESTING=OFF
"$CMAKE" --build "$BUILD_ROOT" -j"${JOBS:-4}"
echo "KCalc built at $BUILD_ROOT/bin/kcalc"
