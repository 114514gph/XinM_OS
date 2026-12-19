#!/bin/sh
# Regenerate the icon theme indexes and caches used by QIconLoader /
# KIconLoader.
#
# Two failure modes both made the shell freeze on this host:
#
# 1. The stock GTK hicolor index.theme installed into the prefix
#    (649 entries) lists hundreds of subdirectories that do not exist on
#    disk. QIconLoader only uses icon-theme.cache to narrow a lookup when
#    the cache is valid; when it is missing or stale it walks every listed
#    directory for every icon name it cannot find (x2 for .png/.svg). The
#    prefix lives on a FUSE mount where each cold access() is a round trip,
#    so opening System Tray Settings -> Entries (nine SNI items whose icon
#    names are not theme icons, e.g. xinm-sni-probe-symbolic) blocked the
#    plasmashell GUI thread for more than a minute inside access().
#
# 2. $HOME/.local/share/icons/hicolor exists (Steam/Wine dropped a few
#    icons there) without an icon-theme.cache at all. Qt applies the same
#    keyList (from the first index.theme it finds) to every content dir in
#    the search path, cache or not.
#
# So: first drop every index.theme entry that has no directory behind it
# (pure Python, works everywhere), then rebuild the GTK icon caches when
# gtk-update-icon-cache is available. Run this after icons are installed;
# run-xinm-plasma-xvfb.sh also calls it once per session because /usr is
# reset between rounds and caches go stale whenever a directory is touched.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}

python3 - "$PREFIX/share/icons" <<'PY'
import os
import sys

root = sys.argv[1]
for theme in sorted(os.listdir(root)):
    theme_dir = os.path.join(root, theme)
    index = os.path.join(theme_dir, "index.theme")
    if not os.path.isdir(theme_dir) or not os.path.isfile(index):
        continue
    with open(index, encoding="utf-8", errors="surrogateescape") as fh:
        lines = fh.read().splitlines(keepends=True)

    out = []
    kept = dropped = 0
    skip_section = False
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1]
            skip_section = section != "Icon Theme" and not os.path.isdir(os.path.join(theme_dir, section))
            if skip_section:
                dropped += 1
                continue
            out.append(line)
            continue
        if skip_section:
            continue
        for key in ("Directories=", "ScaledDirectories="):
            if stripped.startswith(key):
                entries = [e for e in stripped[len(key):].split(",") if e]
                present = [e for e in entries if os.path.isdir(os.path.join(theme_dir, e))]
                dropped += len(entries) - len(present)
                kept += len(present)
                line = key + ",".join(present) + "\n"
                break
        out.append(line)

    if dropped:
        with open(index, "w", encoding="utf-8", errors="surrogateescape") as fh:
            fh.writelines(out)
        print(f"pruned {theme}: kept {kept} dirs, dropped {dropped}")
    else:
        print(f"icon index {theme}: up to date ({kept} dirs)")
PY

if ! command -v gtk-update-icon-cache >/dev/null 2>&1; then
    echo "gtk-update-icon-cache not installed (apt: gtk-update-icon-cache); skipping cache rebuild" >&2
    exit 0
fi
for theme in hicolor XinM breeze breeze-dark; do
    dir="$PREFIX/share/icons/$theme"
    [ -d "$dir" ] || continue
    gtk-update-icon-cache -f -t -q "$dir"
    echo "cached $theme"
done