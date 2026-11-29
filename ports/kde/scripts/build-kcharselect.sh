#!/bin/sh
# Build KCharSelect 24.08.3 against the host Qt 6.8 / KF6 6.9 prefixes.
# Usage:
#   QT_PREFIX=... KF6_PREFIX=... ./scripts/build-kcharselect.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kcharselect-build}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

if [ -d "$ROOT/third_party/kcharselect" ]; then
  if git -C "$ROOT/third_party/kcharselect" apply --check "$ROOT/patches/kcharselect-port.patch" 2>/dev/null; then
    git -C "$ROOT/third_party/kcharselect" apply "$ROOT/patches/kcharselect-port.patch"
    echo "patched kcharselect"
  fi
else
  echo "run scripts/fetch.sh first" >&2
  exit 1
fi

"$CMAKE" -S "$ROOT/third_party/kcharselect" -B "$BUILD_ROOT" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
  -DBUILD_TESTING=OFF
"$CMAKE" --build "$BUILD_ROOT" -j"${JOBS:-4}"
echo "KCharSelect built at $BUILD_ROOT/bin/kcharselect"
