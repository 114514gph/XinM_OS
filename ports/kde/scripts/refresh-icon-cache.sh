#!/bin/sh
# Regenerate the icon-theme caches used by KIconLoader.
#
# Every icon lookup that misses the active theme makes KIconLoader walk the
# whole hicolor fallback tree. On this host $HOME is hpvs_fs (FUSE), where
# each access() is a round trip: a single Konsole window took 144s to map
# until the caches existed, and 2s afterwards. The caches live in the
# (persistent) prefix, so run this once after icons are installed.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
if ! command -v gtk-update-icon-cache >/dev/null 2>&1; then
    echo "gtk-update-icon-cache not installed (apt: gtk-update-icon-cache); skipping" >&2
    exit 0
fi
for theme in hicolor XinM breeze; do
    dir="$PREFIX/share/icons/$theme"
    [ -d "$dir" ] || continue
    gtk-update-icon-cache -f -t -q "$dir"
    echo "cached $theme"
done
