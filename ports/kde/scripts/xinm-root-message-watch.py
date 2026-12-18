#!/usr/bin/env python3
"""Watch root-window ClientMessage events for a global-shortcut side effect.

The XinM Plasma session has no window manager (KWin is not built), so window
manager requests such as _NET_SHOWING_DESKTOP -- sent by
KWindowSystem::setShowingDesktop() when the "Show Desktop" global shortcut
(Ctrl+F12) fires -- never show up as root-window properties. They do still
travel over the X connection: NETRootInfo::setShowingDesktop() sends a 32-bit
ClientMessage to the root window with the SubstructureNotify mask. This
listener selects that mask and prints every matching message.

Usage:
    xinm-root-message-watch.py --seconds 12 --match _NET_SHOWING_DESKTOP

Output (line-oriented so the session script can grep it):
    watch-ready display=:108
    watch-match _NET_SHOWING_DESKTOP data=[1, 0, 0, 0, 0]
    watch-summary seen=1
"""
import argparse
import sys
import time

from Xlib import X, display


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seconds", type=float, default=10.0, help="how long to listen")
    ap.add_argument(
        "--match",
        action="append",
        default=[],
        help="ClientMessage type atom to report (repeatable; omit to report every type)",
    )
    args = ap.parse_args()

    d = display.Display()
    root = d.screen().root
    root.change_attributes(event_mask=X.SubstructureNotifyMask)
    d.sync()

    names = {d.intern_atom(a): a for a in args.match}
    print("watch-ready display=%s" % d.get_display_name(), flush=True)

    deadline = time.time() + args.seconds
    seen = 0
    while time.time() < deadline:
        if d.pending_events() == 0:
            time.sleep(0.05)
            continue
        e = d.next_event()
        if e.type != X.ClientMessage:
            continue
        if names and e.client_type not in names:
            continue
        name = names.get(e.client_type) or d.get_atom_name(e.client_type)
        data = getattr(e, "data", None)
        vals = list(data[1]) if data else []
        seen += 1
        print("watch-match %s data=%s" % (name, vals), flush=True)
    print("watch-summary seen=%d" % seen, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())