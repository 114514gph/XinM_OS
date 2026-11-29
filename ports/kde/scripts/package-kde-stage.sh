#!/bin/sh
# Assemble a transferable snapshot of the KDE-on-XinM port for one stage.
#
#   scripts/package-kde-stage.sh P5-Konsole
#
# Produces ../releases/XinM_OS-KDE-<stage>-<date>.zip relative to the XinM_OS
# superproject. Build caches (host-build/, third_party/, any build/ directory)
# are excluded on purpose: they are hundreds of megabytes and reproducible
# from scripts/fetch.sh + the build scripts.
set -eu
NAME=$1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)     # ports/kde
OSROOT=$(CDPATH= cd -- "$ROOT/../.." && pwd)             # XinM_OS
DATE=$(date +%Y-%m-%d)
OUT="$OSROOT/releases/XinM_OS-KDE-$NAME-$DATE.zip"
STAGE=$(mktemp -d /tmp/kde-stage.XXXXXX)
mkdir -p "$STAGE/ports/kde" "$STAGE/docs"

cp "$OSROOT/docs/KDE_PORT.md" "$STAGE/docs/"
cp "$ROOT/README.md" "$ROOT/manifest.yaml" "$ROOT/STATUS.md" "$ROOT/.gitignore" "$STAGE/ports/kde/" 2>/dev/null || true

for d in scripts patches platform tests; do
  [ -d "$ROOT/$d" ] || continue
  rsync -a --exclude build --exclude '*.o' "$ROOT/$d/" "$STAGE/ports/kde/$d/"
done

mkdir -p "$STAGE/ports/kde/docs"
cp "$ROOT"/docs/*.png "$STAGE/ports/kde/docs/" 2>/dev/null || true

mkdir -p "$OSROOT/releases"
rm -f "$OUT"
( cd "$STAGE" && zip -qr "$OUT" . )
rm -rf "$STAGE"
echo "$OUT"
