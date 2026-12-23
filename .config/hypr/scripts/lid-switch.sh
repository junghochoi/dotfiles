#!/usr/bin/env bash
set -euo pipefail

action="${1:-close}"
external_count=$(hyprctl -j monitors 2>/dev/null | python3 -c "import json,sys; ms=json.load(sys.stdin); print(sum(1 for m in ms if m.get('name') != 'eDP-1'))" 2>/dev/null || echo 0)

case "$action" in
    close)
        if [ "$external_count" -gt 0 ]; then
            hyprctl keyword monitor "eDP-1,disable" >/dev/null 2>&1 || true
        else
            pidof hyprlock >/dev/null 2>&1 || hyprlock &
            systemctl suspend
        fi
        ;;
    open)
        hyprctl keyword monitor "eDP-1,preferred,auto,1.2" >/dev/null 2>&1 || true
        ;;
esac
