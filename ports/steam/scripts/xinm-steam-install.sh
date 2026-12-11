#!/usr/bin/env bash
# XinM_OS Steam integration installer.
#
# Installs the official Steam for Linux client (Ubuntu package), the 32-bit
# graphics stack it needs, a window manager for the Xvfb session, and the XinM
# Fluent Steam icon + desktop entries so the client shows up in kickoff.
#
# Usage: bash scripts/xinm-steam-install.sh
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PORT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
XINM_OS_ROOT=$(cd "$PORT_ROOT/../.." && pwd)
KDE_PREFIX=${XINM_KDE_PREFIX:-$XINM_OS_ROOT/ports/kde/host-build/kf6-install}
DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}

say() { printf '[xinm-steam] %s\n' "$*"; }

if [ "$(id -u)" -eq 0 ]; then
  SUDO=""
else
  SUDO="sudo -n"
fi

say "1/5 enabling i386 architecture"
if ! dpkg --print-foreign-architectures | grep -qx i386; then
  $SUDO dpkg --add-architecture i386
fi

say "2/5 installing Steam client and 32-bit runtime"
export DEBIAN_FRONTEND=noninteractive
$SUDO apt-get update -qq
$SUDO apt-get install -y --no-install-recommends --no-upgrade \
  steam-installer \
  openbox \
  libgl1-mesa-dri:i386 \
  libglx-mesa0:i386 \
  libegl-mesa0:i386 \
  libvulkan1:i386 \
  mesa-vulkan-drivers:i386 \
  libgtk-3-0:i386 \
  libnss3:i386 \
  libxss1:i386 \
  libxtst6:i386 \
  fonts-wqy-microhei

say "3/5 installing XinM Fluent Steam icon"
install -d "$KDE_PREFIX/share/icons/XinM/scalable/apps" \
           "$DATA_HOME/icons/hicolor/scalable/apps" \
           "$DATA_HOME/icons/hicolor/256x256/apps"
install -m 0644 "$PORT_ROOT/assets/steam.svg" "$KDE_PREFIX/share/icons/XinM/scalable/apps/steam.svg"
install -m 0644 "$PORT_ROOT/assets/steam.svg" "$DATA_HOME/icons/hicolor/scalable/apps/steam.svg"
if command -v rsvg-convert >/dev/null 2>&1; then
  rsvg-convert -w 256 -h 256 "$PORT_ROOT/assets/steam.svg" > "$DATA_HOME/icons/hicolor/256x256/apps/steam.png"
fi

say "4/5 installing desktop entries"
install -d "$DATA_HOME/applications"
install -m 0644 "$PORT_ROOT/assets/steam.desktop" "$DATA_HOME/applications/steam.desktop"
install -m 0644 "$PORT_ROOT/assets/steam-xinm.desktop" "$DATA_HOME/applications/steam-xinm.desktop"
if [ -x "$KDE_PREFIX/bin/kbuildsycoca6" ]; then
  "$KDE_PREFIX/bin/kbuildsycoca6" --noincremental >/dev/null 2>&1 || true
fi

say "5/5 preparing Steam home"
mkdir -p "$HOME/.steam" "$HOME/.local/share/Steam"
say "done: $(/usr/games/steam --version 2>/dev/null | head -1 || echo 'steam launcher installed')"
