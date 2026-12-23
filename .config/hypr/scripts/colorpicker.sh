#!/usr/bin/env bash
set -euo pipefail

if ! command -v hyprpicker >/dev/null 2>&1; then
    notify-send -u critical "Color Picker" "Install hyprpicker first" 2>/dev/null || true
    exit 1
fi

color=$(hyprpicker -a -n) || exit 0
[ -n "$color" ] || exit 0
notify-send -a "Hyprpicker" -t 2500 "Color copied" "$color" 2>/dev/null || true
