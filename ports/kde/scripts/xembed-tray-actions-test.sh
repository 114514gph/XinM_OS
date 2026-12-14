#!/bin/bash
# Verify every reverse path of the legacy XEmbed tray bridge.
#
# A tray icon produced by xembedsniproxy is a StatusNotifierItem, so Plasma
# translates user input into SNI method calls. All of them have to reach the
# docked XEmbed client as synthetic X button events (Direct inject mode):
#
#   left button    -> Activate          -> Button1 (click)
#   middle button  -> SecondaryActivate -> Button2
#   right button   -> ContextMenu       -> Button3
#   wheel up/down  -> Scroll            -> Button4/5
#
# The XEmbed probe paints a #7C3AED field, switches to #A855F7 on the first
# left press and draws one white marker in the icon's bottom row for the
# middle, right and wheel cases, so log lines and pixels prove the round trip
# independently.
#
# The icon is found by scanning the panel band for #7C3AED clusters. Candidate
# clusters are clicked right to left (the tray orders SNI items before the
# XEmbed bridge item) until the probe reports an activation, so an unrelated
# purple item cannot silently become the tested target.
#
# usage: xembed-tray-actions-test.sh SHOT_DIR [SCREENSHOT]
set -uo pipefail

SHOT_DIR=${1:?usage: xembed-tray-actions-test.sh SHOT_DIR [SCREENSHOT]}
SHOT=${2:-$SHOT_DIR/xinm-plasma-xembed.png}
PROBE_LOG=${XINM_XEMBED_PROBE_LOG:-/tmp/xinm-xembed-probe.log}
ACTIVATED_SHOT="$SHOT_DIR/xinm-plasma-xembed-activated.png"
ACTIVATED_ICON="$SHOT_DIR/xinm-plasma-xembed-activated-icon.png"
ACTIONS_SHOT="$SHOT_DIR/xinm-plasma-xembed-actions.png"
ACTIONS_ICON="$SHOT_DIR/xinm-plasma-xembed-markers.png"
XDOTOOL_LOG=/tmp/xinm-xdotool.log

if ! command -v xdotool >/dev/null 2>&1; then
    echo "status=skipped reason=xdotool-missing"
    exit 0
fi
if ! command -v import >/dev/null 2>&1; then
    echo "status=skipped reason=imagemagick-missing"
    exit 0
fi
if ! python3 -c 'import PIL' >/dev/null 2>&1; then
    echo "status=skipped reason=pillow-missing"
    exit 0
fi
if [ ! -r "$SHOT" ]; then
    echo "status=skipped reason=screenshot-missing shot=$SHOT"
    exit 0
fi
if [ ! -r "$PROBE_LOG" ]; then
    echo "status=skipped reason=probe-log-missing log=$PROBE_LOG"
    exit 0
fi

count_log() {
    local n
    n=$(grep -c "$1" "$PROBE_LOG" 2>/dev/null || true)
    echo "${n:-0}"
}

# Candidate centres, rightmost first. Columns left of 120 px are skipped so
# the kickoff button can never be mistaken for a tray item.
CANDIDATES=$(python3 - "$SHOT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
w, h = img.size
x0 = 120
y0 = max(0, h - 80)
by_x = {}
for y in range(y0, h):
    for x in range(x0, w):
        r, g, b = img.getpixel((x, y))
        if 100 <= r <= 150 and 35 <= g <= 85 and b >= 200:
            by_x.setdefault(x, []).append(y)
if not by_x:
    print("none")
    sys.exit(0)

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
    width = cols[-1] - cols[0]
    if pixels >= 40 and 8 <= width <= 48:
        ys = [y for x in cols for y in by_x[x]]
        valid.append(((cols[0] + cols[-1]) // 2, int(sum(ys) / len(ys))))
print(" ".join(f"{cx},{cy}" for cx, cy in reversed(valid)) or "none")
PY
)

echo "candidate_clusters=$(printf '%s' "$CANDIDATES" | tr ' ' '\n' | grep -c ',' || true)"

if [ -z "$CANDIDATES" ] || [ "$CANDIDATES" = "none" ]; then
    echo "status=failed reason=xembed-icon-not-found shot=$SHOT"
    exit 1
fi

baseline=$(count_log 'activated=1')

icon_at=""
attempts=0
for candidate in $CANDIDATES; do
    attempts=$((attempts + 1))
    cx=${candidate%%,*}
    cy=${candidate#*,}
    echo "attempt=${attempts} at=${cx},${cy}"
    xdotool mousemove "$cx" "$cy" click 1 2>>"$XDOTOOL_LOG" || true

    activated=no
    for _ in $(seq 1 6); do
        now=$(count_log 'activated=1')
        if [ "$now" -gt "$baseline" ]; then
            activated=yes
            break
        fi
        sleep 0.5
    done
    if [ "$activated" = "yes" ]; then
        icon_at="$cx,$cy"
        break
    fi
    # A wrong candidate may have opened a popup; close it before the next try.
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 0.5
    [ "$attempts" -ge 3 ] && break
done

if [ -z "$icon_at" ]; then
    echo "status=failed reason=no-button-event attempts=$attempts"
    exit 1
fi
echo "icon_at=$icon_at attempts=$attempts"
ICON_X=${icon_at%%,*}
ICON_Y=${icon_at#*,}

# Give the damage watch a moment to publish the recoloured icon, then capture
# both the desktop and a zoomed crop of the icon itself.
sleep 1
import -window root "$ACTIVATED_SHOT" 2>>/tmp/xinm-import.log || true

crop_x=$((ICON_X - 18))
crop_y=$((ICON_Y - 18))
[ "$crop_x" -lt 0 ] && crop_x=0
[ "$crop_y" -lt 0 ] && crop_y=0
convert "$ACTIVATED_SHOT" -crop "36x36+${crop_x}+${crop_y}" +repage \
    -scale 800% "$ACTIVATED_ICON" 2>>/tmp/xinm-import.log || true

# Mean colour of an 11x11 box, not a single pixel: the white "X" glyph sits
# exactly in the middle, and one whitened pixel would pass any brightness test.
pixel=$(python3 - "$ACTIVATED_SHOT" "$ICON_X" "$ICON_Y" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
cx, cy = int(sys.argv[2]), int(sys.argv[3])
box = [img.getpixel((x, y))
       for y in range(max(0, cy - 5), cy + 6)
       for x in range(max(0, cx - 5), cx + 6)]
print("%d,%d,%d" % tuple(sum(c[i] for c in box) // len(box) for i in range(3)))
PY
)

# Activated field is #A855F7 (168,85,247); the idle field is #7C3AED
# (124,58,237). Require a clearly brighter pixel that is still strongly blue.
r=${pixel%%,*}
rest=${pixel#*,}
g=${rest%%,*}
b=${rest##*,}
bright=no
if [ "$b" -ge 235 ] && [ "$r" -ge 150 ] && [ "$g" -le 165 ]; then
    bright=yes
fi

echo "probe_activated=yes"
echo "pixel_at_icon=$pixel"
if [ "$bright" != "yes" ]; then
    echo "status=activated-icon-not-republished"
    exit 1
fi
echo "status=activated"

# --- middle / right / wheel --------------------------------------------------
# Right click goes through StatusNotifierItemSource::contextMenu. The proxy
# exports no DBusMenu, so Plasma falls back to the SNI ContextMenu method,
# which is exactly the path real legacy clients take.
actions_ok=0
actions_total=0

run_action() {
    local name=$1 button=$2 pattern=$3
    local base now ok=no
    actions_total=$((actions_total + 1))
    base=$(count_log "$pattern")
    xdotool mousemove "$ICON_X" "$ICON_Y" click "$button" 2>>"$XDOTOOL_LOG" || true
    for _ in $(seq 1 8); do
        now=$(count_log "$pattern")
        if [ "$now" -gt "$base" ]; then
            ok=yes
            break
        fi
        sleep 0.5
    done
    if [ "$ok" = "yes" ]; then
        actions_ok=$((actions_ok + 1))
    fi
    echo "${name}=${ok}"
}

run_action secondary 2 'secondary_activate=1'
sleep 0.5
run_action context 3 'context_menu=1'
# A context menu may have popped up on top of the panel; close it so the wheel
# test below hits the tray icon and not a menu entry.
sleep 0.5
xdotool key Escape 2>>"$XDOTOOL_LOG" || true
sleep 0.5
run_action scroll_up 4 'scroll=up'
sleep 0.3
run_action scroll_down 5 'scroll=down'

sleep 1
import -window root "$ACTIONS_SHOT" 2>>/tmp/xinm-import.log || true
convert "$ACTIONS_SHOT" -crop "36x36+${crop_x}+${crop_y}" +repage \
    -scale 800% "$ACTIONS_ICON" 2>>/tmp/xinm-import.log || true

# The three white markers sit in one row a few pixels below the icon centre.
# At panel scale a 5x3 pixmap marker covers only a couple of screen pixels and
# blends with the purple field, so count pixels clearly brighter than the
# field (168+85+247 = 500) instead of demanding pure white.
markers=$(python3 - "$ACTIONS_SHOT" "$ICON_X" "$ICON_Y" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
cx, cy = int(sys.argv[2]), int(sys.argv[3])
count = 0
for y in range(max(0, cy + 4), min(img.size[1], cy + 10)):
    for x in range(max(0, cx - 10), min(img.size[0], cx + 11)):
        r, g, b = img.getpixel((x, y))
        if r + g + b >= 560 and b >= 200:
            count += 1
print(count)
PY
)
echo "marker_pixels=$markers"
echo "probe_events: $(count_log 'secondary_activate=1') secondary, $(count_log 'context_menu=1') context, $(count_log 'scroll=up') scroll-up, $(count_log 'scroll=down') scroll-down"

if [ "$actions_ok" -eq "$actions_total" ] && [ "$markers" -ge 3 ]; then
    echo "status=actions-ok"
    exit 0
fi
echo "status=actions-failed ok=${actions_ok}/${actions_total} marker_pixels=${markers}"
exit 1