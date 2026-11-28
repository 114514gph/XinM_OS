#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DEST="$ROOT/third_party"
mkdir -p "$DEST"
fetch() {
  name=$1; url=$2; ref=$3
  if [ ! -d "$DEST/$name/.git" ]; then
    git clone --depth 1 --branch "$ref" "$url" "$DEST/$name"
  else
    echo "keep $DEST/$name"
  fi
}
fetch qtbase https://code.qt.io/qt/qtbase.git 6.8
fetch qtdeclarative https://code.qt.io/qt/qtdeclarative.git 6.8
fetch kf6 https://invent.kde.org/frameworks/kf6-frameworks.git master
fetch kwin https://invent.kde.org/plasma/kwin.git master
fetch plasma-workspace https://invent.kde.org/plasma/plasma-workspace.git master
