#!/bin/sh
# Build the Qt 6.8 host tree + KF6 desktop framework layer used by the KXmlGui
# smoke test. Assumes scripts/fetch.sh has populated third_party/.
# Usage:
#   QT_PREFIX=... KF6_PREFIX=... ./scripts/build-kf6-desktop.sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kf6-build-desktop}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
PATH="$ROOT/host-build/tools:$PATH"
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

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
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" \
    -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
    -DBUILD_TESTING=OFF -DBUILD_QCH=OFF "$@"
  "$CMAKE" --build "$BUILD_ROOT/$name" --target install -j"${JOBS:-4}"
}

[ -d "$ROOT/third_party/kcoreaddons" ] || { echo "run scripts/fetch.sh first" >&2; exit 1; }

apply_patch extra-cmake-modules ecm-skip-linguist.patch
build_module extra-cmake-modules

apply_patch kcoreaddons kcoreaddons-feature-summary.patch
build_module kcoreaddons -DKCOREADDONS_USE_QML=OFF

apply_patch kconfig kconfig-feature-summary.patch
build_module kconfig -DKCONFIG_USE_QML=OFF

apply_patch kwidgetsaddons kwidgetsaddons-feature-summary.patch
build_module kwidgetsaddons

apply_patch kitemviews kitemviews-feature-summary.patch
build_module kitemviews

apply_patch kcodecs kcodecs-feature-summary.patch
build_module kcodecs

apply_patch kguiaddons kguiaddons-feature-summary.patch
build_module kguiaddons -DWITH_WAYLAND=OFF -DWITH_X11=OFF

apply_patch ki18n ki18n-feature-summary.patch
build_module ki18n -DBUILD_WITH_QML=OFF

apply_patch kcolorscheme kcolorscheme-feature-summary.patch
build_module kcolorscheme

apply_patch karchive karchive-feature-summary.patch
build_module karchive

apply_patch kconfigwidgets kconfigwidgets-feature-summary.patch
build_module kconfigwidgets -DUSE_DBUS=OFF

apply_patch kiconthemes kiconthemes-feature-summary.patch
build_module kiconthemes -DUSE_BreezeIcons=OFF -DUSE_DBUS=OFF -DKICONTHEMES_USE_QTQUICK=OFF

apply_patch kcrash kcrash-feature-summary.patch
build_module kcrash -DWITH_X11=OFF

apply_patch kbookmarks kbookmarks-feature-summary.patch
build_module kbookmarks

apply_patch knotifications knotifications-feature-summary.patch
build_module knotifications -DUSE_DBUS=ON

apply_patch kxmlgui kxmlgui-feature-summary.patch
build_module kxmlgui -DUSE_DBUS=OFF -DFORCE_DISABLE_KGLOBALACCEL=ON

echo "KF6 desktop layer installed under $KF6_PREFIX"
