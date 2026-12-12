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

# Headless test hygiene: a Chromium killed by an earlier run leaves a stale
# SingletonLock in the default profile, and the next launch refuses to start
# with "profile appears to be in use". Drop the lock only when its pid is dead.
CHROMIUM_PROFILE="$HOME/.config/chromium"
if [ -L "$CHROMIUM_PROFILE/SingletonLock" ]; then
    lock_target=$(readlink "$CHROMIUM_PROFILE/SingletonLock" || true)
    lock_pid=${lock_target##*-}
    if ! kill -0 "$lock_pid" 2>/dev/null; then
        rm -f "$CHROMIUM_PROFILE"/SingletonCookie "$CHROMIUM_PROFILE"/SingletonLock "$CHROMIUM_PROFILE"/SingletonSocket
    fi
fi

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
# Category rows (1920x1080): Games ~ y=660, Favorites ~ y=580.
xdotool mousemove 110 660 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
import -window root "$SHOT_DIR/xinm-plasma-kickoff-category.png" 2>>/tmp/xinm-import.log || true
xdotool mousemove 110 580 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
import -window root "$SHOT_DIR/xinm-plasma-kickoff-favorites.png" 2>>/tmp/xinm-import.log || true

# Footer tab "Places": sidebar should switch to Computer / History / Frequently Used.
xdotool mousemove 110 619 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 2
xdotool mousemove 160 988 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 4
import -window root "$SHOT_DIR/xinm-plasma-places.png" 2>>/tmp/xinm-import.log || true

# Back to Applications, then activate the first entry (Chromium Browser) and
# check that a real window appears: this is the launcher -> KService ->
# KIO::ApplicationLauncherJob chain.
xdotool mousemove 61 988 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
xdotool mousemove 110 619 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 3
xdotool mousemove 300 585 click 1 2>>/tmp/xinm-xdotool.log || true
sleep 15
import -window root "$SHOT_DIR/xinm-plasma-app-launch.png" 2>>/tmp/xinm-import.log || true
{
    echo "== chromium window =="
    for w in $(xdotool search --onlyvisible --name "Chromium" 2>/dev/null | head -5); do
        pid=$(xprop -id "$w" _NET_WM_PID 2>/dev/null | awk '{print $3}')
        echo "window=$w name=$(xdotool getwindowname "$w" 2>/dev/null)"
        echo "geometry=$(xdotool getwindowgeometry --shell "$w" 2>/dev/null | tr '\n' ' ')"
        echo "pid=$pid cmd=$(tr '\0' ' ' < /proc/$pid/cmdline 2>/dev/null | cut -c1-160)"
        if [ -n "$pid" ] && [ "$pid" != "0" ]; then
            kill "$pid" 2>/dev/null || true
        fi
    done
} > /tmp/xinm-app-launch.txt 2>&1 || true

sleep 2

# kglobalaccel + KRunner: the real global-shortcut path. kglobalacceld owns
# org.kde.kglobalaccel, reads share/kglobalaccel/org.kde.krunner.desktop and
# grabs Alt+Space, which launches KRunner through its Exec line. The shortcut
# must bring the overlay up by itself - no manual "krunner query" here.
KGA="$PREFIX/lib/x86_64-linux-gnu/libexec/kglobalacceld"
if [ -x "$KGA" ] && [ -x "$PREFIX/bin/krunner" ]; then
    "$KGA" >/tmp/xinm-kglobalacceld.log 2>&1 &
    KGA_PID=$!
    : > /tmp/xinm-krunner.txt
    sleep 5
    {
        echo "== components =="
        gdbus call --session --dest org.kde.kglobalaccel --object-path /kglobalaccel \
            --method org.kde.KGlobalAccel.allMainComponents 2>&1
        echo "== krunner shortcut infos =="
        gdbus call --session --dest org.kde.kglobalaccel --object-path /component/org_kde_krunner_desktop \
            --method org.kde.kglobalaccel.Component.allShortcutInfos 2>&1
    } > /tmp/xinm-kglobalaccel.txt 2>&1 || true

    xdotool key --clearmodifiers alt+space 2>>/tmp/xinm-xdotool.log || true
    KR_WIN=""
    for _ in $(seq 1 20); do
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && break
        sleep 1
    done
    # No window manager in this session yet: place the overlay ourselves so the
    # screenshot shows it the way KWin would centre it.
    if [ -n "$KR_WIN" ]; then
        # PlasmaQuick re-applies the dialog position whenever the surface
        # resizes, so place it again after the results list has grown.
        sleep 2
        xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
    fi
    sleep 2
    import -window root "$SHOT_DIR/xinm-plasma-krunner.png" 2>>/tmp/xinm-import.log || true
    if [ -n "$KR_WIN" ]; then
        xdotool type --delay 60 "chrom" 2>>/tmp/xinm-xdotool.log || true
        sleep 4
        xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        sleep 2
        import -window root "$SHOT_DIR/xinm-plasma-krunner-query.png" 2>>/tmp/xinm-import.log || true
        KR_GEOM=$(xdotool getwindowgeometry --shell "$KR_WIN" 2>/dev/null | tr '\n' ' ' || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2
    fi
    {
        echo "== krunner window =="
        echo "visible=${KR_WIN:-none}"
        if [ -n "$KR_WIN" ]; then
            echo "name=$(xdotool getwindowname "$KR_WIN" 2>/dev/null)"
            echo "geometry=${KR_GEOM:-unknown}"
        fi
        echo "== krunner plugins =="
        "$PREFIX/bin/krunner" --list 2>&1 | head -10
    } >> /tmp/xinm-krunner.txt 2>&1 || true
    kill "$KGA_PID" 2>/dev/null || true
    pkill -f "kf6-install/bin/krunner" 2>/dev/null || true
fi

# Optional: start the Steam client on top of this desktop and prove that it
# renders inside the real Plasma session (XINM_STEAM_TEST=1).
if [ "${XINM_STEAM_TEST:-0}" = "1" ]; then
    STEAM_RUNNER="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../steam/scripts" && pwd)/xinm-steam-run.sh"
    if [ -x "$STEAM_RUNNER" ]; then
        XINM_STEAM_LOG=/tmp/xinm-steam-session.log "$STEAM_RUNNER" &
        STEAM_PID=$!
        steam_win=""
        for _ in $(seq 1 100); do
            steam_win=$(xdotool search --class -i steam 2>/dev/null | head -1 || true)
            [ -n "$steam_win" ] && break
            sleep 3
        done
        if [ -n "$steam_win" ]; then
            xdotool windowactivate --sync "$steam_win" 2>/dev/null || true
        fi
        sleep 12
        import -window root "$SHOT_DIR/xinm-plasma-steam.png" 2>>/tmp/xinm-import.log || true
        {
            echo "== steam window =="
            echo "id=${steam_win:-none}"
            echo "name=$(xdotool getwindowname "$steam_win" 2>/dev/null)"
            echo "geometry=$(xdotool getwindowgeometry --shell "$steam_win" 2>/dev/null | tr '\n' ' ')"
            echo "pid=$(xprop -id "$steam_win" _NET_WM_PID 2>/dev/null | awk '{print $3}')"
            echo "== steam processes =="
            pgrep -af "steam|qemu-i386" | head -8
        } > /tmp/xinm-steam-window.txt 2>&1 || true
        kill "$STEAM_PID" 2>/dev/null || true
    else
        echo "steam runner not found at $STEAM_RUNNER" > /tmp/xinm-steam-window.txt
    fi
fi

xwininfo -root -tree > /tmp/xinm-windows.txt 2>&1 || true

kill "$PS" "$KAM" 2>/dev/null || true
wait "$PS" 2>/dev/null || true
