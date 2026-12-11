#!/usr/bin/env bash
# First-run bootstrap of the Steam client inside XinM_OS.
#
# Copies Valve's bootstrapper into the Steam home, then runs it under
# qemu-i386 so the 32-bit updater can use futex (see xinm-steam-run.sh for the
# kernel detail). The updater downloads ~370 MB into
# ~/.steam/debian-installation and leaves a complete client behind.
set -uo pipefail

STEAM_CONFIG=${STEAMCONFIG:-$HOME/.steam}
STEAM_DIR=${STEAMDIR:-$STEAM_CONFIG/debian-installation}
SRC_BIN=${STEAM_SRC_BIN:-/usr/lib/games/steam/steam}
QEMU_I386=${QEMU_I386:-/usr/bin/qemu-i386}
LOG=${XINM_STEAM_LOG:-/tmp/xinm-steam-bootstrap.log}

mkdir -p "$STEAM_DIR/ubuntu12_32"
if [ ! -x "$STEAM_DIR/ubuntu12_32/steam" ]; then
  install -m 0755 "$SRC_BIN" "$STEAM_DIR/ubuntu12_32/steam"
fi
ln -sfn "$STEAM_DIR" "$STEAM_CONFIG/steam"
ln -sfn "$STEAM_DIR" "$STEAM_CONFIG/root"

cd "$STEAM_DIR/ubuntu12_32" || exit 1
printf '%s bootstrap: qemu=%s bin=%s\n' "$(date -Is)" "$QEMU_I386" "$STEAM_DIR/ubuntu12_32/steam" >> "$LOG"
exec "$QEMU_I386" ./steam \
  -cef-disable-gpu \
  -cef-disable-gpu-compositing \
  -cef-disable-sandbox \
  "$@" >> "$LOG" 2>&1
