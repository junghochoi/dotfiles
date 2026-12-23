#!/usr/bin/env bash
set -euo pipefail

cmd="${1:-status}"

if ! command -v powerprofilesctl >/dev/null 2>&1; then
    if [ "$cmd" = "status" ]; then
        printf '{"text":"","tooltip":"power-profiles-daemon not installed","class":"unavailable"}\n'
    else
        notify-send -u critical "Power Profile" "Install power-profiles-daemon first" 2>/dev/null || true
    fi
    exit 0
fi

current=$(powerprofilesctl get 2>/dev/null || echo "balanced")

case "$cmd" in
    status)
        case "$current" in
            performance) icon="󰓅"; label="Performance" ;;
            power-saver) icon="󰌪"; label="Power Saver" ;;
            *) icon="󰾅"; label="Balanced" ;;
        esac
        printf '{"text":"%s","tooltip":"Power Profile: %s · Click to cycle","class":"%s"}\n' "$icon" "$label" "$current"
        ;;
    cycle)
        case "$current" in
            power-saver) next="balanced" ;;
            balanced) next="performance" ;;
            *) next="power-saver" ;;
        esac
        powerprofilesctl set "$next"
        notify-send -a "Power" -t 1800 "Power Profile" "Switched to $next" 2>/dev/null || true
        pkill -RTMIN+9 -x waybar 2>/dev/null || true
        ;;
esac
