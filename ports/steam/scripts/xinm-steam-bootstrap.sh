#!/usr/bin/env bash
# First-run bootstrap of the Steam client inside XinM_OS.
#
# Two cases:
#  * steamrt64/steam already exists (Valve's 64-bit payload unpacked by an
#    earlier run): the client bootstraps itself natively — it fetches the
#    `steam_client_steamrt64` manifest, extracts ~1.1 GB into package/tmp,
#    installs and verifies it, then shows the sign-in page.
#  * only the 32-bit supervisor exists (fresh steam-installer): Valve only
#    ships the payload inside the 32-bit bootstrapper, so that has to run once
#    under qemu-i386 (this kernel cannot run 32-bit threads natively, see
#    xinm-steam-run.sh). After it extracts steamrt64, later runs are native.
#
# Usage: DISPLAY=:107 bash scripts/xinm-steam-bootstrap.sh
set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
STEAM_CONFIG=${STEAMCONFIG:-$HOME/.steam}
STEAM_DIR=${STEAMDIR:-$STEAM_CONFIG/debian-installation}
SRC_BIN=${STEAM_SRC_BIN:-/usr/lib/games/steam/steam}
QEMU_I386=${QEMU_I386:-/usr/bin/qemu-i386}
LOG=${XINM_STEAM_LOG:-/tmp/xinm-steam-bootstrap.log}

mkdir -p "$STEAM_DIR" "$STEAM_CONFIG"
# Keep the conventional ~/.steam anchors the client expects.
ln -sfn "$STEAM_DIR" "$STEAM_CONFIG/steam"
ln -sfn "$STEAM_DIR" "$STEAM_CONFIG/root"

if [ -f "$STEAM_DIR/package/steam_client_steamrt64.installed" ]; then
  printf 'bootstrap: client already installed at %s\n' "$STEAM_DIR"
  exit 0
fi

if [ -x "$STEAM_DIR/steamrt64/steam" ]; then
  printf '%s bootstrap: native RT3 first run\n' "$(date -Is)" >> "$LOG"
  exec "$SCRIPT_DIR/xinm-steam-run.sh" "$@" >> "$LOG" 2>&1
fi

printf '%s bootstrap: no RT3 payload yet, 32-bit supervisor under qemu\n' \
  "$(date -Is)" >> "$LOG"
mkdir -p "$STEAM_DIR/ubuntu12_32"
if [ ! -x "$STEAM_DIR/ubuntu12_32/steam" ]; then
  if [ ! -x "$SRC_BIN" ]; then
    printf 'bootstrap: %s missing; install steam-installer first\n' "$SRC_BIN" >&2
    exit 127
  fi
  install -m 0755 "$SRC_BIN" "$STEAM_DIR/ubuntu12_32/steam"
fi
if [ ! -x "$QEMU_I386" ]; then
  printf 'bootstrap: %s missing; install qemu-user first\n' "$QEMU_I386" >&2
  exit 127
fi

cd "$STEAM_DIR/ubuntu12_32" || exit 1
exec "$QEMU_I386" ./steam \
  -cef-disable-gpu \
  -cef-disable-gpu-compositing \
  -cef-disable-sandbox \
  "$@" >> "$LOG" 2>&1
