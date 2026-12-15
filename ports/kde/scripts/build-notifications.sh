#!/bin/sh
# Build and install the Plasma notification applet:
#   - org.kde.plasma.notifications              (C++ applet plug-in)
#   - org.kde.plasma.notifications              (QML package)
#   - libnotificationmanager.so.6               (the plug-in links against it)
#
# Without the plug-in the tray item fails with
#   module "org.kde.plasma.private.notifications" is not installed
# because that QML module is registered by the plug-in at load time, and
# plasmashell never becomes the org.freedesktop.Notifications server.
#
# The applet also has two null dereferences that only show up in a session
# where the plasmoid is registered late or torn down (see the tracked QML
# patch). Usage: ./scripts/build-notifications.sh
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

# Guard the null plasmoid / containment accesses so a late or missing
# registration cannot throw during startup or teardown.
GLOBALS_QML="$ROOT/third_party/plasma-workspace/applets/notifications/package/contents/ui/global/Globals.qml"
GLOBALS_PATCH="$ROOT/patches/plasma-workspace-xinm-notifications-globals-guards.patch"
if [ -f "$GLOBALS_QML" ] && ! grep -q "!plasmoid.containment" "$GLOBALS_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$GLOBALS_PATCH"
fi

# The toast body bound its width to ScrollView.contentItem.width, which is
# derived from the label itself, so every incoming notification logged
#   QML Body: Binding loop detected for property "width"
DELEGATE_QML="$ROOT/third_party/plasma-workspace/applets/notifications/package/contents/ui/delegates/DelegatePopup.qml"
DELEGATE_PATCH="$ROOT/patches/plasma-workspace-xinm-notifications-toast-width.patch"
if [ -f "$DELEGATE_QML" ] && ! grep -q "width: scroll.width" "$DELEGATE_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$DELEGATE_PATCH"
fi

export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:$KF6_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$KF6_PREFIX/bin:$PATH"

ninja -C "$BUILD_DIR" org.kde.plasma.notifications.so bin/libnotificationmanager.so.1

# Per-subdirectory install scripts again: the global install target drags in
# unrelated Wayland helpers that need wayland-scanner at install time.
"$CMAKE" -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" -P "$BUILD_DIR/applets/notifications/cmake_install.cmake"
install -m755 "$BUILD_DIR/bin/libnotificationmanager.so.6.2.91" \
  "$KF6_PREFIX/lib/x86_64-linux-gnu/libnotificationmanager.so.6.2.91"
for link in libnotificationmanager.so.1 libnotificationmanager.so; do
  [ -e "$KF6_PREFIX/lib/x86_64-linux-gnu/$link" ] || \
    ln -s libnotificationmanager.so.6.2.91 "$KF6_PREFIX/lib/x86_64-linux-gnu/$link"
done

PLUGIN="$KF6_PREFIX/lib/x86_64-linux-gnu/plugins/plasma/applets/org.kde.plasma.notifications.so"
PKG="$KF6_PREFIX/share/plasma/plasmoids/org.kde.plasma.notifications"
if [ ! -f "$PLUGIN" ]; then
  echo "applet plug-in was not installed: $PLUGIN" >&2
  exit 1
fi
# The registration URI is a local `const char[]`, which g++ materialises with
# inline movabs stores instead of a rodata literal, so the text cannot be
# grepped out of the binary. PW::LibNotificationManager is an OBJECT library in
# this tree (its code lands inside the plug-in, there is no NEEDED entry for
# it), so the meaningful check is that no dependency is left unresolved: a
# half-installed prefix used to leave the plug-in pointing at stale libraries.
if LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:$KF6_PREFIX/lib" \
        ldd "$PLUGIN" | grep -q "not found"; then
  echo "installed plug-in has unresolved libraries:" >&2
  LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:$KF6_PREFIX/lib" ldd "$PLUGIN" | grep "not found" >&2
  exit 1
fi
if ! grep -q "!plasmoid.containment" "$PKG/contents/ui/global/Globals.qml"; then
  echo "installed QML package still carries the unguarded Globals.qml" >&2
  exit 1
fi
if ! grep -q "width: scroll.width" "$PKG/contents/ui/delegates/DelegatePopup.qml"; then
  echo "installed QML package still carries the looping toast width" >&2
  exit 1
fi
echo "installed notifications applet into $KF6_PREFIX"