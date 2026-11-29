#!/bin/sh
# Build the Qt6 + KF6 core stack against a host Qt install.
# Usage: CMAKE=/path/to/cmake QT_PREFIX=/tmp/qt-install ./scripts/build-kf6-core.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-/tmp/qt-install}
KF6_PREFIX=${KF6_PREFIX:-/tmp/kf6-install}
CMAKE=${CMAKE:-cmake}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kf6-build}

apply_patch() {
  repo=$1; patch=$2
  if git -C "$ROOT/third_party/$repo" apply --check "$ROOT/patches/$patch" 2>/dev/null; then
    git -C "$ROOT/third_party/$repo" apply "$ROOT/patches/$patch"
    echo "patched $repo"
  fi
}

build_module() {
  name=$1; shift
  "$CMAKE" -S "$ROOT/third_party/$name" -B "$BUILD_ROOT/$name" -G Ninja \
    -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" \
    -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
    -DBUILD_TESTING=OFF "$@"
  "$CMAKE" --build "$BUILD_ROOT/$name" --target install -j"${JOBS:-4}"
}

[ -d "$ROOT/third_party/qtbase" ] || { echo "run scripts/fetch.sh first" >&2; exit 1; }

apply_patch extra-cmake-modules ecm-skip-linguist.patch
build_module extra-cmake-modules

apply_patch kcoreaddons kcoreaddons-feature-summary.patch
build_module kcoreaddons -DKCOREADDONS_USE_QML=OFF

apply_patch kconfig kconfig-feature-summary.patch
build_module kconfig -DKCONFIG_USE_QML=OFF

apply_patch kwidgetsaddons kwidgetsaddons-feature-summary.patch
build_module kwidgetsaddons

echo "KF6 core installed under $KF6_PREFIX"
