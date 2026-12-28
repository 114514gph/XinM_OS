#!/bin/sh
# Install the tracked XinM icon theme assets into the prefix and refresh the
# icon-theme caches. The installed prefix is ignored by git, so a fresh host
# checkout otherwise only had whatever icons happened to be copied manually in
# earlier rounds (e.g. klipper-symbolic); the light XinM overrides for
# mail-sent / user / globe / input-keyboard / input-keyboard-virtual would be
# missing and QIconLoader would fall back to Breeze's #232629 ColorScheme-Text
# SVGs, which are invisible on the dark purple dialogs.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PREFIX=${KF6_PREFIX:-$ROOT/host-build/kf6-install}
SRC="$ROOT/assets/icons/XinM"
DST="$PREFIX/share/icons/XinM"

if [ ! -d "$SRC" ]; then
    echo "missing XinM icon source: $SRC" >&2
    exit 1
fi
install -d "$DST"
cp -a "$SRC/." "$DST/"
sh "$ROOT/scripts/refresh-icon-cache.sh"
echo "xinm-icons installed: $DST"