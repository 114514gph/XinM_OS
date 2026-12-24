#!/usr/bin/env python3
"""Own the X11 clipboard with a URL list for Clipboard applet tests.

Klipper only records an item as Url when the clipboard carries the
``text/uri-list`` MIME type (and URL items sort above plain text), so the
tray test needs a real QMimeData.setUrls() owner instead of xclip's text-only
selection. This helper sets the list and keeps running until --hold seconds
elapse or the caller kills it; X11 clipboard contents are owned by the live
process, so exiting immediately would leave Klipper with nothing to read.
"""

import argparse
import os
import sys

from PySide6.QtCore import QMimeData, QTimer, QUrl
from PySide6.QtWidgets import QApplication


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hold", type=float, default=60.0,
                        help="seconds to keep owning the X11 clipboard")
    parser.add_argument("files", nargs="+", help="local files to expose as file:// URLs")
    args = parser.parse_args()

    app = QApplication([sys.argv[0]])
    urls = [QUrl.fromLocalFile(os.path.abspath(path)) for path in args.files]
    mime = QMimeData()
    mime.setUrls(urls)
    QApplication.clipboard().setMimeData(mime)
    QTimer.singleShot(max(1, int(args.hold * 1000)), app.quit)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
