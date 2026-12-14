#!/bin/bash
# Build the legacy XEmbed test client used to verify xembedsniproxy.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PREFIX="${PREFIX:-$ROOT/host-build/kf6-install}"
SRC="$ROOT/tools/xembed-probe/xembed-probe.c"
OUT="$ROOT/host-build/xinm-xembed-probe"

if ! command -v gcc >/dev/null 2>&1; then
    echo "gcc not found" >&2
    exit 1
fi

gcc -O2 -Wall -Wextra -o "$OUT" "$SRC" -lX11
install -Dm755 "$OUT" "$PREFIX/bin/xinm-xembed-probe"
echo "installed $PREFIX/bin/xinm-xembed-probe"
