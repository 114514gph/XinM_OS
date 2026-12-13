#!/usr/bin/env bash
# Launch the official Steam client inside an XinM session.
#
# The client ships two payloads: the legacy 32-bit `ubuntu12_32/steam`
# supervisor and the 64-bit SteamRT3 client (`steamrt64/steam`). Upstream
# `steam.sh` already supports the RT3 client as an official opt-in through
# `STEAM_FORCE_CLIENT=steamrt64`; when that marker is present it execs the
# 64-bit binary directly, so no 32-bit supervisor and no emulator are needed.
#
# This host cannot run 32-bit threaded programs natively (the kernel only
# exposes i386 `futex` through int 0x80, while glibc calls it via
# __kernel_vsyscall), so the RT3 path is the supported one here. The legacy
# qemu-i386 bootstrap path is kept only as a diagnostic fallback.
set -uo pipefail

STEAM_CONFIG=${STEAMCONFIG:-$HOME/.steam}
STEAM_DIR=${STEAMDIR:-$STEAM_CONFIG/debian-installation}
RT3_BIN=$STEAM_DIR/steamrt64/steam
LEGACY_BIN=$STEAM_DIR/ubuntu12_32/steam
STEAM_SH=$STEAM_DIR/steam.sh
QEMU_I386=${QEMU_I386:-/usr/bin/qemu-i386}

export DISPLAY=${DISPLAY:-:107}
export HOME
export STEAMCONFIG="$STEAM_CONFIG"
export STEAMDIR="$STEAM_DIR"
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

# Steam probes Vulkan with the 32-bit `ubuntu12_32/vulkandriverquery` helper.
# That helper aborts on this host for the same reason every other threaded
# i386 binary does (i386 futex is only reachable through int 0x80, see the
# header comment), and the kernel then writes a core file into the Steam
# directory. The client UI is unaffected — the sign-in page stays up before
# and after the abort — so keep the tree clean instead of collecting dumps.
ulimit -c 0 2>/dev/null || true

# The client runs inside pressure-vessel. Inheriting the Plasma prefix's
# LD_LIBRARY_PATH/QT_PLUGIN_PATH makes the container resolve host Qt/KDE
# libraries instead of its own runtime and the re-exec silently dies, so
# start from a clean loader environment.
unset LD_LIBRARY_PATH QT_PLUGIN_PATH QML2_IMPORT_PATH QT_QUICK_BACKEND QSG_RHI_BACKEND XDG_DATA_DIRS

printf '%s xinm-steam-run: DISPLAY=%s args=%s\n' \
  "$(date -Is)" "$DISPLAY" "$*" >> "$LOG"

# This host keeps $HOME on a FUSE filesystem (hpvs_fs). pressure-vessel takes
# an exclusive lock on steamrt64/pv-runtime/steam-runtime-steamrt/var/.ref and
# F_SETLKW on that inode never returns (the wrapper sits in fuse_setlk in
# D state, so the container never starts and the client looks dead). Repoint
# that lock file at the local overlay; the runtime itself stays in place.
PV_VAR="$STEAM_DIR/steamrt64/pv-runtime/steam-runtime-steamrt/var"
PV_REF_LOCAL=${XINM_STEAM_PV_REF:-/tmp/xinm-steam-pv-ref}
if [ -d "$PV_VAR" ]; then
  mkdir -p "$(dirname "$PV_REF_LOCAL")"
  [ -e "$PV_REF_LOCAL" ] || : > "$PV_REF_LOCAL"
  if [ ! -L "$PV_VAR/.ref" ]; then
    if [ -e "$PV_VAR/.ref" ]; then
      mv -f "$PV_VAR/.ref" "$PV_REF_LOCAL" 2>/dev/null || true
    fi
    ln -sfn "$PV_REF_LOCAL" "$PV_VAR/.ref" 2>/dev/null || true
  fi
  printf '%s xinm-steam-run: pv ref -> %s\n' "$(date -Is)" "$(readlink -f "$PV_VAR/.ref" 2>/dev/null)" >> "$LOG"
fi

if [ -x "$RT3_BIN" ] && [ -f "$STEAM_SH" ]; then
  # Official opt-in for the 64-bit client; steam.sh unsets STEAM_RUNTIME and
  # runs steamrt64/steam natively.
  export STEAM_FORCE_CLIENT=steamrt64
  printf '%s xinm-steam-run: native SteamRT3 client (%s)\n' "$(date -Is)" "$RT3_BIN" >> "$LOG"
  cd "$STEAM_DIR" || exit 1
  exec bash "$STEAM_SH" "$@" >> "$LOG" 2>&1
fi

echo "xinm-steam: steamrt64 client missing; falling back to the 32-bit supervisor" >&2
printf '%s xinm-steam-run: FALLBACK 32-bit supervisor under qemu\n' "$(date -Is)" >> "$LOG"

if [ ! -x "$LEGACY_BIN" ]; then
  echo "xinm-steam: $LEGACY_BIN missing; run scripts/xinm-steam-bootstrap.sh first" >&2
  exit 127
fi
if [ ! -x "$QEMU_I386" ]; then
  echo "xinm-steam: $QEMU_I386 missing; install qemu-user" >&2
  exit 127
fi

export STEAM_RUNTIME=${STEAM_RUNTIME:-0}
cd "$STEAM_DIR/ubuntu12_32" || exit 1
exec "$QEMU_I386" "$LEGACY_BIN" \
  -cef-disable-gpu \
  -cef-disable-gpu-compositing \
  -cef-disable-sandbox \
  "$@" >> "$LOG" 2>&1
