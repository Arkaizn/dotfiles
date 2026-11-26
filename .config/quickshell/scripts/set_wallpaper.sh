#!/usr/bin/env bash

# set_wallpaper.sh [--login] [--fast] [--no-wal]
#   --login   niri's startup: no wipe (it's there at once)
#   --fast    no wipe either (a theme switch under its transition); prints "shown" once awww has it
#   --no-wal  picture only: no wal / niri colours / OpenRGB (the theme engine handles the colours)
LOGIN=0; FAST=0; NOWAL=0
for a in "$@"; do case "$a" in --login) LOGIN=1 ;; --fast) FAST=1 ;; --no-wal) NOWAL=1 ;; esac; done
WALLPAPER="${QS_WALLPAPER_FILE:-${HOME}/.local/share/backgrounds/pywallpaper.png}"
HYPRLOCK_COLORS_CACHE="${HOME}/.cache/wal/hyprlock_colors"

# Set wallpaper awww first: at login it's what shows until the lockscreen is up
# (the blur below takes a moment)
# setsid -f: fully detached, so stopping this script from quickshell leaves them running
pgrep -x awww-daemon >/dev/null 2>&1 || setsid -f awww-daemon >/dev/null 2>&1
# wait (max ~2s) for the daemon to answer before sending it an image
for _ in {1..20}; do awww query >/dev/null 2>&1 && break; sleep 0.1; done

# Set wallpaper awww (--login, from niri's startup: no wipe, it's there at once)
if [ $LOGIN = 1 ] || [ $FAST = 1 ]; then
    awww img "$WALLPAPER" --transition-type none
else
    awww img "$WALLPAPER" --transition-type wipe --transition-angle 210 --transition-fps 60 --transition-duration .5
fi

echo shown

# Generate blurred wallpaper (same directory as the source wallpaper)
filename=$(basename -- "$WALLPAPER")
base="${filename%.*}"
ext="${filename##*.}"
WALLPAPER_DIR="$(dirname -- "$WALLPAPER")"
BLURRED="${WALLPAPER_DIR}/${base}-blurred.${ext}"

magick "$WALLPAPER" -resize 10% -blur 0x6 -resize 1000% "$BLURRED"

# kill wallpaper
pkill swaybg 2>/dev/null || true
# Set wallpaper swaybg
setsid -f swaybg -i "$BLURRED" -m fill >/dev/null 2>&1

[ $NOWAL = 1 ] && exit 0

# Remove cache
rm -fr ~/.cache/wal/schemes

# Run pywal
# light or dark scheme, as chosen in Settings → Shell → Theme (scripts/color-mode.sh)
if [ "$(cat "$HOME/.local/state/quickshell/color-mode" 2>/dev/null)" = light ]; then
    wal -i "$WALLPAPER" -n -l 2>/dev/null || true
else
    wal -i "$WALLPAPER" -n 2>/dev/null || true
fi

# Quickshell: services/Colors.qml reads ~/.cache/wal/colors.json (written by wal
# above) and updates live — no generated QML copied in, so the shell doesn't
# reload and open windows (settings, calendar) stay open.

# Niri
bash ~/.config/niri/niri-colors.sh

# OpenRGB - use pywal color directly. Read from colors.json, checked as
# #rrggbb — not `source colors.sh`: pywal writes its values unchecked, so a
# crafted theme would run as code here
color11=$(jq -r '.colors.color11 // empty' "$HOME/.cache/wal/colors.json" 2>/dev/null)
if [[ "$color11" =~ ^#[0-9a-fA-F]{6}$ ]]; then
    openrgb --color "${color11#\#}" 2>/dev/null || true
fi

