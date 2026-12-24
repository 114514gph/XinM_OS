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
fetch qtsvg https://code.qt.io/qt/qtsvg.git 6.8
fetch extra-cmake-modules https://github.com/KDE/extra-cmake-modules.git v6.9.0
fetch kcoreaddons https://github.com/KDE/kcoreaddons.git v6.9.0
fetch kconfig https://github.com/KDE/kconfig.git v6.9.0
fetch kwidgetsaddons https://github.com/KDE/kwidgetsaddons.git v6.9.0
fetch kitemviews https://github.com/KDE/kitemviews.git v6.9.0
fetch kcodecs https://github.com/KDE/kcodecs.git v6.9.0
fetch kguiaddons https://github.com/KDE/kguiaddons.git v6.9.0
fetch ki18n https://github.com/KDE/ki18n.git v6.9.0
fetch kcolorscheme https://github.com/KDE/kcolorscheme.git v6.9.0
fetch karchive https://github.com/KDE/karchive.git v6.9.0
fetch kconfigwidgets https://github.com/KDE/kconfigwidgets.git v6.9.0
fetch kiconthemes https://github.com/KDE/kiconthemes.git v6.9.0
fetch kcrash https://github.com/KDE/kcrash.git v6.9.0
fetch kbookmarks https://github.com/KDE/kbookmarks.git v6.9.0
fetch knotifications https://github.com/KDE/knotifications.git v6.9.0
fetch prison https://github.com/KDE/prison.git v6.9.0
fetch kcharselect https://invent.kde.org/utilities/kcharselect.git v24.08.3
fetch kcalc https://invent.kde.org/utilities/kcalc.git v24.08.3
fetch kwin https://invent.kde.org/plasma/kwin.git master
fetch plasma-workspace https://invent.kde.org/plasma/plasma-workspace.git master
