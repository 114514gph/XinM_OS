#!/bin/bash
# Verify the "System Tray Settings" dialog (right click the tray expander ->
# "Configure System Tray..."), including the Entries page that used to freeze
# the whole shell.
#
# Three separate defects met here:
#   * the plasma/containmentactions plugins were never built, so a right click
#     on the expander or on the panel showed no menu at all and the dialog
#     could not be reached (scripts/build-containmentactions.sh);
#   * switching to Entries blocked the plasmashell GUI thread inside access()
#     for tens of seconds: a stale icon-theme.cache made QIconLoader walk all
#     649 hicolor directories for every SNI item whose iconName is not a theme
#     icon (scripts/refresh-icon-cache.sh);
#   * ConfigEntries.qml reported
#     "KSortFilterProxyModel: Binding loop detected for property sourceModel".
#
# What is checked:
#   1. right click on the expander opens a menu (diff bbox, first row is the
#      "Configure System Tray..." action);
#   2. clicking the first row opens a window titled "System Tray Settings";
#   3. its General page renders (sidebar + content);
#   4. clicking "Entries" switches the page in bounded time: the dialog region
#      changes within MAX_SWITCH_MS and plasmashell answers
#      PlasmaShell.evaluateScript again right after (before the fix the thread
#      stayed blocked in access() and D-Bus calls timed out);
#   5. the Entries page shows the entry list (last screenshot is kept) and no
#      KSortFilterProxyModel binding-loop warning was logged;
#   6. Cancel closes the dialog again and the desktop returns to baseline.
#
# usage: tray-settings-dialog-test.sh SHOT_DIR [SCREENSHOT]
set -uo pipefail

SHOT_DIR=${1:?usage: tray-settings-dialog-test.sh SHOT_DIR [SCREENSHOT]}
SHOT=${2:-$SHOT_DIR/xinm-plasma-xembed.png}
MENU_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-menu.png"
GENERAL_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-general.png"
GENERAL_CROP="$SHOT_DIR/xinm-plasma-tray-settings-general-crop.png"
ENTRIES_SHOT="$SHOT_DIR/xinm-plasma-tray-settings-entries.png"
ENTRIES_CROP="$SHOT_DIR/xinm-plasma-tray-settings-entries-crop.png"
BEFORE=/tmp/xinm-tray-settings-before.png
POLL=/tmp/xinm-tray-settings-poll.png
AFTER=/tmp/xinm-tray-settings-after.png
XDOTOOL_LOG=/tmp/xinm-xdotool.log
PLASMA_LOG=${XINM_PLASMASHELL_LOG:-/tmp/xinm-plasmashell.log}
# Bounds. With the fixes the page switch lands inside a second and the shell
# answers immediately; before them it never finished (the manual probe was
# still stuck in access() after minutes).
MAX_SWITCH_MS=${XINM_TRAY_SETTINGS_MAX_SWITCH_MS:-15000}

if ! command -v xdotool >/dev/null 2>&1 || ! command -v xwininfo >/dev/null 2>&1 \
   || ! command -v import >/dev/null 2>&1; then
    echo "status=skipped reason=tools-missing"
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

dialog_window() {
    local id
    id=$(xdotool search --onlyvisible --name '^System Tray Settings$' 2>/dev/null | head -1)
    if [ -z "$id" ]; then
        id=$(xwininfo -root -tree 2>/dev/null | grep '"System Tray Settings"' | head -1 | awk '{print $1}')
    fi
    printf '%s' "$id"
}

# ---------------------------------------------------------------- geometry --
# Clean baseline: close whatever the previous tray test left, park the pointer.
xdotool mousemove 900 400 click 1 2>>"$XDOTOOL_LOG" || true
sleep 1
xdotool key Escape 2>>"$XDOTOOL_LOG" || true
sleep 1

panel=$(python3 - <<'PY'
import re
import subprocess

try:
    tree = subprocess.run(["xwininfo", "-root", "-tree"], capture_output=True,
                          text=True, timeout=20).stdout
    screen = subprocess.run(["xdotool", "getdisplaygeometry"], capture_output=True,
                            text=True, timeout=10).stdout.split()
    screen_w, screen_h = int(screen[0]), int(screen[1])
except Exception:
    print("0 0 0 0")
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
print(top, height, screen_w, screen_h)
PY
)
read -r panel_top panel_height screen_w screen_h <<<"$panel"
panel_top=${panel_top:-0}
panel_height=${panel_height:-0}
screen_w=${screen_w:-0}
screen_h=${screen_h:-0}
echo "panel_top=$panel_top panel_height=$panel_height screen=${screen_w}x${screen_h}"

# The expander chevron sits immediately left of the rightmost widget (clock),
# same derivation as tray-expander-test.sh.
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
else
    chevron_x=$(( screen_w - 69 ))
fi
chevron_y=$(( panel_top + panel_height / 2 ))
echo "chevron_at=${chevron_x},${chevron_y}"

# ------------------------------------------------------------- context menu --
import -window root "$BEFORE" 2>>/tmp/xinm-import.log || true
xdotool mousemove "$chevron_x" "$chevron_y" click 3 2>>"$XDOTOOL_LOG" || true
sleep 2
import -window root "$MENU_SHOT" 2>>/tmp/xinm-import.log || true

menu_info=$(python3 - "$BEFORE" "$MENU_SHOT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
mask = diff.point(lambda v: 255 if v > 24 else 0)
pixels = sum(1 for v in mask.getdata() if v)
box = mask.getbbox() or (0, 0, 0, 0)
print(pixels, *box)
PY
)
read -r menu_pixels menu_x0 menu_y0 menu_x1 menu_y1 <<<"$menu_info"
menu_w=$(( menu_x1 - menu_x0 ))
menu_h=$(( menu_y1 - menu_y0 ))
echo "menu_changed_pixels=${menu_pixels:-0} menu_bbox=${menu_x0},${menu_y0}..${menu_x1},${menu_y1} menu_size=${menu_w}x${menu_h}"

if [ "${menu_pixels:-0}" -lt 1500 ] || [ "$menu_h" -lt 50 ] || [ "$menu_w" -lt 100 ]; then
    echo "status=failed reason=no-context-menu"
    exit 1
fi
# The menu is anchored at the pointer and hugs the right screen edge; a popup
# that opened somewhere else is not the expander's menu.
if [ "$menu_x1" -lt $(( screen_w - 400 )) ] || [ "$menu_y0" -lt $(( panel_top - 160 )) ]; then
    echo "status=failed reason=menu-not-at-expander"
    exit 1
fi

# First action row: measured on the Fusion QMenu (row text spans y0+13..y0+22,
# text column starts at x0+34). Clicking it opens "System Tray Settings".
item_x=$(( menu_x0 + 40 ))
item_y=$(( menu_y0 + 17 ))
echo "menu_first_item_at=${item_x},${item_y}"
xdotool mousemove "$item_x" "$item_y" click 1 2>>"$XDOTOOL_LOG" || true

win=""
for _ in $(seq 1 15); do
    sleep 1
    win=$(dialog_window)
    [ -n "$win" ] && break
done
if [ -z "$win" ]; then
    echo "status=failed reason=no-settings-dialog"
    exit 1
fi
echo "dialog_window=$win"
sleep 2
# No window manager under Xvfb: move the dialog off the origin so the archived
# screenshot shows it on the XinM wallpaper instead of covering the corner.
xdotool windowmove "$win" 600 270 2>/dev/null || true
sleep 1
eval "$(xdotool getwindowgeometry --shell "$win" 2>/dev/null || true)"
X=${X:-0}; Y=${Y:-0}; WIDTH=${WIDTH:-0}; HEIGHT=${HEIGHT:-0}
if [ "$WIDTH" -lt 200 ] || [ "$HEIGHT" -lt 200 ]; then
    echo "status=failed reason=bad-dialog-geometry geometry=${WIDTH}x${HEIGHT}+${X}+${Y}"
    exit 1
fi
echo "dialog_geometry=${WIDTH}x${HEIGHT}+${X}+${Y}"

# ------------------------------------------------------------- General page --
sleep 1
import -window root "$GENERAL_SHOT" 2>>/tmp/xinm-import.log || true

general_changed=$(python3 - "$BEFORE" "$GENERAL_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[3:7])
box = (max(0, x), max(0, y), min(before.size[0], x + w), min(before.size[1], y + h))
diff = ImageChops.difference(before.crop(box), after.crop(box)).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
)
echo "general_page_changed_pixels=${general_changed:-0}"

python3 - "$GENERAL_SHOT" "$GENERAL_CROP" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY

if [ "${general_changed:-0}" -lt 20000 ]; then
    echo "status=failed reason=general-page-not-painted"
    exit 1
fi

# ------------------------------------------------------- Entries page switch --
# Coordinates inside the 720x540 dialog (see the archived General screenshot):
# sidebar column centre x=63, Entries row y=100.
entries_x=$(( X + WIDTH * 63 / 720 ))
entries_y=$(( Y + HEIGHT * 100 / 540 ))
echo "entries_item_at=${entries_x},${entries_y}"

page_diff() {
    python3 - "$GENERAL_SHOT" "$1" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[3:7])
box = (max(0, x), max(0, y), min(before.size[0], x + w), min(before.size[1], y + h))
diff = ImageChops.difference(before.crop(box), after.crop(box)).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
}

click_ms=$(date +%s%3N)
xdotool mousemove "$entries_x" "$entries_y" click 1 2>>"$XDOTOOL_LOG" || true

first_change_ms=""
deadline_ms=$(( click_ms + MAX_SWITCH_MS ))
while :; do
    sleep 0.5
    import -window root "$POLL" 2>/dev/null || true
    now_ms=$(( $(date +%s%3N) - click_ms ))
    if [ -r "$POLL" ]; then
        changed=$(page_diff "$POLL")
        if [ "${changed:-0}" -ge 12000 ]; then
            first_change_ms=$now_ms
            break
        fi
    fi
    [ "$(date +%s%3N)" -ge "$deadline_ms" ] && break
done
echo "entries_page_change_ms=${first_change_ms:-timeout}"

# The GUI thread must answer again as soon as (or before) the new page shows.
# Before the fix this D-Bus call never returned while the page was being built.
alive=""
if [ -n "$first_change_ms" ]; then
    for _ in $(seq 1 20); do
        if timeout 3 gdbus call --session --dest org.kde.plasmashell \
            --object-path /PlasmaShell \
            --method org.kde.PlasmaShell.evaluateScript "'1+1'" >/dev/null 2>&1; then
            alive=1
            break
        fi
        sleep 0.5
    done
fi
echo "shell_responsive_after_entries=${alive:-no}"
if [ -n "$alive" ]; then
    t0=$(date +%s%3N)
    timeout 3 gdbus call --session --dest org.kde.plasmashell \
        --object-path /PlasmaShell \
        --method org.kde.PlasmaShell.evaluateScript "'1+1'" >/dev/null 2>&1 || true
    echo "shell_ping_latency_ms=$(( $(date +%s%3N) - t0 ))"
else
    echo "shell_ping_latency_ms=timeout"
fi

sleep 1
import -window root "$ENTRIES_SHOT" 2>>/tmp/xinm-import.log || true
entries_changed=$(page_diff "$ENTRIES_SHOT")
echo "entries_page_changed_pixels=${entries_changed:-0}"

python3 - "$ENTRIES_SHOT" "$ENTRIES_CROP" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1])
x, y, w, h = (int(v) for v in sys.argv[3:7])
pad = 8
img.crop((max(0, x - pad), max(0, y - pad),
          min(img.size[0], x + w + pad), min(img.size[1], y + h + pad))).save(sys.argv[2])
PY

# Text rows of the page body: the list headers ("Entry", "Visibility",
# "Keyboard Shortcut"), section headers and one row per entry. General only
# has 4 text bands here; the Entries list has many.
entries_metrics=$(python3 - "$ENTRIES_SHOT" "$X" "$Y" "$WIDTH" "$HEIGHT" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
x, y, w, h = (int(v) for v in sys.argv[2:6])
img_w, img_h = img.size
x0, x1 = max(0, x + 130), min(img_w, x + w - 6)
y0, y1 = max(0, y + 8), min(img_h, y + h - 52)
light = 0
rows = []
for py in range(y0, y1):
    cnt = 0
    for px in range(x0, x1):
        r, g, b = img.getpixel((px, py))
        if r + g + b >= 520:
            cnt += 1
    if cnt:
        light += cnt
    rows.append(cnt)
bands, cur, gap = [], None, 0
for i, cnt in enumerate(rows):
    if cnt > 0:
        cur = [i, i] if cur is None else [cur[0], i]
        gap = 0
    elif cur is not None:
        gap += 1
        if gap > 2:
            if cur[1] - cur[0] >= 3:
                bands.append(tuple(cur))
            cur, gap = None, 0
if cur is not None and cur[1] - cur[0] >= 3:
    bands.append(tuple(cur))
print(light, len(bands))
PY
)
read -r entries_light_pixels entries_text_bands <<<"$entries_metrics"
echo "entries_light_pixels=${entries_light_pixels:-0}"
echo "entries_text_bands=${entries_text_bands:-0}"

# QML must be clean: the binding-loop warning was raised while the page was
# created, and the audit at the end of the session counts every occurrence.
binding_loop=$(grep -c "KSortFilterProxyModel: Binding loop detected" "$PLASMA_LOG" 2>/dev/null || true)
binding_loop=${binding_loop:-0}
echo "binding_loop_warnings=$binding_loop"

# ------------------------------------------------------------ close (Cancel) --
cancel_x=$(( X + WIDTH * 652 / 720 ))
cancel_y=$(( Y + HEIGHT * 518 / 540 ))
echo "cancel_button_at=${cancel_x},${cancel_y}"
xdotool mousemove "$cancel_x" "$cancel_y" click 1 2>>"$XDOTOOL_LOG" || true
sleep 2
still=$(dialog_window)
if [ -n "$still" ]; then
    xdotool key Escape 2>>"$XDOTOOL_LOG" || true
    sleep 1
    still=$(dialog_window)
fi
if [ -n "$still" ]; then
    xdotool windowclose "$still" 2>/dev/null || true
    sleep 1
    still=$(dialog_window)
fi
echo "dialog_closed=$([ -z "$still" ] && echo yes || echo no)"
import -window root "$AFTER" 2>>/tmp/xinm-import.log || true
closed_diff=$(python3 - "$BEFORE" "$AFTER" <<'PY'
import sys
from PIL import Image, ImageChops

before = Image.open(sys.argv[1]).convert("RGB")
after = Image.open(sys.argv[2]).convert("RGB")
diff = ImageChops.difference(before, after).convert("L")
print(sum(1 for v in diff.getdata() if v > 24))
PY
)
echo "closed_changed_pixels=${closed_diff:-0}"

fail=""
[ -z "$first_change_ms" ] && fail="$fail entries-page-timeout"
[ -z "$alive" ] && fail="$fail shell-not-responsive"
[ "${entries_changed:-0}" -lt 12000 ] && fail="$fail entries-page-not-painted"
[ "${entries_text_bands:-0}" -lt 6 ] && fail="$fail entries-list-missing"
[ "$binding_loop" -ne 0 ] && fail="$fail binding-loop"
[ -n "$still" ] && fail="$fail dialog-did-not-close"
[ "${closed_diff:-0}" -gt 2000 ] && fail="$fail desktop-not-restored"

if [ -n "$fail" ]; then
    echo "status=failed reason=${fail# }"
    exit 1
fi
echo "status=settings-dialog-ok"
exit 0