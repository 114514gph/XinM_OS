#!/bin/bash
# Build and install KF6 Prison (the barcode generator/quick item used by the
# Clipboard applet's BarcodePage) with libdmtx and ZXing enabled so Data
# Matrix, PDF417 and EAN-13 codes actually render instead of silently keeping
# the previously shown QR code.
#
# The upstream build in this port previously ran without libdmtx-dev, which
# left HAVE_DMTX=0: Prison::Barcode::create(DataMatrix) returned nullopt and
# BarcodePage kept showing the old QR image even though the applet config
# stored barcodeType=DataMatrix. Without ZXing-cpp Prison left HAVE_ZXING=0,
# so PDF417 and EAN13 were unsupported by the library. libqrencode is required
# for QR codes, libdmtx for Data Matrix, and ZXing-cpp (1.2+) for PDF417 and
# EAN-13; all are build-time headers + runtime .so files.
#
# Host prerequisites (the host /usr resets between rounds):
#   sudo apt-get install libdmtx-dev libqrencode-dev libzxingcore-dev \
#       libdmtx0b libqrencode4 libzxingcore1
# Everything is installed into the kf6-install prefix, never /usr.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
SRC="$ROOT/third_party/prison"
BUILD="$ROOT/build-persist/prison-build"
CMAKE="$ROOT/host-build/tools/cmake-3.31.6-linux-x86_64/bin/cmake"
JOBS="${JOBS:-$(nproc)}"

missing=0
for header in /usr/include/dmtx.h /usr/include/qrencode.h /usr/include/ZXing/MultiFormatWriter.h; do
    if [ ! -f "$header" ]; then
        echo "missing header: $header -> apt-get install libdmtx-dev libqrencode-dev libzxingcore-dev" >&2
        missing=$((missing + 1))
    fi
done
[ -f "$SRC/CMakeLists.txt" ] || {
    echo "missing source: $SRC -> run scripts/fetch.sh" >&2
    missing=$((missing + 1))
}
[ -x "$CMAKE" ] || {
    echo "missing cmake: $CMAKE" >&2
    missing=$((missing + 1))
}
[ "$missing" -eq 0 ] || exit 1

export LD_LIBRARY_PATH="$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$QT/bin:$PREFIX/bin:$PATH"

"$CMAKE" -S "$SRC" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$PREFIX" \
    -DCMAKE_PREFIX_PATH="$PREFIX;$QT" \
    -DBUILD_TESTING=OFF \
    -DBUILD_QCH=OFF \
    -DWITH_MULTIMEDIA=OFF \
    -DWITH_QUICK=ON

CONFIG_H=$(find "$BUILD" -maxdepth 4 -name config-prison.h -print -quit 2>/dev/null || true)
if [ -z "$CONFIG_H" ] || ! grep -q '^#define HAVE_DMTX 1$' "$CONFIG_H"; then
    echo "Prison configured without libdmtx (HAVE_DMTX != 1); Data Matrix would stay broken" >&2
    exit 1
fi
if ! grep -q '^#define HAVE_ZXING 1$' "$CONFIG_H"; then
    echo "Prison configured without ZXing-cpp (HAVE_ZXING != 1); PDF417/EAN-13 would stay broken" >&2
    exit 1
fi

ninja -C "$BUILD" -j "$JOBS" install

LIB="$PREFIX/lib/x86_64-linux-gnu/libKF6Prison.so.6"
QUICK="$PREFIX/lib/x86_64-linux-gnu/qml/org/kde/prison/libprisonquickplugin.so"
test -e "$LIB"
test -f "$QUICK"

for target in "$LIB" "$QUICK"; do
    unresolved=$(ldd "$target" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')
    if [ -n "$unresolved" ]; then
        echo "$(basename "$target") has unresolved libraries: $unresolved" >&2
        exit 1
    fi
done
if ! ldd "$LIB" 2>/dev/null | grep -q 'libdmtx\.so'; then
    echo "$(basename "$LIB") is not linked against libdmtx.so" >&2
    exit 1
fi
if ! ldd "$LIB" 2>/dev/null | grep -q 'libqrencode\.so'; then
    echo "$(basename "$LIB") is not linked against libqrencode.so" >&2
    exit 1
fi
if ! ldd "$LIB" 2>/dev/null | grep -q 'libZXing\.so'; then
    echo "$(basename "$LIB") is not linked against libZXing.so" >&2
    exit 1
fi

echo "prison installed: $LIB HAVE_DMTX=1 HAVE_ZXING=1"
echo "prison quick plugin: $QUICK"