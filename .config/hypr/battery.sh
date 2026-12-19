#!/bin/sh
bat=""
for b in /sys/class/power_supply/BAT*; do
    [ -r "$b/capacity" ] && { bat="$b"; break; }
done
[ -n "$bat" ] || exit 0

cap=$(cat "$bat/capacity")
theme="${THEME_LOCK_CONF:-$HOME/.config/theme/active/lock.conf}"

color_for() {
    hex=$(sed -n "s/^\\\$rice_$1 = rgba(\([0-9a-fA-F]\{6\}\).*/\1/p" "$theme" 2>/dev/null)
    printf '#%s' "${hex:-$2}"
}

if [ "$cap" -le 20 ]; then
    color=$(color_for red f38ba8)
elif [ "$cap" -le 50 ]; then
    color=$(color_for yellow f9e2af)
else
    color=$(color_for green a6e3a1)
fi

if [ "$cap" -lt 10 ]; then
    text=" ${cap}% "
else
    text="${cap}%"
fi

printf '<span foreground="%s"><b>%s</b></span>\n' "$color" "$text"
