#!/usr/bin/env bash
set -euo pipefail

action="${1:-pick}"

if ! command -v cliphist >/dev/null 2>&1; then
    notify-send -u critical "Clipboard" "Install cliphist and wl-clipboard first" 2>/dev/null || true
    exit 1
fi

case "$action" in
    pick)
        if pkill -u "$(id -u)" -x wofi 2>/dev/null; then
            exit 0
        fi
        selected=$(cliphist list | wofi --dmenu --prompt "Clipboard history..." --width 680 --height 440) || exit 0
        [ -n "$selected" ] || exit 0
        printf '%s' "$selected" | cliphist decode | wl-copy
        notify-send -a "Clipboard" -t 1600 "Copied to clipboard" "${selected#*$'\t'}" 2>/dev/null || true
        ;;
    clear)
        cliphist wipe
        notify-send -a "Clipboard" -t 1800 "Clipboard history cleared" 2>/dev/null || true
        ;;
esac
