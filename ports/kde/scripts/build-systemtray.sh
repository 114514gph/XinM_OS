#!/bin/sh
# Build and install the native Plasma system tray:
#   - org.kde.plasma.systemtray        (panel container applet)
#   - org.kde.plasma.private.systemtray (tray model / SNI host)
#   - org.kde.plasma.private.systemtray QML plug-in
#   - statusnotifierwatcher             (kded module / StatusNotifierWatcher)
#
# The plasma-workspace build tree must already be configured (it is the same
# tree that builds plasmashell). Usage: ./scripts/build-systemtray.sh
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

# KSortFilterProxyModel in this version binds loop when filterRowCallback
# reads the proxy's own sourceModel property. Apply the tracked patch once;
# the session and the installed plasmoid both use this source tree.
SYSTEMTRAY_QML="$ROOT/third_party/plasma-workspace/applets/systemtray/package/contents/ui/main.qml"
SYSTEMTRAY_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-model.patch"
if [ -f "$SYSTEMTRAY_QML" ] && ! grep -q "root.trayModel" "$SYSTEMTRAY_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$SYSTEMTRAY_PATCH"
fi

# QML cannot marshal a KJob* argument unless KJob is registered as a QML type
# (this port does not ship that module), which made
# Plasmoid.showStatusNotifierContextMenu invisible and every right click on an
# SNI item with a DBusMenu a no-op. Change the parameter to QObject*.
SYSTEMTRAY_H="$ROOT/third_party/plasma-workspace/applets/systemtray/systemtray.h"
CONTEXT_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-context-menu.patch"
if [ -f "$SYSTEMTRAY_H" ] && grep -q 'showStatusNotifierContextMenu(KJob \*job' "$SYSTEMTRAY_H"; then
  patch -p1 -d "$ROOT/third_party" < "$CONTEXT_PATCH"
fi

# A ContextMenu job can outlive the tray delegate that started it: the model
# rebuilds its items whenever a StatusNotifierItem comes or goes, and the late
# job.finished callback then resolved the attached Plasmoid property to the
# bare type object, which surfaced as
# "TypeError: Property 'showStatusNotifierContextMenu' ... is not a function".
# Resolve the containment once per delegate and drop callbacks whose icon is
# already gone (the C++ side has the same guard).
SYSTEMTRAY_SNI_QML="$ROOT/third_party/plasma-workspace/applets/systemtray/package/contents/ui/items/StatusNotifierItem.qml"
STALE_JOB_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-stale-job.patch"
if [ -f "$SYSTEMTRAY_SNI_QML" ] && ! grep -q "trayPlasmoid" "$SYSTEMTRAY_SNI_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$STALE_JOB_PATCH"
fi

# The expander popup ("Status and Notifications") was a fixed 24x24 gridUnit
# square: with one hidden entry (cellWidth = availableWidth / columns) that
# is a 444x452 dark board holding a single row. Size the hidden-items page
# from the real grid (one column for a single entry, two otherwise) and keep
# the upstream square only while an applet page is shown.
EXPANDER_QML="$ROOT/third_party/plasma-workspace/applets/systemtray/package/contents/ui/ExpandedRepresentation.qml"
COMPACT_EXPANDER_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-compact-expander.patch"
if [ -f "$EXPANDER_QML" ] && ! grep -q "hiddenWantedWidth" "$EXPANDER_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$COMPACT_EXPANDER_PATCH"
fi

# PlasmoidPopupsContainer.qml evaluated activeApplet.fullRepresentationItem
# .header/.footer on the bindings for mergeHeadings/mergeFooters; when a
# popup closes and activeApplet becomes null mid-rebind, QML logged
# "TypeError: Cannot read property 'visible' of null" (observed 3 times when
# the new Clipboard Barcode/Edit flow closed and reopened the tray popup).
# Null-guard the chain before dereferencing it.
POPUPS_QML="$ROOT/third_party/plasma-workspace/applets/systemtray/package/contents/ui/PlasmoidPopupsContainer.qml"
POPUPS_NULL_GUARD_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-popups-null-guard.patch"
if [ -f "$POPUPS_QML" ] && ! grep -q '!!activeApplet.fullRepresentationItem.header' "$POPUPS_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$POPUPS_NULL_GUARD_PATCH"
fi

# ConfigEntries.qml (System Tray Settings -> Entries) bound its
# KSortFilterProxyModel.sourceModel straight to the attached
# Plasmoid.configSystemTrayModel. With Qt 6.8 that raised
# "KSortFilterProxyModel: Binding loop detected for property sourceModel"
# while the page was being created. Resolve the model once into a property of
# the page (same pattern as root.trayModel in main.qml) and bind to that.
CONFIG_ENTRIES_QML="$ROOT/third_party/plasma-workspace/applets/systemtray/package/contents/ui/ConfigEntries.qml"
CONFIG_ENTRIES_PATCH="$ROOT/patches/plasma-workspace-xinm-systemtray-config-entries.patch"
if [ -f "$CONFIG_ENTRIES_QML" ] && ! grep -q "iconsPage.configSystemTrayModel" "$CONFIG_ENTRIES_QML"; then
  patch -p1 -d "$ROOT/third_party" < "$CONFIG_ENTRIES_PATCH"
fi

export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:$KF6_PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$KF6_PREFIX/bin:$PATH"

ninja -C "$BUILD_DIR" \
  org.kde.plasma.private.systemtray \
  org.kde.plasma.systemtray \
  statusnotifierwatcher \
  bin/org/kde/plasma/private/systemtray/libsystemtrayplugin.so

# Use each subdirectory's generated install script rather than `ninja install`:
# the global install target also builds unrelated Wayland helpers that need
# wayland-scanner, which this host does not carry.
for d in applets/systemtray applets/systemtray/container statusnotifierwatcher; do
  "$CMAKE" -DCMAKE_INSTALL_PREFIX="$KF6_PREFIX" -P "$BUILD_DIR/$d/cmake_install.cmake"
done
echo "installed systemtray applets + watcher into $KF6_PREFIX"
