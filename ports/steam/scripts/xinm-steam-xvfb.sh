#!/usr/bin/env bash
# Headless verification session for the Steam client.
#
# Boots a private Xvfb, runs a window manager so the Steam window can be
# mapped/focused, starts Steam through xinm-steam-run.sh, waits for the window
# to appear, and stores a screenshot + window dump for the docs.
set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PORT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
DISPLAY_NUM=${XINM_STEAM_DISPLAY:-:108}
SCREEN=${XINM_STEAM_SCREEN:-1920x1080x24}
OUT_DIR=${XINM_STEAM_OUT:-/tmp}
WAIT_SECS=${XINM_STEAM_WAIT:-900}

export DISPLAY="$DISPLAY_NUM"
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/tmp/xinm-steam-runtime}
mkdir -p "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

cleanup() {
  [ -n "${STEAM_PID:-}" ] && kill "$STEAM_PID" 2>/dev/null
  # The RT3 client keeps running behind its supervisor; clear the client,
  # its CEF children and the pressure-vessel containers.
  pkill -f "steamrt64/steam" 2>/dev/null || true
  pkill -f "steamwebhelper" 2>/dev/null || true
  pkill -f "steam-runtime-tools-0/srt-" 2>/dev/null || true
  [ -n "${WM_PID:-}" ] && kill "$WM_PID" 2>/dev/null
  [ -n "${DBUS_PID:-}" ] && kill "$DBUS_PID" 2>/dev/null
  [ -n "${XVFB_PID:-}" ] && kill "$XVFB_PID" 2>/dev/null
}
trap cleanup EXIT

Xvfb "$DISPLAY_NUM" -screen 0 "$SCREEN" -nolisten tcp > "$OUT_DIR/xinm-steam-xvfb.log" 2>&1 &
XVFB_PID=$!
sleep 2

if command -v dbus-launch >/dev/null 2>&1; then
  eval "$(dbus-launch --sh-syntax)"
  DBUS_PID=${DBUS_SESSION_BUS_PID:-}
fi

if command -v openbox >/dev/null 2>&1; then
  openbox > "$OUT_DIR/xinm-steam-openbox.log" 2>&1 &
  WM_PID=$!
  sleep 1
fi

"$SCRIPT_DIR/xinm-steam-run.sh" > "$OUT_DIR/xinm-steam-stdout.log" 2>&1 &
STEAM_PID=$!

deadline=$(( $(date +%s) + WAIT_SECS ))
window=""
while [ "$(date +%s)" -lt "$deadline" ]; do
  # The RT3 client's login page names itself "Sign in to Steam"; helper
  # surfaces (Xvfb test pattern, clipboard) would match a bare class search.
  window=$(xdotool search --name "Sign in to Steam" 2>/dev/null | head -1 || true)
  [ -n "$window" ] && break
  window=$(xdotool search --class -i steam 2>/dev/null | head -1 || true)
  [ -n "$window" ] && break
  sleep 3
done

sleep 10
xdotool search --class -i steam > "$OUT_DIR/xinm-steam-windows.txt" 2>/dev/null || true
if [ -n "$window" ]; then
  xdotool windowactivate --sync "$window" 2>/dev/null || true
  sleep 3
fi
import -window root "$OUT_DIR/xinm-steam-login.png" 2>/dev/null || \
  xwd -root -silent | convert xwd:- "$OUT_DIR/xinm-steam-login.png"

printf 'window=%s\n' "${window:-none}" > "$OUT_DIR/xinm-steam-result.txt"
xwininfo -root -tree >> "$OUT_DIR/xinm-steam-result.txt" 2>&1 || true
echo "screenshot: $OUT_DIR/xinm-steam-login.png"
