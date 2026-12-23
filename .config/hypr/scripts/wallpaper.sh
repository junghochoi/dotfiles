#!/usr/bin/env bash
set -euo pipefail

if command -v waypaper >/dev/null 2>&1; then
    exec waypaper
fi

# Fallback Wofi picker over ~/Pictures/wallpapers + theme wallpapers
dirs=("$HOME/Pictures/wallpapers" "$HOME/.config/theme")
candidates=()
for d in "${dirs[@]}"; do
    [ -d "$d" ] || continue
    while IFS= read -r -d '' f; do
        candidates+=("$f")
    done < <(find "$d" -maxdepth 2 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -name 'wallpaper' \) -print0)
done

if [ "${#candidates[@]}" -eq 0 ]; then
    notify-send -a "Wallpaper" "No wallpapers found" "Add images to ~/Pictures/wallpapers or install waypaper" 2>/dev/null || true
    exit 0
fi

chosen=$(printf '%s\n' "${candidates[@]}" | wofi --dmenu --prompt "Wallpaper (applies + optional dynamic colors)..." --width 720 --height 420) || exit 0
[ -n "$chosen" ] || exit 0

if command -v hyprctl >/dev/null 2>&1; then
    hyprctl hyprpaper wallpaper ",$chosen,cover" >/dev/null 2>&1 || true
fi
notify-send -a "Wallpaper" -t 2000 "Wallpaper updated" "$(basename "$chosen")" 2>/dev/null || true
