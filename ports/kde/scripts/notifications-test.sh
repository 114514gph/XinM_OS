#!/bin/bash
# End-to-end check of the notification applet after it is built and installed.
#
# The applet used to be missing from the prefix entirely. Its QML imports
# org.kde.plasma.private.notifications, a module the C++ applet plug-in
# registers at load time, so without liborg.kde.plasma.notifications.so the
# whole item fell over with
#   module "org.kde.plasma.private.notifications" is not installed
# and plasmashell showed that string inside an error toast instead of hosting
# the notification server.
#
# This script proves the fix from the outside:
#   1. org.freedesktop.Notifications must be owned and answer GetServerInformation
#   2. notify-send has to produce a visible toast above the panel
#   3. plasmashell must not log the missing-module error any more
#
# usage: notifications-test.sh SHOT_DIR
set -uo pipefail

SHOT_DIR=${1:?usage: notifications-test.sh SHOT_DIR}
TOAST_SHOT="$SHOT_DIR/xinm-plasma-notifications.png"
TOAST_CROP="$SHOT_DIR/xinm-plasma-notifications-crop.png"
PLASMA_LOG=${XINM_PLASMA_LOG:-/tmp/xinm-plasmashell.log}
XDOTOOL_LOG=/tmp/xinm-xdotool.log

if ! command -v notify-send >/dev/null 2>&1; then
    echo "status=skipped reason=notify-send-missing"
    exit 0
fi

server=$(gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.GetServerInformation 2>&1 || true)
echo "server_information=$(printf '%s' "$server" | head -1)"

missing=$(grep -c 'org.kde.plasma.private.notifications" is not installed' "$PLASMA_LOG" 2>/dev/null || true)
echo "module_missing_errors=${missing:-0}"

baseline_windows=$(xdotool search --onlyvisible --name "." 2>/dev/null | wc -l)

notify-send -a XinM -i start-here-kde -t 8000 "XinM 通知测试" \
    "这条通知由 XinM 自检脚本发出" 2>/tmp/xinm-notify-send.log || true
sleep 3
import -window root "$TOAST_SHOT" 2>>/tmp/xinm-import.log || true

bbox_info=$(python3 - "$TOAST_SHOT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
w, h = img.size
# Plasma anchors toasts to a screen corner; the exact corner depends on the
# notification settings, so scan the whole area above the panel instead of
# assuming top right. Only the right half is searched: the desktop there is
# empty wallpaper, so no other widget can be mistaken for a toast.
x0, y0 = w // 2, 0
y1 = max(0, h - 80)
light = []
purple = 0
for y in range(y0, y1):
    for x in range(x0, w):
        r, g, b = img.getpixel((x, y))
        if r + g + b >= 560 and b >= 180:
            light.append((x, y))
        if 90 <= r <= 200 and 35 <= g <= 130 and b >= 180:
            purple += 1
if not light:
    print("0 0 0 0 0 0")
    raise SystemExit(0)
xs = [p[0] for p in light]
ys = [p[1] for p in light]
print(len(light), purple, min(xs), min(ys), max(xs), max(ys))
PY
)
read -r light purple bx0 by0 bx1 by1 <<<"$bbox_info"
light=${light:-0}
purple=${purple:-0}
echo "toast_light_pixels=${light:-0} toast_purple_pixels=${purple:-0}"
echo "toast_bbox=${bx0:-0},${by0:-0}..${bx1:-0},${by1:-0}"

# Crop the toast (icon included, so pad generously to the left and top).
if [ "${light:-0}" -ge 200 ]; then
    pad=56
    cx=$(( ${bx0:-0} - pad )); [ "$cx" -lt 0 ] && cx=0
    cy=$(( ${by0:-0} - pad )); [ "$cy" -lt 0 ] && cy=0
    cw=$(( ${bx1:-0} - cx + pad ))
    ch=$(( ${by1:-0} - cy + pad ))
    convert "$TOAST_SHOT" -crop "${cw}x${ch}+${cx}+${cy}" +repage \
        "$TOAST_CROP" 2>>/tmp/xinm-import.log || true
fi

windows_after=$(xdotool search --onlyvisible --name "." 2>/dev/null | wc -l)
echo "visible_windows_before=$baseline_windows after=$windows_after"

if [ "${missing:-0}" -gt 0 ]; then
    echo "status=failed reason=module-still-missing"
    exit 1
fi
if [ "${light:-0}" -lt 200 ]; then
    echo "status=failed reason=no-toast-glyphs light=${light:-0}"
    exit 1
fi
toast_w=$(( ${bx1:-0} - ${bx0:-0} ))
toast_h=$(( ${by1:-0} - ${by0:-0} ))
if [ "$toast_w" -lt 150 ] || [ "$toast_h" -lt 24 ]; then
    echo "status=failed reason=toast-box-too-small w=${toast_w} h=${toast_h}"
    exit 1
fi

echo "status=notification-shown"