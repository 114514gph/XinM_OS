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

# ---------------------------------------------------------------------------
# Applet-page pass: clicking a hidden entry must switch the popup from the
# hidden-items grid to that applet's own full representation inside
# PlasmoidPopupsContainer, not just toggle a checkbox. The Notifications
# plasmoid has a fullRepresentation, so a click on its row has to:
#   1. grow the popup back to the upstream 24x24 gridUnit square (the compact
#      hidden-list sizing only applies while the grid is showing),
#   2. replace the heading "Status and Notifications" with the applet title
#      and add the back button to its left,
#   3. draw the applet page content with light ink on the dark surface,
#   4. return to the compact hidden list (and shrink back to it) when the
#      back button is clicked, after which the chevron still closes it.
# ---------------------------------------------------------------------------
APPLET_BASE=/tmp/xinm-expander-applet-base.png
APPLET_BACK=/tmp/xinm-expander-applet-back.png
APPLET_SHOT="$SHOT_DIR/xinm-plasma-tray-applet.png"
APPLET_CROP="$SHOT_DIR/xinm-plasma-tray-applet-crop.png"

xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root "$APPLET_BASE" 2>>/tmp/xinm-import.log || true

# Click the first entry row (second light band: heading, then the row's icon
# and label). Horizontal centre of the popup lands inside the row's hit area.
row_point=$(python3 - "$APPLET_BASE" "$bbox" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x0, y0, x1, y1 = [int(v) for v in sys.argv[2].strip("()").split(",")]


def is_light(p):
    r, g, b = p
    return r + g + b >= 560 and b >= 180


rows = []
for y in range(y0, y1):
    n = 0
    for x in range(x0, x1):
        if is_light(img.getpixel((x, y))):
            n += 1
    rows.append((y, n))
bands = []
run = None
gap = 0
for y, n in rows:
    if n >= 3:
        if run is None:
            run = [y, y, n]
        else:
            run[1] = y
            run[2] += n
        gap = 0
    elif run is not None:
        gap += 1
        if gap > 3:
            bands.append(tuple(run))
            run = None
            gap = 0
if run is not None:
    bands.append(tuple(run))
kept = [b for b in bands if (b[1] - b[0] + 1) >= 6 and b[2] >= 40]
if len(kept) < 2:
    print("none")
else:
    row = kept[1]
    print("%d %d" % ((x0 + x1) // 2, (row[0] + row[1]) // 2))
PY
)
echo "applet_row_point=${row_point:-none}"
if [ "$row_point" = "none" ] || [ -z "$row_point" ]; then
    xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=applet-base-not-open-or-no-row"
    exit 1
fi
read -r row_x row_y <<<"$row_point"
xdotool mousemove "$row_x" "$row_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 3
import -window root "$APPLET_SHOT" 2>>/tmp/xinm-import.log || true

applet_metrics=$(python3 - "$BEFORE_SHOT" "$APPLET_SHOT" "$panel_top" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
panel_top = int(sys.argv[3])
w, h = before.size
area_b = before.crop((0, 0, w, min(panel_top, h)))
area_a = after.crop((0, 0, w, min(panel_top, h)))
mask = ImageChops.difference(area_b, area_a).convert("L").point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox()
if not box:
    print("0 - 0 0 0 0 0 0")
    raise SystemExit(0)
x0, y0, x1, y1 = box


def is_light(p):
    r, g, b = p
    return r + g + b >= 560 and b >= 180


rows = []
for y in range(y0, min(y1, panel_top)):
    n = 0
    for x in range(x0, x1):
        if is_light(after.getpixel((x, y))):
            n += 1
    rows.append((y, n))
bands = []
run = None
gap = 0
for y, n in rows:
    if n >= 3:
        if run is None:
            run = [y, y, n]
        else:
            run[1] = y
            run[2] += n
        gap = 0
    elif run is not None:
        gap += 1
        if gap > 3:
            bands.append(tuple(run))
            run = None
            gap = 0
if run is not None:
    bands.append(tuple(run))
kept = [b for b in bands if (b[1] - b[0] + 1) >= 6 and b[2] >= 40]
# Heading band clusters. The compact list heading is "Status and
# Notifications" plus configure/pin buttons; the applet page heading is
# [back chevron] [applet title] [configure] [pin]: the leftmost cluster
# shrinks from the word "Status" (~36 px) to an arrow icon (~10 px) and the
# title cluster is the applet's own name.
hclusters = []
if kept:
    hy0, hy1 = kept[0][0], kept[0][1]
    cols = set()
    for y in range(hy0, hy1 + 1):
        for x in range(x0, x1):
            if is_light(after.getpixel((x, y))):
                cols.add(x)
    xs = sorted(cols)
    cur = []
    for x in xs:
        if cur and x - cur[-1] > 6:
            hclusters.append(cur)
            cur = []
        cur.append(x)
    if cur:
        hclusters.append(cur)
hcount = len(hclusters)
w0 = (hclusters[0][-1] - hclusters[0][0] + 1) if hcount >= 1 else 0
w1 = (hclusters[1][-1] - hclusters[1][0] + 1) if hcount >= 2 else 0
inset = 8
light = darkink = 0
for py in range(y0 + inset, min(y1 - inset, panel_top)):
    for px in range(x0 + inset, max(x0 + inset + 1, x1 - inset)):
        r, g, b = after.getpixel((px, py))
        if r + g + b >= 560 and b >= 180:
            light += 1
        if r + g + b < 96:
            darkink += 1
print(pixels, "%d,%d,%d,%d" % (x0, y0, x1, y1), x1 - x0, y1 - y0,
      light, darkink, len(kept), hcount, w0, w1)
PY
)
read -r applet_changed applet_bbox applet_w applet_h applet_light applet_darkink applet_bands applet_hclusters applet_back_icon_w applet_title_w <<<"$applet_metrics"
echo "applet_changed_pixels=${applet_changed:-0} applet_bbox=${applet_bbox:--} applet_popup_size=${applet_w:-0}x${applet_h:-0}"
echo "applet_light_pixels=${applet_light:-0} applet_dark_ink_pixels=${applet_darkink:-0} applet_bands=${applet_bands:-0}"
echo "applet_heading_clusters=${applet_hclusters:-0} applet_back_icon_width=${applet_back_icon_w:-0} applet_title_width=${applet_title_w:-0}"

applet_fail=""
if [ "${applet_changed:-0}" -lt 1200 ]; then
    applet_fail="applet-page-not-opened changed=${applet_changed:-0}"
elif [ "${applet_w:-0}" -lt 400 ] || [ "${applet_h:-0}" -lt 400 ]; then
    applet_fail="applet-page-not-full-size size=${applet_w:-0}x${applet_h:-0}"
elif [ "${applet_w:-9999}" -gt 520 ] || [ "${applet_h:-9999}" -gt 540 ]; then
    applet_fail="applet-page-too-large size=${applet_w:-0}x${applet_h:-0}"
elif [ "${applet_darkink:-0}" -gt 150 ]; then
    applet_fail="applet-page-uses-dark-ink dark_ink_pixels=${applet_darkink:-0}"
elif [ "${applet_light:-0}" -lt 200 ]; then
    applet_fail="applet-page-has-no-glyphs light=${applet_light:-0}"
elif [ "${applet_bands:-0}" -lt 2 ]; then
    applet_fail="applet-page-missing-content bands=${applet_bands:-0}"
elif [ "${applet_hclusters:-0}" -lt 4 ] || [ "${applet_back_icon_w:-99}" -gt 14 ] || [ "${applet_title_w:-0}" -lt 60 ]; then
    applet_fail="applet-page-title-not-switched clusters=${applet_hclusters:-0} w0=${applet_back_icon_w:-0} w1=${applet_title_w:-0}"
fi
if [ -n "$applet_fail" ]; then
    xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=$applet_fail"
    exit 1
fi

applet_crop=$(python3 - "$APPLET_SHOT" "$applet_bbox" <<'PY'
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
set -- $applet_crop
convert "$APPLET_SHOT" -crop "${3}x${4}+${1}+${2}" +repage -scale 200% \
    "$APPLET_CROP" 2>>/tmp/xinm-import.log || true

# Back button: leftmost light cluster in the heading band (the go-previous
# icon sits left of the title). Clicking it must return to the compact hidden
# list and the popup must shrink back to the single-entry size.
back_point=$(python3 - "$APPLET_SHOT" "$applet_bbox" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x0, y0, x1, y1 = [int(v) for v in sys.argv[2].split(",")]


def is_light(p):
    r, g, b = p
    return r + g + b >= 560 and b >= 180


rows = []
for y in range(y0, y1):
    xs = [x for x in range(x0, x1) if is_light(img.getpixel((x, y)))]
    rows.append((y, xs))
bands = []
run = None
gap = 0
for y, xs in rows:
    if len(xs) >= 3:
        if run is None:
            run = [y, y]
        else:
            run[1] = y
        gap = 0
    elif run is not None:
        gap += 1
        if gap > 3:
            bands.append(tuple(run))
            run = None
            gap = 0
if run is not None:
    bands.append(tuple(run))
kept = [b for b in bands if (b[1] - b[0] + 1) >= 6]
if not kept:
    print("none")
    raise SystemExit(0)
hy0, hy1 = kept[0]
cols = set()
for y in range(hy0, hy1 + 1):
    for x in range(x0, x1):
        if is_light(img.getpixel((x, y))):
            cols.add(x)
xs = sorted(cols)
clusters = []
cur = []
for x in xs:
    if cur and x - cur[-1] > 6:
        clusters.append(cur)
        cur = []
    cur.append(x)
if cur:
    clusters.append(cur)
if not clusters:
    print("none")
else:
    c = clusters[0]
    print("%d %d" % ((c[0] + c[-1]) // 2, (hy0 + hy1) // 2))
PY
)
echo "applet_back_point=${back_point:-none}"
if [ "$back_point" = "none" ] || [ -z "$back_point" ]; then
    xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=applet-back-button-not-found"
    exit 1
fi
read -r back_x back_y <<<"$back_point"
xdotool mousemove "$back_x" "$back_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 3
import -window root "$APPLET_BACK" 2>>/tmp/xinm-import.log || true

# Back on the hidden list the popup has to be compact again: the diff against
# the desktop must cover only the single-entry box (a window that kept the
# applet page's 444x444 size would draw its border there and fail the size
# bounds). The first row is focused now and carries Plasma's purple highlight
# outline; that is the expected keyboard focus on return, not a layout change,
# so this compares geometry/content instead of requiring pixel equality with
# the freshly-opened popup.
back_metrics=$(python3 - "$BEFORE_SHOT" "$APPLET_BACK" "$panel_top" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
panel_top = int(sys.argv[3])
w, h = before.size
mask = ImageChops.difference(before.crop((0, 0, w, min(panel_top, h))),
                             after.crop((0, 0, w, min(panel_top, h)))).convert("L")
mask = mask.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox()
if not box:
    print("0 - 0 0 0 0 0 0")
    raise SystemExit(0)
x0, y0, x1, y1 = box


def is_light(p):
    r, g, b = p
    return r + g + b >= 560 and b >= 180


light = darkink = highlight = 0
for py in range(y0 + 8, max(y0 + 9, y1 - 8)):
    for px in range(x0 + 8, max(x0 + 9, x1 - 8)):
        r, g, b = after.getpixel((px, py))
        if is_light((r, g, b)):
            light += 1
        if r + g + b < 96:
            darkink += 1
for py in range(y0, y1):
    for px in range(x0, x1):
        r, g, b = after.getpixel((px, py))
        # XinM purple accent #A855F7: row highlight outline on return.
        if abs(r - 168) <= 4 and abs(g - 85) <= 4 and abs(b - 247) <= 4:
            highlight += 1
rows = []
for y in range(y0, y1):
    n = sum(1 for x in range(x0, x1) if is_light(after.getpixel((x, y))))
    rows.append((y, n))
bands = []
run = None
gap = 0
for y, n in rows:
    if n >= 3:
        if run is None:
            run = [y, y, n]
        else:
            run[1] = y
            run[2] += n
        gap = 0
    elif run is not None:
        gap += 1
        if gap > 3:
            bands.append(tuple(run))
            run = None
            gap = 0
if run is not None:
    bands.append(tuple(run))
kept = [b for b in bands if (b[1] - b[0] + 1) >= 6 and b[2] >= 40]
print(pixels, "%d,%d,%d,%d" % (x0, y0, x1, y1), x1 - x0, y1 - y0,
      light, darkink, len(kept), highlight)
PY
)
read -r back_changed back_bbox back_w back_h back_light back_darkink back_bands back_highlight <<<"$back_metrics"
echo "applet_back_changed_pixels=${back_changed:-0} applet_back_bbox=${back_bbox:--} applet_back_popup_size=${back_w:-0}x${back_h:-0}"
echo "applet_back_light_pixels=${back_light:-0} applet_back_dark_ink_pixels=${back_darkink:-0} applet_back_bands=${back_bands:-0} applet_back_highlight_pixels=${back_highlight:-0}"

back_fail=""
if [ "${back_changed:-0}" -lt 1200 ]; then
    back_fail="applet-back-closed-popup changed=${back_changed:-0}"
elif [ "${back_w:-0}" -lt 60 ] || [ "${back_h:-0}" -lt 60 ] || [ "${back_w:-9999}" -gt 400 ] || [ "${back_h:-9999}" -gt 240 ]; then
    back_fail="applet-back-not-compact size=${back_w:-0}x${back_h:-0}"
elif [ "${back_darkink:-0}" -gt 150 ]; then
    back_fail="applet-back-uses-dark-ink dark_ink_pixels=${back_darkink:-0}"
elif [ "${back_light:-0}" -lt 300 ]; then
    back_fail="applet-back-has-no-glyphs light=${back_light:-0}"
elif [ "${back_bands:-0}" -lt 2 ]; then
    back_fail="applet-back-missing-heading-or-row bands=${back_bands:-0}"
fi
if [ -n "$back_fail" ]; then
    xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=$back_fail"
    exit 1
fi

# Close the compact popup from the returned state with the chevron.
xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root /tmp/xinm-expander-applet-closed.png 2>>/tmp/xinm-import.log || true
applet_closed_diff=$(python3 - /tmp/xinm-expander-applet-closed.png "$BEFORE_SHOT" <<'PY'
import sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
print(sum(1 for v in diff.getdata() if v))
PY
)
echo "applet_changed_pixels_after_close=${applet_closed_diff:-unknown}"
if [ "${applet_closed_diff:-99999}" -ge 1200 ]; then
    echo "status=failed reason=applet-popup-wont-close changed=${applet_closed_diff:-unknown}"
    exit 1
fi
echo "applet_status=popup-applet-page-ok size=${applet_w}x${applet_h} clusters=${applet_hclusters} back_icon=${applet_back_icon_w} title=${applet_title_w} back_size=${back_w}x${back_h} highlight=${back_highlight}"

# ---------------------------------------------------------------------------
# Multi-entry pass ("Status and Notifications" with more than one hidden item).
# The compact single-item case above exercises columns=1. With two or more
# entries the grid switches to two columns and ceil(count / columns) rows, so
# the popup has to grow by the extra row(s) while staying inside the compact
# bounds instead of falling back to the upstream 24 gridUnit square.
#
# Fixture: xinm-sni-passive-probe registers three real StatusNotifierItems in
# the Passive state. Passive items are what the expander lists (the tray's
# effectiveStatus puts them into hiddenModel), unlike the Active SNI tests that
# live in the panel; with the Notifications plasmoid that makes four entries,
# a 2x2 grid.
SCRIPT_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
PROBE="${PREFIX:-$SCRIPT_ROOT/host-build/kf6-install}/bin/xinm-sni-passive-probe"
MULTI_SHOT="$SHOT_DIR/xinm-plasma-tray-expander-multi.png"
MULTI_CROP="$SHOT_DIR/xinm-plasma-tray-expander-multi-crop.png"
MULTI_BEFORE=/tmp/xinm-expander-multi-before.png
MULTI_AFTER=/tmp/xinm-expander-multi-after.png

if [ ! -x "$PROBE" ]; then
    echo "multi_status=skipped reason=probe-missing probe=$PROBE"
    exit 0
fi

"$PROBE" --count 3 --id-prefix xinm-sni-passive --title-prefix "Hidden Probe" \
    --icon xinm-sni-probe --status passive >/tmp/xinm-sni-passive-probe.log 2>&1 &
PROBE_PID=$!
trap '[ -n "${PROBE_PID:-}" ] && kill "$PROBE_PID" 2>/dev/null || true' EXIT

# Wait until the watcher lists all three probe items and reports them Passive.
passive_seen=0
for _ in $(seq 1 20); do
    passive_seen=0
    items=$(gdbus call --session --dest org.kde.StatusNotifierWatcher \
        --object-path /StatusNotifierWatcher \
        --method org.freedesktop.DBus.Properties.Get \
        org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null || true)
    for candidate in $(printf '%s' "$items" | grep -oE ':[0-9][0-9.]*/StatusNotifierItem' || true); do
        svc=${candidate%%/*}
        path=/${candidate#*/}
        id=$(gdbus call --session --dest "$svc" --object-path "$path" \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierItem Id 2>/dev/null || true)
        case "$id" in
            *xinm-sni-passive-*)
                status=$(gdbus call --session --dest "$svc" --object-path "$path" \
                    --method org.freedesktop.DBus.Properties.Get \
                    org.kde.StatusNotifierItem Status 2>/dev/null || true)
                case "$status" in
                    *Passive*) passive_seen=$((passive_seen + 1)) ;;
                esac
                ;;
        esac
    done
    [ "$passive_seen" -ge 3 ] && break
    sleep 1
done
echo "multi_passive_registered=${passive_seen:-0}"
if [ "$passive_seen" -lt 3 ]; then
    echo "probe_log=$(tail -2 /tmp/xinm-sni-passive-probe.log 2>/dev/null | tr '\n' ' ')"
    echo "status=failed reason=multi-probe-not-registered registered=${passive_seen:-0}"
    exit 1
fi
# Give the tray model a moment to repopulate hiddenModel and the popup to
# settle its new implicit size.
sleep 5
import -window root "$MULTI_BEFORE" 2>>/tmp/xinm-import.log || true
xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
sleep 3
import -window root "$MULTI_AFTER" 2>>/tmp/xinm-import.log || true

multi_diff_info=$(python3 - "$MULTI_BEFORE" "$MULTI_AFTER" "$panel_top" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
panel_top = int(sys.argv[3])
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
read -r multi_diff_pixels multi_bbox <<<"$multi_diff_info"
echo "multi_changed_pixels=${multi_diff_pixels:-0} multi_bbox=${multi_bbox:--}"
if [ "${multi_diff_pixels:-0}" -lt 1200 ]; then
    echo "status=failed reason=multi-popup-not-opened changed=${multi_diff_pixels:-0}"
    exit 1
fi
cp "$MULTI_AFTER" "$MULTI_SHOT" 2>/dev/null || true

multi_dims=$(python3 - "$multi_bbox" <<'PY'
import sys
raw = sys.argv[1].strip("()")
try:
    x0, y0, x1, y1 = [int(v) for v in raw.split(",")]
    print(x1 - x0, y1 - y0)
except Exception:
    print(0, 0)
PY
)
read -r multi_w multi_h <<<"$multi_dims"
echo "multi_popup_size=${multi_w:-0}x${multi_h:-0} single_popup_size=${popup_w:-0}x${popup_h:-0}"

multi_crop=$(python3 - "$MULTI_AFTER" "$multi_bbox" <<'PY'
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
set -- $multi_crop
convert "$MULTI_AFTER" -crop "${3}x${4}+${1}+${2}" +repage -scale 200% \
    "$MULTI_CROP" 2>>/tmp/xinm-import.log || true

multi_counts=$(python3 - "$MULTI_AFTER" "$multi_crop" "$panel_top" <<'PY'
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
        if r + g + b < 96:
            darkink += 1
print(light, purple, darkink)
PY
)
read -r multi_light multi_purple multi_darkink <<<"$multi_counts"
echo "multi_popup_light_pixels=${multi_light:-0} multi_popup_purple_pixels=${multi_purple:-0} multi_popup_dark_ink_pixels=${multi_darkink:-0}"

# Count visible text rows (horizontal bands of light glyphs) inside the popup
# bbox and how much space is left below the last one. A 2x2 grid is heading +
# two item rows = three bands; if the popup failed to grow, the second row is
# clipped or scrolled out and the bottom margin collapses.
bands_info=$(python3 - "$MULTI_AFTER" "$multi_bbox" "$panel_top" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
raw = sys.argv[2].strip("()")
try:
    x0, y0, x1, y1 = [int(v) for v in raw.split(",")]
except Exception:
    print("0 - 0")
    raise SystemExit(0)
y1 = min(y1, int(sys.argv[3]))
rows = []
for y in range(y0, y1):
    n = 0
    for x in range(x0, x1):
        r, g, b = img.getpixel((x, y))
        if r + g + b >= 560 and b >= 180:
            n += 1
    rows.append((y, n))

bands = []
run = None
gap = 0
for y, n in rows:
    if n >= 3:
        if run is None:
            run = [y, y, n]
        else:
            run[1] = y
            run[2] += n
        gap = 0
    elif run is not None:
        gap += 1
        if gap > 3:
            bands.append(tuple(run))
            run = None
            gap = 0
if run is not None:
    bands.append(tuple(run))
kept = [b for b in bands if (b[1] - b[0] + 1) >= 6 and b[2] >= 40]
margin = (y1 - kept[-1][1]) if kept else 0
print(len(kept), ",".join("%d-%d" % (b[0], b[1]) for b in kept) or "-", margin)
PY
)
read -r multi_bands multi_band_ys multi_bottom_margin <<<"$bands_info"
echo "multi_popup_bands=${multi_bands:-0} multi_popup_band_ys=${multi_band_ys:--} multi_popup_bottom_margin=${multi_bottom_margin:-0}"

multi_fail=""
if [ "${multi_darkink:-0}" -gt 150 ]; then
    multi_fail="multi-popup-uses-dark-ink"
elif [ "${multi_light:-0}" -lt 60 ]; then
    multi_fail="multi-popup-has-no-glyphs"
elif [ "${multi_w:-0}" -le "${popup_w:-0}" ] || [ "${multi_h:-0}" -le "${popup_h:-0}" ]; then
    multi_fail="multi-popup-did-not-grow size=${multi_w:-0}x${multi_h:-0} single=${popup_w:-0}x${popup_h:-0}"
elif [ "${multi_w:-9999}" -gt 400 ] || [ "${multi_h:-9999}" -gt 240 ]; then
    multi_fail="multi-popup-not-compact size=${multi_w:-0}x${multi_h:-0}"
elif [ "${multi_bands:-0}" -lt 3 ]; then
    multi_fail="multi-popup-missing-rows bands=${multi_bands:-0} ys=${multi_band_ys:--}"
elif [ "${multi_bottom_margin:-0}" -lt 3 ]; then
    multi_fail="multi-popup-row-clipped margin=${multi_bottom_margin:-0}"
fi
if [ -n "$multi_fail" ]; then
    xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
    echo "status=failed reason=$multi_fail"
    exit 1
fi

# Close it the same way (click the chevron again) and require the desktop to
# return to the pre-click state.
xdotool mousemove "$ex" "$ey" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root /tmp/xinm-expander-multi-closed.png 2>>/tmp/xinm-import.log || true
multi_closed_diff=$(python3 - /tmp/xinm-expander-multi-closed.png "$MULTI_BEFORE" <<'PY'
import sys
from PIL import Image, ImageChops

a = Image.open(sys.argv[1]).convert("RGB")
b = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(a, b).convert("L").point(lambda v: 255 if v > 24 else 0)
print(sum(1 for v in diff.getdata() if v))
PY
)
echo "multi_changed_pixels_after_toggle=${multi_closed_diff:-unknown}"
if [ "${multi_closed_diff:-99999}" -ge 1200 ]; then
    echo "status=failed reason=multi-popup-wont-close changed=${multi_closed_diff:-unknown}"
    exit 1
fi
kill "$PROBE_PID" 2>/dev/null || true
wait "$PROBE_PID" 2>/dev/null || true
PROBE_PID=""
echo "multi_status=popup-multi-ok rows=${multi_bands:-0} size=${multi_w:-0}x${multi_h:-0}"
