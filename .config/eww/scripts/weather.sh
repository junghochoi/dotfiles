#!/usr/bin/env bash
set -euo pipefail

cache="${XDG_CACHE_HOME:-$HOME/.cache}/rice-weather.txt"
mkdir -p "$(dirname "$cache")"

if [ -f "$cache" ] && [ $(( $(date +%s) - $(stat -c %Y "$cache") )) -lt 900 ]; then
    cat "$cache"
    exit 0
fi

weather=$(curl -fsS --max-time 3 'https://wttr.in/?format=%c+%t+%C' 2>/dev/null | tr -s ' ' || true)
if [ -n "$weather" ]; then
    printf '%s\n' "$weather" | tee "$cache"
else
    printf '󰖐 Weather offline\n'
fi
