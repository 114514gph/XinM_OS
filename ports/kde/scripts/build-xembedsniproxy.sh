#!/bin/bash
# Build and install xembedsniproxy, the XEmbed -> StatusNotifierItem bridge.
#
# The Plasma 6 tray only speaks SNI. Legacy applications (Qt5 XEmbed tray,
# GTK2, xchat, pidgin, tuxguitar, ...) still dock into _NET_SYSTEM_TRAY_S0;
# without this bridge their icons never reach org.kde.plasma.systemtray.
#
# The build tree is already configured. If CMake reports missing XCB libs,
# install the development packages listed below (Ubuntu package names).
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PREFIX="${PREFIX:-$ROOT/host-build/kf6-install}"
QT="${QT:-$ROOT/host-build/qt-official}"
BUILD="${BUILD:-$ROOT/build-persist/plasma-workspace}"

APT_DEPS="libxcb-xfixes0-dev libxcb-damage0-dev libxcb-composite0-dev \
libxcb-randr0-dev libxcb-shm0-dev libxcb-util0-dev libxcb-image0-dev \
libxtst-dev libx11-xcb-dev libxcb-res0"

if [ ! -f "$BUILD/build.ninja" ]; then
    echo "missing configured build tree: $BUILD" >&2
    echo "configure plasma-workspace first (see README/build-plasma.sh)" >&2
    exit 1
fi

# Plasma 6.2 sends org.kde.StatusNotifierItem.ProvideXdgActivationToken right
# before Activate; the 6.2.91 adaptor XML here does not declare it, so every
# activation logs a D-Bus error. Apply the tracked patch once.
SNI_XML="$ROOT/third_party/plasma-workspace/xembed-sni-proxy/org.kde.StatusNotifierItem.xml"
XEMBED_PATCH="$ROOT/patches/plasma-workspace-xinm-xembedsniproxy-activation-token.patch"
if [ -f "$SNI_XML" ] && ! grep -q "ProvideXdgActivationToken" "$SNI_XML"; then
    patch -p1 -d "$ROOT/third_party" < "$XEMBED_PATCH"
fi

# The tray sends Scroll("Vertical"/"Horizontal") with a capital letter, but
# 6.2.91 compared against a lowercase literal, so every wheel step went to the
# horizontal branch and legacy clients scrolled sideways. The same patch makes
# the injected wheel event carry the pointer position instead of 0,0. Apply
# once.
SNI_CPP="$ROOT/third_party/plasma-workspace/xembed-sni-proxy/sniproxy.cpp"
SCROLL_PATCH="$ROOT/patches/plasma-workspace-xinm-xembedsniproxy-scroll.patch"
if [ -f "$SNI_CPP" ] && grep -q 'orientation == QLatin1String("vertical")' "$SNI_CPP"; then
    patch -p1 -d "$ROOT/third_party" < "$SCROLL_PATCH"
fi

export LD_LIBRARY_PATH="$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
ninja -C "$BUILD" xembedsniproxy

# Install only this subdirectory. A global `ninja install` also builds the
# Wayland helpers, which need wayland-scanner and are not part of this port.
cmake -P "$BUILD/xembed-sni-proxy/cmake_install.cmake"

if [ ! -x "$PREFIX/bin/xembedsniproxy" ]; then
    echo "install did not produce $PREFIX/bin/xembedsniproxy" >&2
    exit 1
fi

# xembedsniproxy.desktop is installed to etc/xdg/autostart, but this session
# starts the proxy explicitly after the watcher is ready (see
# xinm-plasma-session.sh). Keep the file executable-safe and report its path.
DESKTOP="$PREFIX/etc/xdg/autostart/xembedsniproxy.desktop"
[ -f "$DESKTOP" ] && chmod 644 "$DESKTOP"

echo "installed $PREFIX/bin/xembedsniproxy ($(stat -c %s "$PREFIX/bin/xembedsniproxy") bytes)"
if ! ldd "$PREFIX/bin/xembedsniproxy" 2>/dev/null | grep -q 'not found'; then
    echo "runtime libraries: OK"
else
    echo "runtime libraries missing; install: $APT_DEPS" >&2
    ldd "$PREFIX/bin/xembedsniproxy" | grep 'not found' >&2 || true
    exit 1
fi
