#!/usr/bin/env bash
set -euo pipefail

mode="${1:-region}"
out_dir="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"

if ! command -v grim >/dev/null 2>&1; then
    notify-send -u critical "Screenshot" "Install grim, slurp, and satty first" 2>/dev/null || true
    exit 1
fi

geom=""
case "$mode" in
    region)
        geom=$(slurp) || exit 0
        [ -n "$geom" ] || exit 0
        ;;
    window)
        geom=$(hyprctl -j activewindow | /usr/bin/python3 -c "import json,sys; w=json.load(sys.stdin); print(f\"{w['at'][0]},{w['at'][1]} {w['size'][0]}x{w['size'][1]}\")") || exit 0
        [ -n "$geom" ] || exit 0
        ;;
    screen)
        ;;
    *)
        exit 1
        ;;
esac

mkdir -p "$out_dir"
out_file="$out_dir/shot-$(date +%Y%m%d-%H%M%S).png"

run_grim() {
    if [ -n "$geom" ]; then
        grim -g "$geom" -
    else
        grim -
    fi
}

if command -v satty >/dev/null 2>&1; then
    run_grim | satty --filename - \
        --output-filename "$out_file" \
        --copy-command wl-copy \
        --early-exit \
        --actions-on-enter save-to-clipboard \
        --save-after-copy
else
    run_grim > "$out_file"
    if command -v wl-copy >/dev/null 2>&1; then
        wl-copy < "$out_file"
    fi
    notify-send -a "Screenshot" -i "$out_file" "Screenshot saved" "$out_file" 2>/dev/null || true
fi
