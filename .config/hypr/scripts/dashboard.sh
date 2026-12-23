#!/usr/bin/env bash
set -euo pipefail

if command -v eww >/dev/null 2>&1 && [ -f "$HOME/.config/eww/eww.yuck" ]; then
    pgrep -x eww >/dev/null 2>&1 || eww daemon
    exec eww open --toggle dashboard
fi

if pgrep -f 'kitty --class rice-float' >/dev/null 2>&1; then
    pkill -f 'kitty --class rice-float'
    exit 0
fi

exec kitty --class rice-float --title "System Dashboard" -e sh -c 'fastfetch 2>/dev/null || true; echo ""; exec btop'
