#!/bin/sh
# Build the extra KF6 frameworks that Konsole 24.08.3 needs on top of the
# desktop layer already produced by build-kf6-desktop.sh.
#
#   Wave 1  KCompletion KService KWindowSystem KDBusAddons KPty KAuth Solid
#           Sonnet Attica KNotifyConfig
#   Wave 2  KJobWidgets KGlobalAccel KPackage KTextWidgets
#   Wave 3  KIO KNewStuff
#   Wave 4  KParts
#
# Modules inside a wave are configured and built concurrently: a single
# framework configure costs ~2.5 minutes (Qt6 package probing) on this host,
# so serialising sixteen of them wasted most of the wall clock.
#
# Usage:
#   QT_PREFIX=... KF6_PREFIX=... ./scripts/build-kf6-konsole-deps.sh [module...]
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BUILD_ROOT=${BUILD_ROOT:-/tmp/kf6-build-konsole}
LOG_DIR=${LOG_DIR:-/tmp/kf6-konsole-logs}
JOBS=${JOBS:-8}
if [ -x "$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake" ]; then
  CMAKE=${CMAKE:-$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake}
else
  CMAKE=${CMAKE:-cmake}
fi
PATH="$ROOT/host-build/tools:$ROOT/host-build/tools/flex/bin:$ROOT/host-build/tools/bison/bin:$PATH"
export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
mkdir -p "$LOG_DIR"

# Make every "feature_summary(... FATAL_ON_MISSING_REQUIRED_PACKAGES)" non fatal
# so optional parts of these frameworks (X11, Wayland, QML, designer plugins,
# ...) do not abort the host build. The effective diff is recorded in
# patches/<module>-feature-summary.patch for reproducibility.
defang() {
  repo=$1
  patch="$ROOT/patches/$repo-feature-summary.patch"
  [ -f "$patch" ] && return 0
  : > "$patch"
  find "$ROOT/third_party/$repo" -name 'CMakeLists.txt' -not -path '*/autotests/*' | while read -r f; do
    grep -q 'FATAL_ON_MISSING_REQUIRED_PACKAGES' "$f" || continue
    rel=${f#"$ROOT/third_party/$repo/"}
    cp "$f" /tmp/.defang-orig
    perl -0pi -e 's/feature_summary\((WHAT [^)]*?)\s*FATAL_ON_MISSING_REQUIRED_PACKAGES\s*\)/feature_summary($1)/g; s/ecm_feature_summary\((WHAT [^)]*?)\s*FATAL_ON_MISSING_REQUIRED_PACKAGES\s*\)/ecm_feature_summary($1)/g' "$f"
    diff -u --label "a/$rel" --label "b/$rel" /tmp/.defang-orig "$f" >> "$patch" || true
  done
}

module_opts() {
  case "$1" in
    kcompletion)   echo "-DBUILD_DESIGNERPLUGIN=OFF" ;;
    kservice)      echo "-DBUILD_KONTROL=OFF" ;;
    kwindowsystem) echo "-DKWINDOWSYSTEM_QML=OFF -DKWINDOWSYSTEM_X11=OFF -DKWINDOWSYSTEM_WAYLAND=OFF" ;;
    kauth)         echo "-DBUILD_BACKEND_OSX=OFF -DBUILD_BACKEND_POLKIT=OFF -DBUILD_BACKEND_POLKIT5=OFF -DBUILD_BACKEND_POLKIT1=OFF" ;;
    kglobalaccel)  echo "-DWITH_X11=OFF" ;;
    solid)         echo "-DUSE_DBUS=ON" ;;
    sonnet)        echo "-DSONNET_USE_QML=OFF -DSONNET_NO_BACKENDS=ON" ;;
    kio)           echo "-DWITH_X11=OFF -DWITH_WAYLAND=OFF -DWITH_ACL=OFF -DBUILD_DESIGNERPLUGIN=OFF" ;;
    ktextwidgets)  echo "-DWITH_TEXT_TO_SPEECH=OFF -DBUILD_DESIGNERPLUGIN=OFF" ;;
    knewstuff)     echo "-DBUILD_DESIGNERPLUGIN=OFF -DCMAKE_CXX_STANDARD=20" ;;
    kpackage)      echo "-DUSE_DBUS=OFF" ;;
    *)             echo "" ;;
  esac
}

build_one() {
  name=$1
  [ -d "$ROOT/third_party/$name" ] || { echo "missing source $name"; return 1; }
  defang "$name"
  log="$LOG_DIR/$name.log"
  {
    echo "=== $name ==="
    # shellcheck disable=SC2046
    "$CMAKE" -S "$ROOT/third_party/$name" -B "$BUILD_ROOT/$name" -G Ninja \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" \
      -DCMAKE_PREFIX_PATH="$QT_PREFIX;$KF6_PREFIX" \
      -DBUILD_TESTING=OFF -DBUILD_QCH=OFF $(module_opts "$name") &&
    "$CMAKE" --build "$BUILD_ROOT/$name" --target install -j"$JOBS"
    echo "RESULT=$?"
  } > "$log" 2>&1
}

wave() {
  echo "--- wave: $* ---"
  for n in "$@"; do
    build_one "$n" &
  done
  wait
  failed=""
  for n in "$@"; do
    if ! grep -q "RESULT=0$" "$LOG_DIR/$n.log" 2>/dev/null; then
      failed="$failed $n"
    fi
  done
  if [ -n "$failed" ]; then
    echo "FAILED:$failed"
    return 1
  fi
  echo "wave ok: $*"
}

if [ $# -gt 0 ]; then
  wave "$@"
  exit $?
fi

wave kcompletion kservice kwindowsystem kdbusaddons kpty kauth solid sonnet attica
wave kjobwidgets kglobalaccel kpackage ktextwidgets
wave kio knewstuff knotifyconfig
wave kparts

echo "kf6 konsole dependency layer installed into $KF6_PREFIX"
