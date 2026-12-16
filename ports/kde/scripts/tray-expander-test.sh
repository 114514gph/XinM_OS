#!/bin/bash
# Verify the system tray expander ("show hidden icons") popup.
#
# The tray items themselves are covered by xembed-tray-actions-test.sh and
# tray-context-menu-test.sh. The expander is a different code path: it toggles
# systemTrayState.expanded, which maps Plasma's own AppletPopup with a second,
# hidden-items view of every item. A broken popup still leaves a perfectly
# normal looking button.
#
# Window bookkeeping is useless here: Plasma creates the popup window lazily but
# keeps it in the tree, so a mapped popup does not necessarily show up as a new
# window id. The check is therefore pixel based: the desktop is captured before
# and after the click and the popup has to produce a large changed region above
# the panel together with icon-shaped light glyphs on the popup surface.
#
# The expander is rendered before the StatusNotifierItems, so the leftmost
# purple cluster in the panel band is tried first; the next candidate is only
# used when the first click changes nothing.
#
# usage: tray-expander-test.sh SHOT_DIR [SCREENSHOT]
set -uo pipefail

SHOT_DIR=${1:?usage: tray-expander-test.sh SHOT_DIR [SCREENSHOT]}
SHOT=${2:-$SHOT_DIR/xinm-plasma-xinm.png}
BEFORE_SHOT=/tmp/xinm-expander-before.png
AFTER_SHOT=/tmp/xinm-expander-after.png
POPUP_SHOT="$SHOT_DIR/xinm-plasma-tray-expander.png"
POPUP_CROP="$SHOT_DIR/xinm-plasma-tray-expander-crop.png"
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

# Candidate centres, leftmost first.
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
print(" ".join(f"{cx},{cy}" for cx, cy in sorted(valid)) or "none")
PY
)

if [ -z "$CANDIDATES" ] || [ "$CANDIDATES" = "none" ]; then
    echo "status=failed reason=no-tray-cluster shot=$SHOT"
    exit 1
fi
echo "candidates=$(printf '%s' "$CANDIDATES" | tr ' ' '/')"

# Any leftover popup or menu from the earlier tray tests would swallow the first
# click and turn this into a false negative.
xdotool mousemove 900 400 click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool key Escape 2>>"$XDOTOOL_LOG" || true
sleep 1

geometry_info=$(python3 - <<'PY'
import re
import subprocess

# The panel is the full-width strip glued to the bottom edge. Ask X for the
# real window geometry instead of guessing from wallpaper colours: an earlier
# attempt locked onto the wallpaper gradient and cropped the popup away.
try:
    tree = subprocess.run(["xwininfo", "-root", "-tree"], capture_output=True,
                          text=True, timeout=20).stdout
    screen = subprocess.run(["xdotool", "getdisplaygeometry"], capture_output=True,
                            text=True, timeout=10).stdout.split()
    screen_w, screen_h = int(screen[0]), int(screen[1])
except Exception:
    print("0 0 0")
    raise SystemExit(0)

pattern = re.compile(r"\s(\d+)x(\d+)\+(-?\d+)\+(-?\d+)\s+\+(-?\d+)\+(-?\d+)")
top = height = 0
for line in tree.splitlines():
    m = pattern.search(line)
    if not m:
        continue
    w, h, x, y = (int(m.group(i)) for i in range(1, 5))
    if x == 0 and w >= screen_w - 4 and 20 <= h <= 200 and abs((y + h) - screen_h) <= 2:
        if y >= top:
            top, height = y, h
print(top, height, screen_w)
PY
)
read -r panel_top panel_height screen_w <<<"$geometry_info"
panel_top=${panel_top:-0}
panel_height=${panel_height:-0}
screen_w=${screen_w:-0}
echo "panel_top=$panel_top panel_height=$panel_height screen_w=$screen_w"

# The expander itself draws the panel foreground (an arrow-up chevron), which
# the purple scan above cannot see. It always sits immediately left of the
# rightmost widget (our clock), so derive its centre from the clock glyphs.
clock_left=$(python3 - "$SHOT" "$panel_top" "$panel_height" <<'PY'
import sys
from PIL import Image

shot, top, height = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
img = Image.open(shot).convert("RGB")
w, h = img.size
if top <= 0 or height <= 0:
    print(0)
    raise SystemExit(0)
cols = {}
for y in range(top, min(h, top + height)):
    for x in range(w // 2, w):
        r, g, b = img.getpixel((x, y))
        if r + g + b >= 560 and b >= 180:
            cols.setdefault(x, []).append(y)
xs = sorted(cols)
clusters, run = [], []
for x in xs:
    if run and x - run[-1] > 6:
        clusters.append(run)
        run = []
    run.append(x)
if run:
    clusters.append(run)
candidates = [c for c in clusters if c[-1] - c[0] >= 30]
print(candidates[-1][0] if candidates else 0)
PY
)
if [ "${clock_left:-0}" -gt 0 ]; then
    chevron_x=$(( clock_left - 13 ))
    chevron_y=$(( panel_top + panel_height / 2 ))
    echo "chevron_candidate=${chevron_x},${chevron_y}"
    CANDIDATES="${chevron_x},${chevron_y} $CANDIDATES"
fi

expander_at=""
diff_pixels=0
attempts=0
for candidate in $CANDIDATES; do
    attempts=$((attempts + 1))
    [ "$attempts" -gt 3 ] && break
    cx=${candidate%%,*}
    cy=${candidate#*,}
    echo "attempt=${attempts} at=${cx},${cy}"

    import -window root "$BEFORE_SHOT" 2>>/tmp/xinm-import.log || true
    xdotool mousemove "$cx" "$cy" click 1 2>>"$XDOTOOL_LOG" || true
    sleep 2
    import -window root "$AFTER_SHOT" 2>>/tmp/xinm-import.log || true

    diff_info=$(python3 - "$BEFORE_SHOT" "$AFTER_SHOT" "$panel_top" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
panel_top = int(sys.argv[3])
# Only the desktop area counts: the panel redraws itself whenever an item is
# hovered, which would otherwise mask a popup that never opened.
w, h = before.size
area_before = before.crop((0, 0, w, min(panel_top, h)))
area_after = after.crop((0, 0, w, min(panel_top, h)))
diff = ImageChops.difference(area_before, area_after).convert("L")
mask = diff.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox()
print(pixels, box or "-")
PY
)
    read -r diff_pixels bbox <<<"$diff_info"
    echo "changed_pixels=${diff_pixels:-0} bbox=${bbox:--}"
    # The compact popup (one hidden entry) is ~286x128 and its surface is
    # close to the wallpaper colour (#261742 vs #2B1450), so the diff above
    # threshold only counts glyphs, the heading and the rounded border:
    # ~2.4k pixels. A click that opens nothing changes 0 desktop pixels.
    if [ "${diff_pixels:-0}" -ge 1200 ]; then
        expander_at="$cx,$cy"
        break
    fi
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
done

if [ -z "$expander_at" ]; then
    echo "status=failed reason=no-popup-pixels attempts=$attempts"
    exit 1
fi

echo "expander_at=$expander_at"
cp "$AFTER_SHOT" "$POPUP_SHOT" 2>/dev/null || true

# Size of the popup bbox (the diff region above the panel). Used below for
# the compactness guard: upstream's fixed 24x24 gridUnit square gave a
# 444x452 board even when a single hidden entry was all the grid held.
bbox_dims=$(python3 - "$bbox" <<'PY'
import sys
raw = sys.argv[1].strip("()")
try:
    x0, y0, x1, y1 = [int(v) for v in raw.split(",")]
    print(x1 - x0, y1 - y0)
except Exception:
    print(0, 0)
PY
)
read -r popup_w popup_h <<<"$bbox_dims"
echo "popup_size=${popup_w:-0}x${popup_h:-0}"

# Crop the changed region (plus a small margin) for eyeballing.
crop=$(python3 - "$AFTER_SHOT" "$bbox" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
raw = sys.argv[2]
try:
    x0, y0, x1, y1 = [int(v) for v in raw.strip("()").split(",")]
except Exception:
    print("0 0 %d %d" % img.size)
    raise SystemExit(0)
pad = 8
print(max(0, x0 - pad), max(0, y0 - pad),
      min(img.size[0], x1 + pad) - max(0, x0 - pad),
      min(img.size[1], y1 + pad) - max(0, y0 - pad))
PY
)
set -- $crop
convert "$AFTER_SHOT" -crop "${3}x${4}+${1}+${2}" +repage -scale 200% \
    "$POPUP_CROP" 2>>/tmp/xinm-import.log || true

# The popup must draw its own surface and glyphs, not just re-expose wallpaper.
# - dark-ink counting stops at panel_top: the padded crop reaches 8 px into the
#   panel band, whose darker top rows would otherwise count as "black ink";
# - it is also inset 8 px: the rounded popup corners and their shadow sit
#   inside the diff bbox and are nearly black too.
counts=$(python3 - "$AFTER_SHOT" "$crop" "$panel_top" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = [int(v) for v in sys.argv[2].split()]
panel_top = int(sys.argv[3])
img_w, img_h = img.size
inset = 8
ix0, ix1 = min(x + inset, x + w // 2), max(x + w - inset, x + w // 2)
iy1 = max(y + h - inset, y + h // 2)
light = purple = darkink = 0
for py in range(max(0, y + inset), min(img_h, iy1, panel_top)):
    for px in range(max(0, ix0), min(img_w, ix1)):
        r, g, b = img.getpixel((px, py))
        if r + g + b >= 560 and b >= 180:
            light += 1
        if 90 <= r <= 190 and 35 <= g <= 120 and b >= 185:
            purple += 1
        # Black ink (headings, symbolic icons) on the dark purple surface is
        # what the light-palette fallback produced: ~560 px at 1x.
        if r + g + b < 96:
            darkink += 1
print(light, purple, darkink)
PY
)
read -r light purple darkink <<<"$counts"
echo "popup_light_pixels=${light:-0} popup_purple_pixels=${purple:-0} popup_dark_ink_pixels=${darkink:-0}"
# Palette regression guard: the popup must use light ink on its dark surface.
if [ "${darkink:-0}" -gt 150 ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=popup-uses-dark-ink dark_ink_pixels=${darkink:-0}"
    exit 1
fi

if [ "${light:-0}" -lt 60 ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=popup-has-no-glyphs light=${light:-0}"
    exit 1
fi

# Compactness guard: the hidden-items page must hug its grid instead of the
# upstream fixed 24x24 gridUnit square (444x452 for any number of entries).
# One hidden entry is a single full-width row: stay within 400x240. The lower
# bound catches a collapsed popup that would hide the row instead of sizing to
# it (heading + one delegate row is still well above 60px).
if [ "${popup_w:-0}" -lt 60 ] || [ "${popup_h:-0}" -lt 60 ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=popup-too-small size=${popup_w:-0}x${popup_h:-0}"
    exit 1
fi
if [ "${popup_w:-9999}" -gt 400 ] || [ "${popup_h:-9999}" -gt 240 ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=popup-not-compact size=${popup_w:-0}x${popup_h:-0}"
    exit 1
fi

# Escape is not delivered to a Plasma popup that never got keyboard focus in
# this session, so close it the way a user would: click the same chevron again.
ex=${expander_at%%,*}
ey=${expander_at#*,}
xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root /tmp/xinm-expander-closed.png 2>>/tmp/xinm-import.log || true
closed_diff=$(python3 - /tmp/xinm-expander-closed.png "$BEFORE_SHOT" <<'PY'
import sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
print(sum(1 for v in diff.getdata() if v))
PY
)
echo "changed_pixels_after_toggle=${closed_diff:-unknown}"
if [ "${closed_diff:-99999}" -ge 1200 ]; then
    echo "status=failed reason=popup-wont-close changed=${closed_diff:-unknown}"
    exit 1
fi
echo "status=popup-open-and-closes"
