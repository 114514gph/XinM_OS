#!/bin/bash
# Write the session kdeglobals for XinM.
#
# Qt's built-in KDE platform theme (QKdeTheme, the fallback used when the
# plasma-integration Qt plug-in is not installed) reads the palette from
# explicit [Colors:*] keys in kdeglobals. It does not know how to resolve
# "ColorScheme=<name>" against share/color-schemes/<name>.colors the way
# KColorScheme does. With only the scheme name in kdeglobals every Qt Quick /
# Kirigami surface falls back to the built-in light palette: black dialog
# headings and black symbolic icons on the dark purple (#2B1450) Plasma
# surface, and white QMenu backgrounds.
#
# KColorSchemeManager (which KColorScheme, the Breeze QStyle and KIconThemes'
# icon colouring all go through for their "current scheme") does not look at
# [Colors:*] at all: it reads [UiSettings] ColorScheme=<display name from the
# .colors file's [General] Name=>, locates share/color-schemes/<file>.colors
# and exports KDE_COLOR_SCHEME_PATH. With no such key it falls back to the
# light "BreezeLight" scheme, which is why QMenu / KColorScheme users stayed
# white/breeze-light even after [Colors:*] was filled in.
#
# This script expands the chosen .colors file into kdeglobals so all three
# readers (QKdeTheme, KColorScheme, KColorSchemeManager) resolve to the same
# XinM purple palette. The .colors file must be installed under
# <prefix>/share/color-schemes/ so KColorSchemeManager can find it.
#
#   xinm-write-kdeglobals.sh <scheme.colors> <out-kdeglobals> [icon-theme]
set -euo pipefail

COLORS_FILE=${1:?usage: xinm-write-kdeglobals.sh <scheme.colors> <out-kdeglobals> [icon-theme]}
OUT_FILE=${2:?usage: xinm-write-kdeglobals.sh <scheme.colors> <out-kdeglobals> [icon-theme]}
ICON_THEME=${3:-XinM}

if [ ! -r "$COLORS_FILE" ]; then
    echo "xinm-write-kdeglobals: missing color scheme $COLORS_FILE" >&2
    exit 1
fi

scheme_name=$(sed -n 's/^ColorScheme=//p' "$COLORS_FILE" | head -n 1)
if [ -z "$scheme_name" ]; then
    echo "xinm-write-kdeglobals: no ColorScheme= in $COLORS_FILE" >&2
    exit 1
fi

# Display name as KColorSchemeModel reports it (NameRole): [General] Name=.
# Falls back to the ColorScheme= id, which is what the model uses when the
# file has no Name= key.
scheme_label=$(sed -n 's/^Name=//p' "$COLORS_FILE" | head -n 1)
if [ -z "$scheme_label" ]; then
    scheme_label=$scheme_name
fi
# KColorSchemeModel turns a localized Name[xx] into the display name when the
# locale matches. XinMPurple.colors deliberately carries no Name[xx] variants,
# so the label is locale independent; refuse files where that would break.
if grep -q '^Name\[' "$COLORS_FILE"; then
    echo "xinm-write-kdeglobals: $COLORS_FILE has localized Name[xx] keys; KColorSchemeManager would not match '$scheme_label' in those locales" >&2
    exit 1
fi

# The colour sections run from the first [Colors:*]/[ColorEffects:*] header up
# to [General]. [General] in a .colors file carries translated Name[xx] keys
# that do not belong in kdeglobals, so it is not copied.
if ! grep -q '^\[Colors:Window\]' "$COLORS_FILE"; then
    echo "xinm-write-kdeglobals: $COLORS_FILE has no [Colors:Window] section" >&2
    exit 1
fi

mkdir -p "$(dirname "$OUT_FILE")"
{
    printf '[General]\n'
    printf 'ColorScheme=%s\n' "$scheme_name"
    printf '\n[Icons]\n'
    printf 'Theme=%s\n' "$ICON_THEME"
    printf '\n[KDE]\n'
    printf 'SingleClick=true\n'
    printf '\n[UiSettings]\n'
    printf 'ColorScheme=%s\n' "$scheme_label"
    printf '\n'
    awk '
        /^\[/ {
            if ($0 ~ /^\[Colors:/ || $0 ~ /^\[ColorEffects:/) copy = 1
            else if ($0 == "[General]") copy = 0
        }
        copy { print }
    ' "$COLORS_FILE"
} > "$OUT_FILE"

# Self-check: QKdeTheme reads Window/BackgroundNormal, Window/ForegroundNormal
# and View/ForegroundNormal from these exact sections. A silent miss puts us
# back on black-on-purple, so fail loudly here instead.
for key in 'BackgroundNormal=' 'ForegroundNormal='; do
    for section in 'Colors:Window' 'Colors:View'; do
        if ! awk -v s="[$section]" -v k="$key" '
            $0 == s { inside = 1; next }
            /^\[/ { inside = 0 }
            inside && index($0, k) == 1 { found = 1 }
            END { exit(found ? 0 : 1) }
        ' "$OUT_FILE"; then
            echo "xinm-write-kdeglobals: [$section] $key missing in $OUT_FILE" >&2
            exit 1
        fi
    done
done

if ! awk -v want="$scheme_label" '
    /^\[/ { inside = ($0 == "[UiSettings]") }
    inside && $0 == "ColorScheme=" want { found = 1 }
    END { exit(found ? 0 : 1) }
' "$OUT_FILE"; then
    echo "xinm-write-kdeglobals: [UiSettings] ColorScheme=$scheme_label missing in $OUT_FILE" >&2
    exit 1
fi

echo "xinm-write-kdeglobals: wrote $OUT_FILE (scheme=$scheme_name label=$scheme_label icons=$ICON_THEME)"