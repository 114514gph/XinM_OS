#!/bin/bash
# Session body used by run-xinm-plasma-xvfb.sh; runs inside dbus-run-session.
set -euo pipefail

: "${PREFIX:?}"
: "${XINM_KDE_ROOT:?}"
: "${WALLPAPER:?}"
SHOT_DIR="${SHOT_DIR:-/tmp}"

MENU_SRC="$XINM_KDE_ROOT/assets/menus/applications.menu"
if [ -f "$MENU_SRC" ]; then
    install -Dm644 "$MENU_SRC" "$PREFIX/etc/xdg/menus/applications.menu"
fi

"$PREFIX/lib/x86_64-linux-gnu/libexec/kactivitymanagerd" >/tmp/xinm-kamd.log 2>&1 &
KAM=$!
sleep 2

"$PREFIX/bin/kbuildsycoca6" --noincremental >/tmp/xinm-sycoca.log 2>&1 || true

"$XINM_KDE_ROOT/build-persist/plasma-workspace/bin/plasmashell" >/tmp/xinm-plasmashell.log 2>&1 &
PS=$!
sleep 8

ready=0
for i in $(seq 1 30); do
    if gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
        --method org.kde.PlasmaShell.evaluateScript "'1+1'" >/dev/null 2>&1; then
        ready=1
        break
    fi
    sleep 1
done
echo "shell_ready=$ready" >/tmp/xinm-shell-ready.log

eval_script() {
    gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
        --method org.kde.PlasmaShell.evaluateScript "'$1'" >/tmp/xinm-eval.log 2>&1 || true
}

eval_script "var d = desktops()[0]; d.wallpaperPlugin = \"org.kde.image\"; d.currentConfigGroup = [\"Wallpaper\", \"org.kde.image\", \"General\"]; d.writeConfig(\"Image\", \"file://$WALLPAPER\"); d.writeConfig(\"FillMode\", 2);"
sleep 2
# Drop whatever panel the default Plasma layout created (its applets are not all
# available in this prefix) and build the single XinM panel instead.
eval_script "panels().forEach(function(p){ p.remove(); });"
sleep 2
eval_script "var p = new Panel(); p.location = \"bottom\"; p.height = 48; p.addWidget(\"org.kde.plasma.kickoff\"); p.addWidget(\"org.kde.plasma.panelspacer\"); p.addWidget(\"org.xinm.status\"); p.addWidget(\"org.xinm.clock\");"
sleep 5
import -window root "$SHOT_DIR/xinm-plasma-xinm.png" 2>/tmp/xinm-import.log || true

# Open the native kickoff menu. It now defaults to the "All Applications" row.
xdotool mousemove 34 1054 click 1 2>/tmp/xinm-xdotool.log || true
sleep 8
import -window root "$SHOT_DIR/xinm-plasma-kickoff.png" 2>>/tmp/xinm-import.log || true
# Category rows in the sidebar: Internet ~ y=696, Favorites ~ y=580.
xdotool mousemove 110 696 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
import -window root "$SHOT_DIR/xinm-plasma-kickoff-category.png" 2>>/tmp/xinm-import.log || true
xdotool mousemove 110 580 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
import -window root "$SHOT_DIR/xinm-plasma-kickoff-favorites.png" 2>>/tmp/xinm-import.log || true
sleep 2
xwininfo -root -tree > /tmp/xinm-windows.txt 2>&1 || true

kill "$PS" "$KAM" 2>/dev/null || true
wait "$PS" 2>/dev/null || true
