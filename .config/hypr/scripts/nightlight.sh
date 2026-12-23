#!/usr/bin/env bash
set -euo pipefail

state_file="${XDG_RUNTIME_DIR:-/tmp}/rice-nightlight.state"
cmd="${1:-status}"

is_on() {
    [ -f "$state_file" ] && [ "$(cat "$state_file")" = "on" ]
}

case "$cmd" in
    status)
        if is_on; then
            printf '{"text":"󰖔","tooltip":"Night Light: On (4000K) · Click to disable","class":"active"}\n'
        else
            printf '{"text":"󰖙","tooltip":"Night Light: Off · Click to enable 4000K","class":"inactive"}\n'
        fi
        ;;
    toggle)
        if ! command -v hyprsunset >/dev/null 2>&1; then
            notify-send -u critical "Night Light" "Install hyprsunset first" 2>/dev/null || true
            exit 1
        fi
        if is_on; then
            echo "off" > "$state_file"
            hyprctl hyprsunset identity >/dev/null 2>&1 || pkill -x hyprsunset || true
            notify-send -a "Night Light" -t 1800 "Night Light Off" "Restored neutral temperature" 2>/dev/null || true
        else
            echo "on" > "$state_file"
            if ! pgrep -x hyprsunset >/dev/null 2>&1; then
                hyprsunset -t 4000 </dev/null >/dev/null 2>&1 &
            else
                hyprctl hyprsunset temperature 4000 >/dev/null 2>&1 || true
            fi
            notify-send -a "Night Light" -t 1800 "Night Light On" "Warm 4000K filter active" 2>/dev/null || true
        fi
        pkill -RTMIN+8 -x waybar 2>/dev/null || true
        ;;
esac
