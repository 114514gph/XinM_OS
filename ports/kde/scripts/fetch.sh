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
fetch ecm https://github.com/KDE/extra-cmake-modules.git v6.9.0
fetch kcoreaddons https://github.com/KDE/kcoreaddons.git v6.9.0
fetch kconfig https://github.com/KDE/kconfig.git v6.9.0
fetch kwidgetsaddons https://github.com/KDE/kwidgetsaddons.git v6.9.0
fetch kxmlgui https://github.com/KDE/kxmlgui.git v6.9.0
fetch kiconthemes https://github.com/KDE/kiconthemes.git v6.9.0
fetch kwin https://invent.kde.org/plasma/kwin.git master
fetch plasma-workspace https://invent.kde.org/plasma/plasma-workspace.git master
