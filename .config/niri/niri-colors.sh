#!/bin/bash
# niri border colours from pywal (~/.cache/wal/colors.json).
#
# Which colours the border gradient (// @from=… @to=… in layout.kdl) gets:
#   Blur / plain pywal                    the wallpaper's color1 -> color2
#   a theme, "colours from wallpaper" on  the wallpaper's color1 -> color2 (from the copy
#                                         the Quickshell theme engine keeps of them)
#   a theme with fixed colours            the theme's accents color6 -> color5 (its color1 /
#                                         color2 are its red "danger" and green "success")
# Values are read with jq and checked as #rrggbb: colors.sh isn't sourced, since pywal
# writes its values unchecked.

CONFIG=~/.config/niri/config/layout.kdl
COLORS=~/.cache/wal/colors.json
STATE=~/.local/state/quickshell
QS=~/.config/quickshell

hex() { jq -r --arg k "$2" '.colors[$k] // empty' "$1" 2>/dev/null | grep -xiE '#[0-9a-f]{6}'; }
same16() { # the same 16 colours in both files?
  [ -s "$1" ] && [ -s "$2" ] || return 1
  local q='[range(0;16) as $i | (.colors["color\($i)"] // "" | ascii_downcase | .[0:7])]'
  [ "$(jq -c "$q" "$1" 2>/dev/null)" = "$(jq -c "$q" "$2" 2>/dev/null)" ]
}

[ -s "$COLORS" ] || exit 0

SRC=$COLORS; FROM=color1; TO=color2

# Is a Quickshell theme's palette live? (colors.json is the file the theme engine gave wal)
if same16 "$COLORS" "$STATE/looks-wal-theme.json"; then
  active=$(jq -r '.looks.active // "blur"' "$QS/settings.json" 2>/dev/null)
  if [ -n "$active" ] && [ "$active" != blur ]; then
    # the theme engine's rule (Looks.walMode)
    walmode=$(jq -r --arg id "$active" --argjson def \
      "$(jq '.parts.palette.pywalDefault == true' "$QS/themes/$active/theme.json" 2>/dev/null || echo false)" \
      '.looks as $l | ($l.pywalPer[$id] // "") as $p
       | ($p == "wal" or ($p != "fixed" and (if $l.pywal == null then $def else $l.pywal end)))' \
      "$QS/settings.json" 2>/dev/null)
    if [ "$walmode" = true ]; then
      # the wallpaper that's up: the theme's own picture, or mine
      if [ "$(jq -r '.key // "own"' "$STATE/looks-wallpaper.json" 2>/dev/null)" != own ] \
         && [ -n "$(hex "$STATE/looks-wal-themewall.json" color1)" ]; then
        SRC=$STATE/looks-wal-themewall.json
      elif [ -n "$(hex "$STATE/looks-wal-before.json" color1)" ]; then
        SRC=$STATE/looks-wal-before.json
      else
        FROM=color6; TO=color5
      fi
    else
      FROM=color6; TO=color5
    fi
  fi
fi

# Regular colours (lines ending in // @colorN): always the live colors.json
for i in $(seq 0 15); do
  v=$(hex "$COLORS" "color$i") || continue
  sed -E "s/\"[^\"]+\"(.*@color$i)\$/\"$v\"\\1/" -i "$CONFIG"
done

# The gradient (the line with // @from=… @to=…)
FROM_VALUE=$(hex "$SRC" "$FROM")
TO_VALUE=$(hex "$SRC" "$TO")
if [ -n "$FROM_VALUE" ] && [ -n "$TO_VALUE" ]; then
  sed -E "s/from=\"[^\"]+\"(.*@from=)/from=\"$FROM_VALUE\"\\1/; s/to=\"[^\"]+\"(.*@to=)/to=\"$TO_VALUE\"\\1/" -i "$CONFIG"
fi
