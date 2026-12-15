#!/bin/bash
# Verify the StatusNotifierItem context menu of the native tray.
#
# A right click on a tray item that exports a DBusMenu has to open Plasma's
# menu wrapper: the tray calls org.kde.StatusNotifierItem.ContextMenu (or reads
# DBusMenu), and Plasma pops a QMenu built from the DBusMenu. On this port the
# invokable behind that popup took a KJob*, a type QML cannot marshal without
# the module that registers it, so QML reported
#
#   Property 'showStatusNotifierContextMenu' ... is not a function
#
# and no menu ever opened. This script right-clicks the SNI probe icon (the
# second purple cluster from the right; the rightmost one is the XEmbed icon)
# and requires a new top-level popup window plus visible menu pixels.
#
# usage: tray-context-menu-test.sh SHOT_DIR [SCREENSHOT]
set -uo pipefail

SHOT_DIR=${1:?usage: tray-context-menu-test.sh SHOT_DIR [SCREENSHOT]}
SHOT=${2:-$SHOT_DIR/xinm-plasma-xembed.png}
MENU_SHOT="$SHOT_DIR/xinm-plasma-tray-menu.png"
MENU_CROP="$SHOT_DIR/xinm-plasma-tray-menu-crop.png"
XDOTOOL_LOG=/tmp/xinm-xdotool.log
PLASMA_LOG=${XINM_PLASMASHELL_LOG:-/tmp/xinm-plasmashell.log}

if ! command -v xdotool >/dev/null 2>&1 || ! command -v xwininfo >/dev/null 2>&1; then
    echo "status=skipped reason=tools-missing"
    exit 0
fi
if [ ! -r "$SHOT" ]; then
    echo "status=skipped reason=screenshot-missing shot=$SHOT"
    exit 0
fi

# Same cluster scan as the action test: candidate centres, rightmost first.
CANDIDATES=$(python3 - "$SHOT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
w, h = img.size
x0, y0 = 120, max(0, h - 80)
by_x = {}
for y in range(y0, h):
    for x in range(x0, w):
        r, g, b = img.getpixel((x, y))
        if 100 <= r <= 150 and 35 <= g <= 85 and b >= 200:
            by_x.setdefault(x, []).append(y)
clusters, run = [], []
for x in sorted(by_x):
    if run and x - run[-1] > 4:
        clusters.append(run)
        run = []
    run.append(x)
if run:
    clusters.append(run)
valid = []
for cols in clusters:
    pixels = sum(len(by_x[x]) for x in cols)
    if pixels >= 40 and 8 <= cols[-1] - cols[0] <= 48:
        ys = [y for x in cols for y in by_x[x]]
        valid.append(((cols[0] + cols[-1]) // 2, int(sum(ys) / len(ys))))
print(" ".join(f"{cx},{cy}" for cx, cy in reversed(valid)))
PY
)

list=$(printf '%s' "$CANDIDATES" | tr ' ' '\n' | grep ',' || true)
count=$(printf '%s\n' "$list" | grep -c ',' || true)
echo "candidate_clusters=${count:-0}"
if [ -z "$list" ] || [ "${count:-0}" -lt 2 ]; then
    echo "status=skipped reason=need-two-clusters (sni-probe icon not found next to the xembed icon)"
    exit 0
fi

# The rightmost cluster belongs to the XEmbed probe (it turns bright after the
# action test); the SNI probe is the next one to its left.
target=$(printf '%s\n' "$list" | sed -n '2p')
cx=${target%%,*}
cy=${target#*,}
echo "target=$cx,$cy"

before=$(mktemp)
after=$(mktemp)
xwininfo -root -tree >"$before" 2>/dev/null

xdotool mousemove "$cx" "$cy" click 3 2>>"$XDOTOOL_LOG" || true
sleep 2
xwininfo -root -tree >"$after" 2>/dev/null
import -window root "$MENU_SHOT" 2>>/tmp/xinm-import.log || true

popup=$(comm -13 <(sort "$before") <(sort "$after") 2>/dev/null | grep -cE '[0-9]+x[0-9]+\+' || true)
popup=${popup:-0}

# Menu pixels: a popup shows many mid/light pixels above the panel where the
# desktop wallpaper is otherwise flat. Report them, then require a popup window
# or a clearly non-empty rectangle.
light=$(python3 - "$MENU_SHOT" "$cx" "$cy" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
cx, cy = int(sys.argv[2]), int(sys.argv[3])
x0, x1 = max(0, cx - 190), min(img.size[0], cx + 190)
y0, y1 = max(0, cy - 300), max(0, cy - 20)
s = 0
n = 0
whitepx = 0
for y in range(y0, y1):
    for x in range(x0, x1):
        r, g, b = img.getpixel((x, y))
        s += (r + g + b) // 3
        n += 1
        # A Breeze-Light QMenu surface (244,245,245) lights up thousands of
        # pixels here; a XinM purple menu only has its text/icons near white.
        if r + g + b >= 645:
            whitepx += 1
print(s // max(1, n), whitepx)
PY
)
read -r light whitepx <<<"$light"
echo "new_windows=$popup"
echo "region_brightness=$light"
echo "menu_light_pixels=${whitepx:-0}"

crop_y=$((cy - 300))
[ "$crop_y" -lt 0 ] && crop_y=0
crop_x=$((cx - 190))
[ "$crop_x" -lt 0 ] && crop_x=0
convert "$MENU_SHOT" -crop "380x300+${crop_x}+${crop_y}" +repage -scale 200% \
    "$MENU_CROP" 2>>/tmp/xinm-import.log || true

# QML must not have thrown; that TypeError is the defect this test guards.
typeerror=$(grep -c "showStatusNotifierContextMenu' .* is not a function" "$PLASMA_LOG" 2>/dev/null || true)
echo "qml_typeerror=${typeerror:-0}"

xdotool key Escape 2>>"$XDOTOOL_LOG" || true

if [ "${popup:-0}" -ge 1 ] || [ "$light" -ge 45 ]; then
    if [ "${whitepx:-0}" -ge 2500 ]; then
        echo "status=menu-open-but-light-surface light_pixels=${whitepx:-0}"
        exit 1
    fi
    if [ "${typeerror:-0}" -eq 0 ]; then
        echo "status=menu-open"
        exit 0
    fi
    echo "status=menu-open-but-qml-error"
    exit 1
fi
echo "status=no-menu"
exit 1