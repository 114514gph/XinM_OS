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

# StatusNotifierWatcher. kded6 owns org.kde.StatusNotifierWatcher and loads
# statusnotifierwatcher.so as an autoload module. A bare plasmashell session
# starts neither, so without this block the native system tray has no watcher
# to register items with. Order matters: start kded, load the module, then
# wait for the watcher name, and only after that create the panel and start
# any StatusNotifierItem client.
if [ -x "$PREFIX/bin/kded6" ]; then
    if ! gdbus call --session --dest org.kde.kded6 --object-path /kded \
            --method org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
        "$PREFIX/bin/kded6" >/tmp/xinm-kded6.log 2>&1 &
        KDED_PID=$!
    fi
    for i in $(seq 1 20); do
        if gdbus call --session --dest org.kde.kded6 --object-path /kded \
                --method org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    gdbus call --session --dest org.kde.kded6 --object-path /kded \
        --method org.kde.kded6.loadModule statusnotifierwatcher \
        >/tmp/xinm-sni-watcher.log 2>&1 || true
    for i in $(seq 1 20); do
        if gdbus call --session --dest org.kde.StatusNotifierWatcher \
                --object-path /StatusNotifierWatcher \
                --method org.freedesktop.DBus.Peer.Ping >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    echo "watcher_pid=${KDED_PID:-already-running}" >>/tmp/xinm-sni-watcher.log
fi

# kglobalaccel daemon. plasmashell / kactivitymanagerd request
# org.kde.kglobalaccel during startup, so dbus-daemon normally auto-activates
# kglobalacceld through share/dbus-1/services/org.kde.kglobalaccel.service.
# Make sure it owns the bus name before the tray settings dialog runs: its
# Keyboard Shortcuts page registers the applet activation shortcut through
# KGlobalAccel (Plasmoid.globalShortcut -> D-Bus org.kde.kglobalaccel ->
# kglobalshortcutsrc [plasmashell] "activate widget <id>"). The KRunner block
# further down reuses the daemon when it already owns the bus name.
KGA="$PREFIX/lib/x86_64-linux-gnu/libexec/kglobalacceld"
KGA_PID=""
if [ -x "$KGA" ] && ! gdbus call --session --dest org.freedesktop.DBus \
        --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.NameHasOwner org.kde.kglobalaccel 2>/dev/null | grep -q true; then
    "$KGA" >/tmp/xinm-kglobalacceld.log 2>&1 &
    KGA_PID=$!
    for _ in $(seq 1 15); do
        if gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
                --method org.freedesktop.DBus.NameHasOwner org.kde.kglobalaccel 2>/dev/null | grep -q true; then
            break
        fi
        sleep 1
    done
fi

# Legacy XEmbed tray icons. The Plasma 6 tray only speaks SNI, so apps that
# still dock into _NET_SYSTEM_TRAY_S0 need xembedsniproxy to republish their
# windows as StatusNotifierItems. It must claim the selection before any
# legacy client sends SYSTEM_TRAY_REQUEST_DOCK, hence it starts before the
# panel and before the probes below.
XEMBED_PROXY="$PREFIX/bin/xembedsniproxy"
XEMBED_CLIENT="$PREFIX/bin/xinm-xembed-probe"
XEMBED_PID=""
if [ -x "$XEMBED_PROXY" ]; then
    # A wiped host loses the XCB runtime libs and the proxy dies with
    # "error while loading shared libraries". Report that instead of a
    # confusing owner=0x0, and skip the client so nothing waits 60 s.
    xembed_missing=$(ldd "$XEMBED_PROXY" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')
    if [ -n "$xembed_missing" ]; then
        echo "status=skipped reason=missing-libs libs=$xembed_missing" \
            > /tmp/xinm-xembed-owner.txt
        tray_owner=""
    else
    QT_LOGGING_RULES="kde.xembedsniproxy.debug=true" \
        "$XEMBED_PROXY" >/tmp/xinm-xembedsniproxy.log 2>&1 &
    XEMBED_PID=$!
    tray_owner=""
    owner_wait=0
    # KSelectionOwner claims _NET_SYSTEM_TRAY_S0 through XSetSelectionOwner;
    # it does not create a root-window property, so xprop is the wrong probe.
    # Ask the same Xlib call the tray client uses. Without the probe client
    # there is nothing meaningful to wait for; do not stall the session.
    if [ -x "$XEMBED_CLIENT" ]; then
        for i in $(seq 1 60); do
            check=$("$XEMBED_CLIENT" --check 2>/dev/null || true)
            tray_owner=$(printf '%s' "$check" | sed -n 's/.*tray_owner=//p')
            if [ -n "$tray_owner" ] && [ "$tray_owner" != "0x0" ]; then
                owner_wait=$i
                break
            fi
            if ! kill -0 "$XEMBED_PID" 2>/dev/null; then
                break
            fi
            sleep 1
        done
    else
        sleep 2
        tray_owner="unchecked"
    fi
    echo "pid=$XEMBED_PID owner=${tray_owner:-none} waited=${owner_wait}s" \
        > /tmp/xinm-xembed-owner.txt
    fi
fi

eval_script() {
    gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
        --method org.kde.PlasmaShell.evaluateScript "'$1'" >/tmp/xinm-eval.log 2>&1 || true
}

# Apply the wallpaper to every desktop containment, not just desktops()[0]:
# without KWin/activities settling, Plasma can expose a placeholder containment
# at index 0 before the actual activity desktop appears, so writing only index
# 0 randomly left the visible desktop black (which also broke the tray popup
# palette guard because black background pixels counted as dark ink).
apply_wallpaper() {
    eval_script "desktops().forEach(function(d){ d.wallpaperPlugin = \"org.kde.image\"; d.currentConfigGroup = [\"Wallpaper\", \"org.kde.image\", \"General\"]; d.writeConfig(\"Image\", \"file://$WALLPAPER\"); d.writeConfig(\"FillMode\", 2); });"
    sleep 2
}
apply_wallpaper
# Drop whatever panel the default Plasma layout created (its applets are not all
# available in this prefix) and build the single XinM panel instead.
eval_script "panels().forEach(function(p){ p.remove(); });"
sleep 2
eval_script "var p = new Panel(); p.location = \"bottom\"; p.height = 48; p.addWidget(\"org.kde.plasma.kickoff\"); p.addWidget(\"org.kde.plasma.panelspacer\"); p.addWidget(\"org.kde.plasma.systemtray\"); p.addWidget(\"org.xinm.clock\");"
sleep 5
# Re-apply once the panel/layout is settled in case the real activity desktop
# containment was created after the first pass.
apply_wallpaper

# The native tray is empty until something registers a StatusNotifierItem.
# xinm-sni-test (built by scripts/build-sni-test.sh) is the upstream
# KStatusNotifierItem test client; its standalone window would sit in the
# middle of the desktop, so hide it and keep only its tray icon.
SNI="$PREFIX/bin/xinm-sni-test"
if [ -x "$SNI" ]; then
    "$SNI" --active-icon xinm-sni-probe >/tmp/xinm-sni-test.log 2>&1 &
    SNI_PID=$!
    for i in $(seq 1 15); do
        items=$(gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null || true)
        if [ -n "$items" ] && [ "$items" != "(<@as []>,)" ]; then
            break
        fi
        sleep 1
    done
    sleep 6
    for w in $(xdotool search --name "System Tray Main Window" 2>/dev/null); do
        xdotool windowunmap "$w" 2>/dev/null || true
    done
    sleep 2
    import -window root "$SHOT_DIR/xinm-plasma-systemtray.png" 2>>/tmp/xinm-import.log || true
    {
        echo "== watcher =="
        gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher IsStatusNotifierHostRegistered 2>&1
        echo "== registered items =="
        gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>&1
        item=$(gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null \
            | grep -o ':[0-9][0-9.]*/StatusNotifierItem' | head -1)
        if [ -n "$item" ]; then
            svc=${item%%/*}
            path=/${item#*/}
            echo "== item properties ($item) =="
            for prop in Id Title IconName Status; do
                echo "$prop=$(gdbus call --session --dest "$svc" --object-path "$path" \
                    --method org.freedesktop.DBus.Properties.Get \
                    org.kde.StatusNotifierItem "$prop" 2>&1)"
            done
            echo "pid=$(gdbus call --session --dest org.freedesktop.DBus \
                --object-path /org/freedesktop/DBus \
                --method org.freedesktop.DBus.GetConnectionUnixProcessID "$svc" 2>&1)"
        fi
        echo "== panel geometry =="
        xwininfo -root -tree | grep -i "plasma" | head -8
        echo "== sni client =="
        echo "pid=$SNI_PID"
        tail -5 /tmp/xinm-sni-test.log
    } > /tmp/xinm-systemtray.txt 2>&1 || true
fi

# Legacy XEmbed client. It docks into the xembedsniproxy selection owner; the
# proxy must republish it as an SNI item with the same window title.
XEMBED_CLIENT_PID=""
# Start the probe only when a selection owner was actually found. If the
# proxy died before claiming, the probe would otherwise wait 60 s for
# nothing and delay the rest of the session.
if [ -x "$XEMBED_CLIENT" ] && [ -n "${tray_owner:-}" ] \
        && [ "$tray_owner" != "none" ] && [ "$tray_owner" != "0x0" ]; then
    "$XEMBED_CLIENT" >/tmp/xinm-xembed-probe.log 2>&1 &
    XEMBED_CLIENT_PID=$!
    xembed_item=""
    for i in $(seq 1 20); do
        items=$(gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null || true)
        for candidate in $(printf '%s' "$items" \
                | grep -oE ':[0-9][0-9.]*/StatusNotifierItem' || true); do
            svc=${candidate%%/*}
            path=/${candidate#*/}
            title=$(gdbus call --session --dest "$svc" --object-path "$path" \
                --method org.freedesktop.DBus.Properties.Get \
                org.kde.StatusNotifierItem Title 2>/dev/null || true)
            case "$title" in
                *"XinM XEmbed Probe"*) xembed_item=$candidate; break 2 ;;
            esac
        done
        sleep 1
    done
    sleep 5
    import -window root "$SHOT_DIR/xinm-plasma-xembed.png" 2>>/tmp/xinm-import.log || true
    # Reverse path: clicking the tray icon has to reach the docked XEmbed
    # client as a synthetic button event, and the client's redraw has to be
    # republished as a new IconPixmap. Middle click, right click and the wheel
    # go through SecondaryActivate, ContextMenu and Scroll and are checked in
    # the same pass.
    click_result=$(bash "$XINM_KDE_ROOT/scripts/xembed-tray-actions-test.sh" \
        "$SHOT_DIR" "$SHOT_DIR/xinm-plasma-xembed.png" 2>&1 || true)
    # Native SNI context menu: right click on the KStatusNotifierItem probe has
    # to open the DBusMenu through Plasma's menu wrapper.
    menu_result=$(bash "$XINM_KDE_ROOT/scripts/tray-context-menu-test.sh" \
        "$SHOT_DIR" "$SHOT_DIR/xinm-plasma-xembed.png" 2>&1 || true)
    # The expander ("…") opens Plasma's own popup with a second view of the
    # items. It is a different code path from the items in the panel and had
    # never been exercised.
    expander_result=$(bash "$XINM_KDE_ROOT/scripts/tray-expander-test.sh" \
        "$SHOT_DIR" "$SHOT_DIR/xinm-plasma-xembed.png" 2>&1 || true)
    # Right-click menu -> "Configure System Tray..." dialog. Right click needs
    # the containmentactions plugins; the Entries page used to freeze the GUI
    # thread on a stale icon-theme cache and logged a KSortFilterProxyModel
    # binding loop. This exercises the whole path end to end.
    tray_settings_result=$(bash "$XINM_KDE_ROOT/scripts/tray-settings-dialog-test.sh" \
        "$SHOT_DIR" "$SHOT_DIR/xinm-plasma-xembed.png" 2>&1 || true)
    {
        echo "== tray actions test =="
        printf '%s\n' "${click_result:-no-output}"
        echo "== tray context menu test =="
        printf '%s\n' "${menu_result:-no-output}"
        echo "== tray expander test =="
        printf '%s\n' "${expander_result:-no-output}"
        echo "== tray settings dialog test =="
        printf '%s\n' "${tray_settings_result:-no-output}"
        echo "== selection owner =="
        cat /tmp/xinm-xembed-owner.txt 2>/dev/null || true
        echo "== registered items =="
        gdbus call --session --dest org.kde.StatusNotifierWatcher \
            --object-path /StatusNotifierWatcher \
            --method org.freedesktop.DBus.Properties.Get \
            org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>&1
        echo "== xembed item =="
        echo "item=${xembed_item:-not-found}"
        if [ -n "$xembed_item" ]; then
            svc=${xembed_item%%/*}
            path=/${xembed_item#*/}
            for prop in Id Title Category Status WindowId IconName; do
                echo "$prop=$(gdbus call --session --dest "$svc" --object-path "$path" \
                    --method org.freedesktop.DBus.Properties.Get \
                    org.kde.StatusNotifierItem "$prop" 2>&1)"
            done
            echo "pid=$(gdbus call --session --dest org.freedesktop.DBus \
                --object-path /org/freedesktop/DBus \
                --method org.freedesktop.DBus.GetConnectionUnixProcessID "$svc" 2>&1)"
        fi
        echo "== probe log =="
        cat /tmp/xinm-xembed-probe.log 2>/dev/null || true
        echo "== proxy log tail =="
        tail -10 /tmp/xinm-xembedsniproxy.log 2>/dev/null || true
        echo "client_pid=$XEMBED_CLIENT_PID"
    } > /tmp/xinm-xembed.txt 2>&1 || true
fi

# The notification applet is hosted by the tray and it is what makes
# plasmashell the org.freedesktop.Notifications server, so it gets a real
# notify-send round trip instead of just a screenshot.
notify_result=$(bash "$XINM_KDE_ROOT/scripts/notifications-test.sh" "$SHOT_DIR" 2>&1 || true)
{
    echo "== notifications test =="
    printf '%s\n' "${notify_result:-no-output}"
} > /tmp/xinm-notifications.txt 2>&1 || true

import -window root "$SHOT_DIR/xinm-plasma-xinm.png" 2>/tmp/xinm-import.log || true

# Open the native kickoff menu. It now defaults to the "All Applications" row.
# The first open builds the QML tree and scans the .desktop files, which can
# take longer than a fixed sleep on a loaded host (a missed shot then looks
# like kickoff never opened), so wait for its surface colour to cover the
# menu rectangle (8,504)-(633,1008) instead: #2B1450 fills ~284k pixels there
# while the wallpaper behind it has none of that colour.
xdotool mousemove 34 1054 click 1 2>/tmp/xinm-xdotool.log || true
kickoff_surface=no
for _ in $(seq 1 30); do
    sleep 1
    import -window root "$SHOT_DIR/xinm-plasma-kickoff.png" 2>>/tmp/xinm-import.log || true
    if python3 - "$SHOT_DIR/xinm-plasma-kickoff.png" <<'PY'
import sys
from PIL import Image

try:
    img = Image.open(sys.argv[1]).convert("RGB")
except Exception:
    raise SystemExit(1)
region = img.crop((8, 504, 633, 1008))
surface = sum(1 for r, g, b in region.getdata() if abs(r - 43) <= 3 and abs(g - 20) <= 3 and abs(b - 80) <= 3)
raise SystemExit(0 if surface > 50000 else 1)
PY
    then
        kickoff_surface=yes
        break
    fi
done
echo "kickoff_menu_surface=${kickoff_surface}" > /tmp/xinm-kickoff.txt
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
# The daemon was already started before the tray tests; only start it here
# when that early start did not happen (e.g. missing binary then).
if [ -x "$KGA" ] && [ -x "$PREFIX/bin/krunner" ]; then
    if ! gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
            --method org.freedesktop.DBus.NameHasOwner org.kde.kglobalaccel 2>/dev/null | grep -q true; then
        "$KGA" >/tmp/xinm-kglobalacceld.log 2>&1 &
        KGA_PID=$!
    fi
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
    # r38: verify the newly enabled runners, not just the overlay. The
    # calculator result row ("2+2" -> Calculator 4) is activated with Return
    # (KRunner rewrites the query to "4"), then Ctrl+A/Ctrl+C copies it to the
    # X11 clipboard. Locations opens "/home/user" and hands file:///home/user
    # to xdg-open; webshortcuts resolves "wiki plasma" to the configured
    # default web search (DuckDuckGo in the clean session config). Recent Files
    # is checked through the runner list because the isolated activities
    # database has no recent documents to match. r39 adds Help Runner:
    # "help calculator" must show the Calculator syntax rows (trimmed query),
    # and Return on "help places" must replace the query with "places".
    # r40 anchors the Help Runner trigger regex ("help" as a whole word, "?"
    # only at the start): "?places" still completes, "help zzz" offers an
    # actionable row that rewrites to "help", and "calculator?" no longer
    # opens the Calculator help panel just because it contains "?".
    KR_CALC_CLIP=""
    KR_LOCATIONS_URL=""
    KR_HELP_CLIP=""
    KR_HELP_HEIGHT=""
    KR_HELP_PREFIX_CLIP=""
    KR_HELP_UNKNOWN_CLIP=""
    KR_HELP_UNKNOWN_HEIGHT=""
    KR_HELP_UNKNOWN_AFTER_HEIGHT=""
    KR_HELP_QUESTION_HEIGHT=""
    if [ -n "$KR_WIN" ]; then
        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.querySingleRunner calculator "2+2" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-calc.png" 2>>/tmp/xinm-import.log || true
        xdotool key Return 2>>/tmp/xinm-xdotool.log || true
        sleep 2
        xdotool key --clearmodifiers ctrl+a 2>>/tmp/xinm-xdotool.log || true
        sleep 0.2
        xdotool key --clearmodifiers ctrl+c 2>>/tmp/xinm-xdotool.log || true
        sleep 0.5
        KR_CALC_CLIP=$(xclip -o -selection clipboard 2>/dev/null || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 1

        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.querySingleRunner locations "/home/user" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-locations.png" 2>>/tmp/xinm-import.log || true
        xdotool key Return 2>>/tmp/xinm-xdotool.log || true
        sleep 3
        KR_LOCATIONS_URL=$(tail -1 /tmp/xinm-xdg-open.log 2>/dev/null || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 1

        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.querySingleRunner krunner_webshortcuts "wiki plasma" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-webshortcuts.png" 2>>/tmp/xinm-import.log || true
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2

        # r39: Help Runner. Global query (not single-runner) exercises the
        # real "help <runner>" trigger path. The upstream runner left the
        # separating space after removing "help", so " calculator" matched no
        # runner; the trim fix is checked visually and by Return replacing
        # the query with the Places example "places".
        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.query "help calculator" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-help.png" 2>>/tmp/xinm-import.log || true
        if [ -n "$KR_WIN" ]; then
            KR_HELP_GEOM=$(xdotool getwindowgeometry --shell "$KR_WIN" 2>/dev/null | tr '\n' ' ' || true)
            KR_HELP_HEIGHT=$(printf '%s\n' "$KR_HELP_GEOM" | sed -n 's/.*HEIGHT=\([0-9]*\).*/\1/p')
        fi
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 1

        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.query "help places" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        xdotool key Return 2>>/tmp/xinm-xdotool.log || true
        sleep 2
        xdotool key --clearmodifiers ctrl+a 2>>/tmp/xinm-xdotool.log || true
        sleep 0.2
        xdotool key --clearmodifiers ctrl+c 2>>/tmp/xinm-xdotool.log || true
        sleep 0.5
        KR_HELP_CLIP=$(xclip -o -selection clipboard 2>/dev/null || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2

        # r40: "?places" is the no-space completion form produced by the
        # overview row; it must still resolve to the Places syntax.
        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.query "?places" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        xdotool key Return 2>>/tmp/xinm-xdotool.log || true
        sleep 2
        xdotool key --clearmodifiers ctrl+a 2>>/tmp/xinm-xdotool.log || true
        sleep 0.2
        xdotool key --clearmodifiers ctrl+c 2>>/tmp/xinm-xdotool.log || true
        sleep 0.5
        KR_HELP_PREFIX_CLIP=$(xclip -o -selection clipboard 2>/dev/null || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2

        # r40: "help zzz" has no matching runner. Upstream silently showed
        # nothing; the XinM hint row must be first and activate the overview
        # ("help"), whose height is larger than the single hint row.
        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.query "help zzz" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-help-unknown.png" 2>>/tmp/xinm-import.log || true
        KR_HELP_UNKNOWN_GEOM=$(xdotool getwindowgeometry --shell "$KR_WIN" 2>/dev/null | tr '\n' ' ' || true)
        KR_HELP_UNKNOWN_HEIGHT=$(printf '%s\n' "$KR_HELP_UNKNOWN_GEOM" | sed -n 's/.*HEIGHT=\([0-9]*\).*/\1/p')
        xdotool key Return 2>>/tmp/xinm-xdotool.log || true
        sleep 3
        KR_HELP_UNKNOWN_AFTER_GEOM=$(xdotool getwindowgeometry --shell "$KR_WIN" 2>/dev/null | tr '\n' ' ' || true)
        KR_HELP_UNKNOWN_AFTER_HEIGHT=$(printf '%s\n' "$KR_HELP_UNKNOWN_AFTER_GEOM" | sed -n 's/.*HEIGHT=\([0-9]*\).*/\1/p')
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        xdotool key --clearmodifiers ctrl+a 2>>/tmp/xinm-xdotool.log || true
        sleep 0.2
        xdotool key --clearmodifiers ctrl+c 2>>/tmp/xinm-xdotool.log || true
        sleep 0.5
        KR_HELP_UNKNOWN_CLIP=$(xclip -o -selection clipboard 2>/dev/null || true)
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2

        # r40: a "?" anywhere else in the query must not trigger Help Runner.
        # With the old "^help|?" regex "calculator?" stripped "?" and showed
        # the 270 px Calculator help panel; now it is just the web fallback.
        gdbus call --session --dest org.kde.krunner --object-path /App \
            --method org.kde.krunner.App.query "calculator?" >/dev/null 2>&1 || true
        sleep 4
        KR_WIN=$(xdotool search --onlyvisible --name "^KRunner$" 2>/dev/null | head -1 || true)
        [ -n "$KR_WIN" ] && xdotool windowmove "$KR_WIN" 694 300 2>/dev/null || true
        [ -n "$KR_WIN" ] && xdotool windowfocus "$KR_WIN" 2>/dev/null || true
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-krunner-help-question.png" 2>>/tmp/xinm-import.log || true
        KR_HELP_QUESTION_GEOM=$(xdotool getwindowgeometry --shell "$KR_WIN" 2>/dev/null | tr '\n' ' ' || true)
        KR_HELP_QUESTION_HEIGHT=$(printf '%s\n' "$KR_HELP_QUESTION_GEOM" | sed -n 's/.*HEIGHT=\([0-9]*\).*/\1/p')
        xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
        sleep 2
    fi
    KR_LIST=$(QT_QPA_PLATFORM=xcb "$PREFIX/bin/krunner" --list 2>&1 || true)
    {
        echo "== krunner window =="
        echo "visible=${KR_WIN:-none}"
        if [ -n "$KR_WIN" ]; then
            echo "name=$(xdotool getwindowname "$KR_WIN" 2>/dev/null)"
            echo "geometry=${KR_GEOM:-unknown}"
        fi
        echo "== krunner runner checks =="
        echo "calculator_clip=${KR_CALC_CLIP:-missing}"
        echo "locations_url=${KR_LOCATIONS_URL:-missing}"
        echo "help_clip=${KR_HELP_CLIP:-missing}"
        echo "help_height=${KR_HELP_HEIGHT:-missing}"
        echo "help_prefix_clip=${KR_HELP_PREFIX_CLIP:-missing}"
        echo "help_unknown_clip=${KR_HELP_UNKNOWN_CLIP:-missing}"
        echo "help_unknown_height=${KR_HELP_UNKNOWN_HEIGHT:-missing}"
        echo "help_unknown_after_height=${KR_HELP_UNKNOWN_AFTER_HEIGHT:-missing}"
        echo "help_question_height=${KR_HELP_QUESTION_HEIGHT:-missing}"
        echo "== krunner plugins =="
        printf '%s\n' "$KR_LIST"
    } >> /tmp/xinm-krunner.txt 2>&1 || true
    kr_fail=""
    [ -n "$KR_WIN" ] || kr_fail="$kr_fail window-missing"
    [ "$KR_CALC_CLIP" = "4" ] || kr_fail="$kr_fail calculator-clipboard=${KR_CALC_CLIP:-empty}"
    [ "$KR_LOCATIONS_URL" = "file:///home/user" ] || kr_fail="$kr_fail locations-url=${KR_LOCATIONS_URL:-empty}"
    [ "$KR_HELP_CLIP" = "places" ] || kr_fail="$kr_fail help-clipboard=${KR_HELP_CLIP:-empty}"
    [ "${KR_HELP_HEIGHT:-0}" -ge 100 ] 2>/dev/null || kr_fail="$kr_fail help-height=${KR_HELP_HEIGHT:-empty}"
    [ "$KR_HELP_PREFIX_CLIP" = "places" ] || kr_fail="$kr_fail help-prefix-clipboard=${KR_HELP_PREFIX_CLIP:-empty}"
    [ "$KR_HELP_UNKNOWN_CLIP" = "help" ] || kr_fail="$kr_fail help-unknown-clipboard=${KR_HELP_UNKNOWN_CLIP:-empty}"
    [ "${KR_HELP_UNKNOWN_AFTER_HEIGHT:-0}" -ge 200 ] 2>/dev/null || kr_fail="$kr_fail help-unknown-after-height=${KR_HELP_UNKNOWN_AFTER_HEIGHT:-empty}"
    [ "${KR_HELP_QUESTION_HEIGHT:-999}" -lt 150 ] 2>/dev/null || kr_fail="$kr_fail help-question-height=${KR_HELP_QUESTION_HEIGHT:-empty}"
    for kr_id in calculator helprunner locations krunner_recentdocuments krunner_webshortcuts; do
        if ! printf '%s\n' "$KR_LIST" | grep -q ": ${kr_id}\$"; then
            kr_fail="$kr_fail missing-runner=${kr_id}"
        fi
    done
    if [ -n "$kr_fail" ]; then
        echo "krunner-validation=failed:$kr_fail" | tee -a /tmp/xinm-krunner.txt >&2
        exit 1
    fi
    echo "krunner-validation=ok" >> /tmp/xinm-krunner.txt

    # XinM: the daemon must also launch applications from their own
    # X-KDE-Shortcuts. Konsole declares Ctrl+Alt+T in share/applications and
    # kglobalacceld's detectAppsWithShortcuts turns that into a _launch
    # shortcut. This only works because run-xinm-plasma-xvfb.sh keeps the
    # session config private: a host kglobalshortcutsrc with a khotkeys
    # "Launch Konsole" entry (Ctrl+Alt+T, default none) used to claim the key
    # first and leave the real shortcut dead.
    : > /tmp/xinm-konsole-shortcut.txt
    {
        echo "config_home=$XDG_CONFIG_HOME"
        echo "before_windows=$(xdotool search --onlyvisible --class "xmterm|konsole" 2>/dev/null | wc -l)"
        echo "== konsole component =="
        gdbus call --session --dest org.kde.kglobalaccel \
            --object-path /component/org_kde_konsole_desktop \
            --method org.kde.kglobalaccel.Component.allShortcutInfos 2>&1 || true
    } >> /tmp/xinm-konsole-shortcut.txt 2>&1 || true
    KS_WIN=""
    KS_SKIP=""
    if [ ! -x "$PREFIX/bin/xmterm" ]; then
        KS_SKIP="reason=no-xmterm"
    else
        xdotool key --clearmodifiers ctrl+alt+t 2>>/tmp/xinm-xdotool.log || true
        # First launch pays the icon-theme scan; the Konsole pass further down
        # allows two minutes, so allow the same here.
        for _ in $(seq 1 60); do
            KS_WIN=$(xdotool search --onlyvisible --class "xmterm|konsole" 2>/dev/null | head -1 || true)
            [ -n "$KS_WIN" ] && break
            sleep 2
        done
    fi
    if [ -n "$KS_WIN" ]; then
        xdotool windowsize "$KS_WIN" 900 550 2>/dev/null || true
        xdotool windowmove "$KS_WIN" 120 120 2>/dev/null || true
        sleep 3
        import -window root "$SHOT_DIR/xinm-plasma-konsole-shortcut.png" 2>>/tmp/xinm-import.log || true
        KS_PID=$(xprop -id "$KS_WIN" _NET_WM_PID 2>/dev/null | awk '{print $3}' || true)
        {
            echo "status=shortcut-launched"
            echo "window=$KS_WIN"
            echo "name=$(xdotool getwindowname "$KS_WIN" 2>/dev/null || true)"
            echo "pid=${KS_PID:-unknown}"
        } >> /tmp/xinm-konsole-shortcut.txt 2>&1 || true
        # Close it so the Konsole pass below opens (and screenshots) its own
        # window instead of reusing this one.
        xdotool windowclose "$KS_WIN" 2>/dev/null || true
        for _ in $(seq 1 10); do
            xdotool search --onlyvisible --class "xmterm|konsole" >/dev/null 2>&1 || break
            sleep 1
        done
        if xdotool search --onlyvisible --class "xmterm|konsole" >/dev/null 2>&1; then
            case "${KS_PID:-}" in
                ''|*[!0-9]*) ;;
                *) [ "$KS_PID" -gt 1 ] && kill "$KS_PID" 2>/dev/null || true ;;
            esac
            sleep 2
        fi
        if xdotool search --onlyvisible --class "xmterm|konsole" >/dev/null 2>&1; then
            echo "close=stale-window-remains" >> /tmp/xinm-konsole-shortcut.txt
        else
            echo "close=ok" >> /tmp/xinm-konsole-shortcut.txt
        fi
    elif [ -n "$KS_SKIP" ]; then
        echo "status=skipped $KS_SKIP" >> /tmp/xinm-konsole-shortcut.txt 2>&1 || true
    else
        echo "status=shortcut-no-window" >> /tmp/xinm-konsole-shortcut.txt 2>&1 || true
    fi

    # System-level actions registered by ShellCorona ("plasmashell" component):
    # "activate application launcher" (Meta / Alt+F1) and "show dashboard"
    # (Ctrl+F12). Without a KWin, activateLauncherMenu() asked org.kde.KWin
    # for activeOutputName() and silently dropped the request when that call
    # failed, so Meta / Alt+F1 did nothing (kickoff stayed closed). The shell
    # is patched (plasma-workspace-xinm-shellcorona-launcher-fallback.patch)
    # to fall back to the all-screens path, which activates the kickoff applet
    # (X-Plasma-Provides org.kde.plasma.launchermenu) on the panel.
    : > /tmp/xinm-system-shortcuts.txt
    kickoff_surface_px() {
        python3 - "$1" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
region = img.crop((8, 504, 633, 1008))
surface = sum(1 for r, g, b in region.getdata() if abs(r - 43) <= 3 and abs(g - 20) <= 3 and abs(b - 80) <= 3)
print(surface)
PY
    }
    {
        echo "== shortcut infos =="
        gdbus call --session --dest org.kde.kglobalaccel \
            --object-path /component/plasmashell \
            --method org.kde.kglobalaccel.Component.allShortcutInfos \
            > /tmp/xinm-plasmashell-shortcuts.raw 2>&1 || true
        python3 - <<'PY' || true
import re

raw = open("/tmp/xinm-plasmashell-shortcuts.raw", errors="replace").read()
for key in ("activate application launcher", "show dashboard"):
    m = re.search(r"\('" + re.escape(key) + r"',.*?\]\)", raw)
    print(m.group(0) if m else key + ": missing")
PY
        echo "kwin_owner=$(gdbus call --session --dest org.freedesktop.DBus \
            --object-path /org/freedesktop/DBus \
            --method org.freedesktop.DBus.NameHasOwner org.kde.KWin 2>&1 || true)"
        echo "wm_check=$(xprop -root _NET_SUPPORTING_WM_CHECK 2>&1 || true)"
    } >> /tmp/xinm-system-shortcuts.txt 2>&1 || true

    # Super_L is the keysym a physical Meta/Windows key sends. xdotool's
    # "Meta_L" keysym is not translated to Qt::Key_Meta and never triggers.
    import -window root /tmp/xinm-meta-before.png 2>>/tmp/xinm-import.log || true
    echo "meta_before_pixels=$(kickoff_surface_px /tmp/xinm-meta-before.png || echo 0)" >> /tmp/xinm-system-shortcuts.txt
    xdotool keydown Super_L 2>>/tmp/xinm-xdotool.log || true
    sleep 0.4
    xdotool keyup Super_L 2>>/tmp/xinm-xdotool.log || true
    meta_surface=no
    meta_px=0
    for _ in $(seq 1 30); do
        sleep 1
        import -window root "$SHOT_DIR/xinm-plasma-meta-launcher.png" 2>>/tmp/xinm-import.log || true
        meta_px=$(kickoff_surface_px "$SHOT_DIR/xinm-plasma-meta-launcher.png" || echo 0)
        if [ "${meta_px:-0}" -gt 50000 ]; then
            meta_surface=yes
            break
        fi
    done
    echo "meta_launcher_surface=${meta_surface} pixels=${meta_px}" >> /tmp/xinm-system-shortcuts.txt
    # Escape closes the launcher popup (an outside click is the backup in case
    # the popup ever keeps focus). The pass leaves the desktop clean for the
    # passes that follow.
    xdotool key Escape 2>>/tmp/xinm-xdotool.log || true
    sleep 2
    import -window root /tmp/xinm-meta-after.png 2>>/tmp/xinm-import.log || true
    meta_closed_px=$(kickoff_surface_px /tmp/xinm-meta-after.png || echo 0)
    if [ "${meta_closed_px:-0}" -gt 50000 ]; then
        xdotool mousemove 960 300 click 1 2>>/tmp/xinm-xdotool.log || true
        sleep 2
        import -window root /tmp/xinm-meta-after.png 2>>/tmp/xinm-import.log || true
        meta_closed_px=$(kickoff_surface_px /tmp/xinm-meta-after.png || echo 0)
    fi
    echo "meta_close_pixels=${meta_closed_px}" >> /tmp/xinm-system-shortcuts.txt

    # "show dashboard" (Ctrl+F12) -> KWindowSystem::setShowingDesktop() ->
    # _NET_SHOWING_DESKTOP ClientMessage to the root window. There is no
    # window manager here to honour it, so observe the request on the wire.
    if ! python3 -c 'import Xlib' >/dev/null 2>&1; then
        echo "show_desktop_status=skipped reason=no-python-xlib (apt-get install python3-xlib)" >> /tmp/xinm-system-shortcuts.txt
    else
        python3 "$XINM_KDE_ROOT/scripts/xinm-root-message-watch.py" --seconds 8 \
            --match _NET_SHOWING_DESKTOP > /tmp/xinm-root-message-watch.log 2>&1 &
        WATCH_PID=$!
        for _ in $(seq 1 20); do
            grep -q 'watch-ready' /tmp/xinm-root-message-watch.log 2>/dev/null && break
            sleep 0.5
        done
        xdotool key --clearmodifiers ctrl+F12 2>>/tmp/xinm-xdotool.log || true
        sleep 3
        wait "$WATCH_PID" 2>/dev/null || true
        echo "== show-desktop (Ctrl+F12) root client messages ==" >> /tmp/xinm-system-shortcuts.txt
        grep -E 'watch-(ready|match|summary)' /tmp/xinm-root-message-watch.log >> /tmp/xinm-system-shortcuts.txt 2>&1 || true
        if grep -q 'watch-match _NET_SHOWING_DESKTOP' /tmp/xinm-root-message-watch.log 2>/dev/null; then
            echo "show_desktop_status=client-message-seen" >> /tmp/xinm-system-shortcuts.txt
        else
            echo "show_desktop_status=no-client-message" >> /tmp/xinm-system-shortcuts.txt
        fi
    fi

    kill "$KGA_PID" 2>/dev/null || true
    pkill -f "kf6-install/bin/krunner" 2>/dev/null || true
fi

# Konsole: the prefix's own terminal (installed as `xmterm` after the XinM
# branding rename). This exercises two things at once - the PATH entry added by
# run-xinm-plasma-xvfb.sh (a desktop entry with a bare `Exec=xmterm` must
# resolve to the prefix binary) and KF6 widget rendering on the XinM QPA
# software surface.
if [ "${XINM_KONSOLE_TEST:-1}" = "1" ]; then
    KONSOLE_BIN="$PREFIX/bin/xmterm"
    [ -x "$KONSOLE_BIN" ] || KONSOLE_BIN="$PREFIX/bin/konsole"
    : > /tmp/xinm-konsole.txt
    if [ -x "$KONSOLE_BIN" ]; then
        (
            "$KONSOLE_BIN" --separate -e sh -c 'printf "XinM Konsole\n"; uname -srm; printf "PATH: "; command -v xmterm; sleep 600'
        ) >/tmp/xinm-konsole-run.log 2>&1 &
        KON_PID=$!
        KON_WIN=""
        # The first map can be slow: KIconLoader falls back to walking the
        # whole hicolor tree on hpvs_fs when an icon is missing from the theme,
        # and every access is a FUSE round trip. Give it up to two minutes.
        for _ in $(seq 1 60); do
            KON_WIN=$(xdotool search --onlyvisible --class "xmterm|konsole" 2>/dev/null | head -1 || true)
            [ -n "$KON_WIN" ] && break
            sleep 2
        done
        if [ -n "$KON_WIN" ]; then
            # No window manager in this session yet: place the terminal.
            xdotool windowsize "$KON_WIN" 900 550 2>/dev/null || true
            xdotool windowmove "$KON_WIN" 120 120 2>/dev/null || true
            sleep 4
        fi
        import -window root "$SHOT_DIR/xinm-plasma-konsole.png" 2>>/tmp/xinm-import.log || true
        {
            echo "== konsole window =="
            echo "binary=$KONSOLE_BIN"
            echo "id=${KON_WIN:-none}"
            if [ -n "$KON_WIN" ]; then
                echo "name=$(xdotool getwindowname "$KON_WIN" 2>/dev/null)"
                echo "geometry=$(xdotool getwindowgeometry --shell "$KON_WIN" 2>/dev/null | tr '\n' ' ')"
            fi
            echo "== desktop entry =="
            grep -E '^Exec|^TryExec|^Name=' "$PREFIX/share/applications/org.kde.konsole.desktop" 2>/dev/null || echo "no desktop entry"
            echo "== PATH resolution =="
            echo "command -v xmterm: $(command -v xmterm || echo missing)"
            echo "== child output =="
            tail -6 /tmp/xinm-konsole-run.log 2>/dev/null || true
        } > /tmp/xinm-konsole.txt 2>&1 || true
        kill "$KON_PID" 2>/dev/null || true
        pkill -x xmterm 2>/dev/null || true
    else
        echo "konsole binary missing at $PREFIX/bin/xmterm (build not installed)" > /tmp/xinm-konsole.txt
    fi
fi

# Konsole extras: the KParts terminal component (`konsolepart`) and the two
# konsoleplugins (Quick Commands, SSH Manager). build-konsole.sh installs the
# part into $PREFIX/lib/x86_64-linux-gnu/plugins/kf6/parts and the plugins
# into .../plugins/konsoleplugins; xinm-konsole-part-probe (built by
# scripts/build-konsole-part-probe.sh) embeds the part in a plain QMainWindow,
# sends a command through TerminalInterface and lists the plugin metadata +
# factory load results, so this pass proves both actually load in the running
# session instead of only checking that the files exist.
if [ "${XINM_KONSOLE_EXTRAS_TEST:-1}" = "1" ]; then
    PART_PROBE="$PREFIX/bin/xinm-konsole-part-probe"
    : > /tmp/xinm-konsole-part.txt
    if [ -x "$PART_PROBE" ]; then
        "$PART_PROBE" --hold-ms 30000 > /tmp/xinm-konsole-part-probe.log 2>&1 &
        KPP_PID=$!
        KPP_WIN=""
        # Same slow first map as xmterm: the part loads icons through
        # KIconLoader, so give the window up to 90 s to appear.
        for _ in $(seq 1 45); do
            KPP_WIN=$(xdotool search --onlyvisible --name "XinM KonsolePart Probe" 2>/dev/null | head -1 || true)
            [ -n "$KPP_WIN" ] && break
            kill -0 "$KPP_PID" 2>/dev/null || break
            sleep 2
        done
        if [ -n "$KPP_WIN" ]; then
            # No window manager in this session yet: place the host window.
            xdotool windowsize "$KPP_WIN" 900 560 2>/dev/null || true
            xdotool windowmove "$KPP_WIN" 120 120 2>/dev/null || true
            # Input is sent at t=3 s and the shell pid is read at t=7 s; let
            # the embedded shell print the prompt and the command output.
            sleep 12
        fi
        import -window root "$SHOT_DIR/xinm-plasma-konsolepart.png" 2>>/tmp/xinm-import.log || true
        part_light_px() {
            python3 - "$1" <<'PY'
import sys
from PIL import Image

img = Image.open(sys.argv[1]).convert("RGB")
region = img.crop((120, 120, 1020, 680))
light = sum(1 for r, g, b in region.getdata() if r >= 150 and g >= 150 and b >= 150)
print(light)
PY
        }
        {
            echo "== probe stdout =="
            cat /tmp/xinm-konsole-part-probe.log 2>/dev/null || true
            echo "== window =="
            echo "id=${KPP_WIN:-none}"
            if [ -n "$KPP_WIN" ]; then
                echo "name=$(xdotool getwindowname "$KPP_WIN" 2>/dev/null)"
                echo "geometry=$(xdotool getwindowgeometry --shell "$KPP_WIN" 2>/dev/null | tr '\n' ' ')"
            fi
            echo "part_light_pixels=$(part_light_px "$SHOT_DIR/xinm-plasma-konsolepart.png" 2>/dev/null || echo 0)"
            echo "== installed files =="
            ls -l "$PREFIX/lib/x86_64-linux-gnu/plugins/kf6/parts/konsolepart.so" 2>&1 || true
            ls -l "$PREFIX/lib/x86_64-linux-gnu/plugins/konsoleplugins/"*.so 2>&1 || true
            echo "== probe stderr tail =="
            tail -5 /tmp/xinm-konsole-part-probe.log 2>/dev/null || true
        } > /tmp/xinm-konsole-part.txt 2>&1 || true
        kill "$KPP_PID" 2>/dev/null || true
        wait "$KPP_PID" 2>/dev/null || true
    else
        echo "probe missing at $PART_PROBE (run scripts/build-konsole-part-probe.sh)" > /tmp/xinm-konsole-part.txt
    fi
fi

# Optional: start the Steam client on top of this desktop and prove that it
# renders inside the real Plasma session (XINM_STEAM_TEST=1).
if [ "${XINM_STEAM_TEST:-0}" = "1" ]; then
    STEAM_RUNNER="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../steam/scripts" && pwd)/xinm-steam-run.sh"
    if [ -x "$STEAM_RUNNER" ]; then
        # A previous aborted run leaves the client and its pressure-vessel
        # container holding ~/.steam/steam.pipe; the next instance then exits
        # silently at the re-exec step. Clear the tree first.
        pkill -f "steamrt64/steam" 2>/dev/null || true
        pkill -f "steamwebhelper" 2>/dev/null || true
        pkill -f "steam-runtime-tools-0/srt-" 2>/dev/null || true
        rm -f "$HOME/.steam/steam.pipe"
        sleep 2
        XINM_STEAM_LOG=/tmp/xinm-steam-session.log "$STEAM_RUNNER" &
        STEAM_PID=$!
        # Wait for the client's own login window. The CEF page is named
        # "Sign in to Steam"; helper surfaces (10x10 and 200x200 "steamwebhelper"
        # windows) match a bare class search and are worthless as evidence, so
        # read the window tree instead of trusting the first class match.
        steam_win=""
        for _ in $(seq 1 100); do
            steam_win=$(xwininfo -root -tree 2>/dev/null | awk '/"Sign in to Steam"/{print $1; exit}')
            [ -n "$steam_win" ] && break
            sleep 3
        done
        # No window manager in this session: centre the 700x440 CEF page.
        if [ -n "$steam_win" ]; then
            xdotool windowmove "$steam_win" 610 320 2>/dev/null || true
        fi
        # The page can be closed by the client's 32-bit helper crash (see
        # console-linux.txt), so grab it soon after it maps instead of idling.
        sleep 4
        shot_win=$(xwininfo -root -tree 2>/dev/null | awk '/"Sign in to Steam"/{print $1; exit}')
        [ -n "$shot_win" ] && steam_win="$shot_win"
        import -window root "$SHOT_DIR/xinm-plasma-steam.png" 2>>/tmp/xinm-import.log || true
        {
            echo "== steam window =="
            echo "id=${steam_win:-none}"
            echo "tree=$(xwininfo -root -tree 2>/dev/null | grep -c 'Sign in to Steam')"
            echo "geometry=$(xwininfo -id "$steam_win" 2>/dev/null | grep -E 'Absolute upper-left|Width|Height' | tr '\n' ' ')"
            echo "pid=$(xprop -id "$steam_win" _NET_WM_PID 2>/dev/null | awk '{print $3}')"
            echo "== steam processes =="
            pgrep -af "steamrt64/steam|steamwebhelper" | head -8
            echo "== bootstrap tail =="
            tail -6 "$HOME/.steam/debian-installation/logs/bootstrap_log.txt" 2>/dev/null || true
        } > /tmp/xinm-steam-window.txt 2>&1 || true
        kill "$STEAM_PID" 2>/dev/null || true
        # The RT3 client does not exit with its supervisor; clear the single
        # instance pipe and the pressure-vessel containers before the next run.
        pkill -f "steamrt64/steam" 2>/dev/null || true
        pkill -f "steamwebhelper" 2>/dev/null || true
        pkill -f "steam-runtime-tools-0/srt-" 2>/dev/null || true
    else
        echo "steam runner not found at $STEAM_RUNNER" > /tmp/xinm-steam-window.txt
    fi
fi

xwininfo -root -tree > /tmp/xinm-windows.txt 2>&1 || true

# Whole-session QML audit. The per-test greps only look at their own window,
# and the stale-context menu job used to throw its TypeError long after the
# tray test, when an application launch rebuilt the tray model. Count every
# QML error the shell wrote from start to finish instead.
{
    echo "== qml audit =="
    echo "typeerror=$(grep -c 'TypeError' /tmp/xinm-plasmashell.log 2>/dev/null || true)"
    echo "referenceerror=$(grep -c 'ReferenceError' /tmp/xinm-plasmashell.log 2>/dev/null || true)"
    # QML JavaScript exceptions (for example SyntaxError from a malformed
    # RegExp built from search input) do not mention TypeError, so count them
    # explicitly instead of letting a warning-only session pass the audit.
    echo "syntaxerror=$(grep -c 'SyntaxError' /tmp/xinm-plasmashell.log 2>/dev/null || true)"
    echo "bindingloop=$(grep -c 'Binding loop detected' /tmp/xinm-plasmashell.log 2>/dev/null || true)"
    # A duplicated Component.onCompleted / property assignment does not throw a
    # TypeError: the applet simply refuses to load and the desktop shows the
    # red "error loading Folder View" page. Count both so a broken containment
    # cannot pass the audit. Only the containment itself is counted: a fresh
    # config lets plasmashell build its stock panel first, whose unsupported
    # applets (cameraindicator, clipboard, devicenotifier, ...) log "error when
    # loading applet" before the session removes that panel.
    echo "propertyredefined=$(grep -c 'Property value set multiple times' /tmp/xinm-plasmashell.log 2>/dev/null || true)"
    echo "desktoploaderror=$(grep 'error when loading applet' /tmp/xinm-plasmashell.log 2>/dev/null | grep -c 'desktopcontainment' || true)"
    echo "== typeerror lines =="
    grep -n 'TypeError' /tmp/xinm-plasmashell.log 2>/dev/null || true
    echo "== referenceerror lines =="
    grep -n 'ReferenceError' /tmp/xinm-plasmashell.log 2>/dev/null || true
    echo "== propertyredefined / desktoploaderror lines =="
    grep -n 'Property value set multiple times\|error when loading applet.*desktopcontainment' /tmp/xinm-plasmashell.log 2>/dev/null || true
} > /tmp/xinm-qml-audit.txt 2>&1

kill "${SNI_PID:-}" 2>/dev/null || true
kill "${XEMBED_CLIENT_PID:-}" 2>/dev/null || true
kill "${XEMBED_PID:-}" 2>/dev/null || true
kill "${KDED_PID:-}" 2>/dev/null || true
kill "$PS" "$KAM" 2>/dev/null || true
wait "$PS" 2>/dev/null || true
