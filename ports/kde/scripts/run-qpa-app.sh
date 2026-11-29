#!/bin/sh
# Run an already-built host KDE/Qt application on the XinM QPA software
# surface and save the composited frame as PNG.
#
#   scripts/run-qpa-app.sh <binary> <window-w> <window-h> <out.png> [script]
#
# The QPA plug-in always renders a 1920x1080 surface; the top-left <window-w>x
# <window-h> region is cropped out of it because the plug-in maps the single
# top-level window to the surface origin.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
QT_PREFIX=${QT_PREFIX:-$ROOT/host-build/qt-official}
KF6_PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
BIN=$1
W=${2:-900}
H=${3:-560}
OUT=$4
SCRIPT=${5:-}

export LD_LIBRARY_PATH="$QT_PREFIX/lib:$KF6_PREFIX/lib/x86_64-linux-gnu:/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$ROOT/host-build/qpa:$QT_PREFIX/plugins"
export QT_QPA_PLATFORM_PLUGIN_PATH="$ROOT/host-build/qpa"
export QT_QPA_PLATFORM=xinm
export QT_QPA_FONTDIR="$QT_PREFIX/lib/fonts"
export QT_QPA_HEADLESS=1
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp/xinm-run}
mkdir -p "$XDG_RUNTIME_DIR"
if [ -n "$SCRIPT" ]; then
  export XINM_QPA_SCRIPT=$SCRIPT
else
  unset XINM_QPA_SCRIPT || true
fi

rm -f /tmp/xinm-qpa-last.ppm
timeout 40 "$BIN" > /tmp/qpa-app.log 2>&1 || true
if [ ! -f /tmp/xinm-qpa-last.ppm ]; then
  echo "no frame produced; see /tmp/qpa-app.log" >&2
  exit 1
fi
python3 - "$OUT" "$W" "$H" <<'PY'
import sys
from PIL import Image
out, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
im = Image.open('/tmp/xinm-qpa-last.ppm')
im.crop((0, 0, w, h)).save(out)
print('wrote', out, im.size)
PY
