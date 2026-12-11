#!/usr/bin/env bash
# Launch the Steam client inside an XinM session.
#
# Why qemu: this kernel exposes the i386 `futex` syscall only through the
# int-0x80 entry; glibc 2.35 (i386) issues it through __kernel_vsyscall and
# every 32-bit threaded program aborts with "The futex facility returned an
# unexpected error code". qemu-i386 emulates the syscall layer, so the 32-bit
# Steam supervisor runs while its 64-bit steamwebhelper stays native.
set -uo pipefail

STEAM_CONFIG=${STEAMCONFIG:-$HOME/.steam}
STEAM_DIR=${STEAMDIR:-$STEAM_CONFIG/debian-installation}
STEAM_BIN=${STEAM_BIN:-$STEAM_DIR/ubuntu12_32/steam}
QEMU_I386=${QEMU_I386:-/usr/bin/qemu-i386}

export DISPLAY=${DISPLAY:-:107}
export HOME
export STEAMCONFIG="$STEAM_CONFIG"
export STEAMDIR="$STEAM_DIR"
export STEAM_RUNTIME=${STEAM_RUNTIME:-0}
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
export MESA_GL_VERSION_OVERRIDE=${MESA_GL_VERSION_OVERRIDE:-4.5}
export MESA_GLSL_VERSION_OVERRIDE=${MESA_GLSL_VERSION_OVERRIDE:-450}
export QT_QPA_PLATFORM=xcb
export SDL_VIDEODRIVER=x11
export STEAM_DISABLE_CEF_GPU=1

LOG=${XINM_STEAM_LOG:-/tmp/xinm-steam.log}
mkdir -p "$(dirname "$LOG")" "$STEAM_DIR"

if [ ! -x "$STEAM_BIN" ]; then
  echo "xinm-steam: $STEAM_BIN missing; run scripts/xinm-steam-bootstrap.sh first" >&2
  exit 127
fi
if [ ! -x "$QEMU_I386" ]; then
  echo "xinm-steam: $QEMU_I386 missing; install qemu-user" >&2
  exit 127
fi

printf '%s xinm-steam-run: DISPLAY=%s STEAM_RUNTIME=%s args=%s\n' \
  "$(date -Is)" "$DISPLAY" "$STEAM_RUNTIME" "$*" >> "$LOG"

cd "$STEAM_DIR/ubuntu12_32" || exit 1
exec "$QEMU_I386" "$STEAM_BIN" \
  -cef-disable-gpu \
  -cef-disable-gpu-compositing \
  -cef-disable-sandbox \
  "$@" >> "$LOG" 2>&1
