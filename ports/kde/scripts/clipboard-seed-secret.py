#!/usr/bin/env python3
"""Own the X11 clipboard with a password-manager-hinted text payload.

Klipper intentionally ignores clipboard data carrying
``x-kde-passwordManagerHint=secret``. That lets the Clipboard applet tests put
the real Ctrl+V clipboard into a state where it differs from the history top
row without inserting a new entry, so clicking the top row (or saving an
unchanged EditPage entry) can be checked for actually restoring the selected
history text into the system clipboard. The process keeps owning the X11
selection until --hold elapses or the caller kills it.
"""

import argparse
import sys

from PySide6.QtCore import QMimeData, QTimer
from PySide6.QtWidgets import QApplication


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hold", type=float, default=60.0,
                        help="seconds to keep owning the X11 clipboard")
    parser.add_argument("text", help="text exposed with the secret hint")
    args = parser.parse_args()

    app = QApplication([sys.argv[0]])
    mime = QMimeData()
    mime.setText(args.text)
    mime.setData("x-kde-passwordManagerHint", b"secret")
    QApplication.clipboard().setMimeData(mime)
    QTimer.singleShot(max(1, int(args.hold * 1000)), app.quit)
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())