#!/bin/bash
# XinM Plasma 6 desktop smoke test under Xvfb.
#
# Runs the real plasmashell with software rendering, creates the XinM panel
# through Plasma's scripting API, and captures two screenshots:
#   /tmp/xinm-plasma-xinm.png       desktop
#   /tmp/xinm-plasma-kickoff.png    kickoff menu expanded
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="$ROOT/host-build/kf6-install"
QT="$ROOT/host-build/qt-official"
DISPLAY_NUM="${DISPLAY_NUM:-107}"
SHOT_DIR="${SHOT_DIR:-/tmp}"
RUNTIME_BASE="$ROOT/build-persist/xinm-plasma-runtime"
# The session must not inherit the host's ~/.config. A stale
# kglobalshortcutsrc there (e.g. a khotkeys "Launch Konsole" entry that took
# Ctrl+Alt+T with default "none") silently robs the shortcut from the app that
# really declares it, and any local plasma config makes the run irreproducible.
# XDG_CONFIG_HOME from the caller is therefore ignored unless the run is
# explicitly pinned with XINM_SESSION_CONFIG_HOME.
CONFIG="${XINM_SESSION_CONFIG_HOME:-$RUNTIME_BASE/config}"
CACHE="${XDG_CACHE_HOME:-$RUNTIME_BASE/cache}"
RUNTIME="${XDG_RUNTIME_DIR:-/tmp/xinm-runtime}"
WALLPAPER="$ROOT/assets/wallpapers/xinm-purple.png"
COLORSCHEME="$ROOT/assets/color-schemes/XinMPurple.colors"

rm -rf "$RUNTIME_BASE" "$RUNTIME"
mkdir -p "$CONFIG" "$CACHE" "$RUNTIME" "$SHOT_DIR"
chmod 700 "$RUNTIME"
# The Clipboard applet's Klipper backend stores history in
# ~/.local/share/klipper/history3.sqlite unless KLIPPER_DATABASE is set.
# Keep it inside the per-session runtime tree so the clipboard shortcut test
# starts from an empty history and never leaks test clips to the host.
mkdir -p "$RUNTIME_BASE/klipper"
export KLIPPER_DATABASE="$RUNTIME_BASE/klipper/history.sqlite"

install -Dm644 "$COLORSCHEME" "$PREFIX/share/color-schemes/XinMPurple.colors"
if [ -d "$PREFIX/share/plasma/desktoptheme/XinM" ]; then
    install -Dm644 "$ROOT/assets/desktoptheme/XinM/colors" "$PREFIX/share/plasma/desktoptheme/XinM/colors"
fi
# kdeglobals must carry the [Colors:*] sections, not just ColorScheme=<name>:
# Qt's built-in KDE theme (QKdeTheme) cannot resolve a scheme name against
# share/color-schemes and silently falls back to a light palette, which paints
# black headings and black symbolic icons on the dark purple surfaces.
bash "$ROOT/scripts/xinm-write-kdeglobals.sh" "$COLORSCHEME" "$CONFIG/kdeglobals" XinM

# Prune index.theme entries with no directory behind them and rebuild the
# GTK icon-theme caches. A stale cache makes QIconLoader walk every listed
# directory on a miss; opening System Tray Settings -> Entries does that for
# every SNI item whose icon is not a theme icon and froze the GUI thread in
# access() on the FUSE prefix. Re-run every session because a touched icon
# directory invalidates the cache again (and /usr is reset between rounds).
# This also installs the tracked XinM theme overrides (light mail/user/globe
# and keyboard icons) so the dark-purple dialogs never fall back to Breeze's
# dark #232629 ColorScheme-Text variants on a fresh prefix.
sh "$ROOT/scripts/install-xinm-icons.sh"

cat > "$CONFIG/plasmarc" <<'EOF'
[Theme]
name=XinM
EOF

cat > "$CONFIG/plasmashellrc" <<'EOF'
[General]
Shell=org.kde.plasma.desktop
EOF

export LD_LIBRARY_PATH="$QT/lib:$PREFIX/lib/x86_64-linux-gnu:$PREFIX/lib:$ROOT/build-persist/plasma-workspace/bin"
export QT_PLUGIN_PATH="$QT/plugins:$PREFIX/lib/x86_64-linux-gnu/plugins"
export QML2_IMPORT_PATH="$PREFIX/lib/x86_64-linux-gnu/qml:$QT/qml"
export XDG_DATA_DIRS="$PREFIX/share:/usr/share"
# Desktop entries installed by this port use bare Exec names (konsole,
# krunner, kglobalacceld). Without the prefix in PATH the launcher resolves
# them against /usr/bin, where this port's binaries do not exist, and the
# entry silently fails to start.
#
# Qt's QDesktopServices::openUrl()/openDocument() on X11 (see
# qgenericunixservices.cpp: detectWebBrowser -> "xdg-open") hands every
# external URL to `xdg-open <url>` found on PATH. The headless session has no
# browser to receive it, so the smoke test puts a tiny logger in front of PATH
# that records the argv in /tmp/xinm-xdg-open.log: the About page links
# (website, mailto, Report a Bug) can then be asserted on the exact URL that
# was handed to the desktop, instead of "clicked without an error".
XINM_OPEN_LOG=/tmp/xinm-xdg-open.log
export XINM_OPEN_LOG
rm -f "$XINM_OPEN_LOG"
install -d "$RUNTIME_BASE/open-spy"
cat > "$RUNTIME_BASE/open-spy/xdg-open" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$XINM_OPEN_LOG"
EOF
chmod +x "$RUNTIME_BASE/open-spy/xdg-open"
export PATH="$RUNTIME_BASE/open-spy:$PREFIX/bin:$PATH"
# Konsole starts the profile's shell through $SHELL; a session launched by
# dbus-run-session has no login shell environment, and an empty value makes
# the terminal print "Could not find '', starting /bin/bash" on every tab.
export SHELL="${SHELL:-/bin/bash}"
export XDG_CONFIG_DIRS="$PREFIX/etc/xdg:/etc/xdg"
export XDG_CONFIG_HOME="$CONFIG"
export XDG_CACHE_HOME="$CACHE"
export XDG_RUNTIME_DIR="$RUNTIME"
export QT_QPA_PLATFORM=xcb
export QT_QUICK_BACKEND=software
export QSG_RHI_BACKEND=software
export LIBGL_ALWAYS_SOFTWARE=1
export KDE_FULL_SESSION=true
export KDE_SESSION_VERSION=6
export XDG_CURRENT_DESKTOP=KDE
export XDG_SESSION_TYPE=x11

if ! xdpyinfo -display ":$DISPLAY_NUM" >/dev/null 2>&1; then
    Xvfb ":$DISPLAY_NUM" -screen 0 1920x1080x24 -nolisten tcp >/tmp/xvfb-$DISPLAY_NUM.log 2>&1 &
    XVFB_PID=$!
    trap 'kill "$XVFB_PID" 2>/dev/null || true' EXIT
    sleep 1
fi
export DISPLAY=":$DISPLAY_NUM"

export PREFIX XINM_KDE_ROOT="$ROOT" WALLPAPER SHOT_DIR
# /usr is reset between rounds on this host; report missing tools and
# libraries up front instead of letting a component vanish silently.
bash "$ROOT/scripts/check-session-deps.sh" || true
dbus-run-session -- "$ROOT/scripts/xinm-plasma-session.sh"
