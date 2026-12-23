#!/usr/bin/env bash
set -euo pipefail

cmd="${1:-status}"

if ! command -v fcitx5-remote >/dev/null 2>&1; then
    if [ "$cmd" = "status" ]; then
        printf '{"text":"EN","tooltip":"Keyboard: English (US)","class":"en"}\n'
    fi
    exit 0
fi

case "$cmd" in
    toggle)
        fcitx5-remote -t 2>/dev/null || true
        pkill -RTMIN+10 -x waybar 2>/dev/null || true
        ;;
    status)
        im=$(fcitx5-remote -n 2>/dev/null || echo "keyboard-us")
        case "$im" in
            *hangul*|*korean*|*ko*)
                printf '{"text":"KO","tooltip":"Input: Korean (Hangul) · Click to switch · Right-click: Fcitx5 config","class":"ko"}\n'
                ;;
            *mozc*|*anthy*|*jp*|*japanese*)
                printf '{"text":"JA","tooltip":"Input: Japanese (%s) · Click to switch","class":"other"}\n' "$im"
                ;;
            *pinyin*|*rime*|*zh*)
                printf '{"text":"ZH","tooltip":"Input: Chinese (%s) · Click to switch","class":"other"}\n' "$im"
                ;;
            *)
                printf '{"text":"EN","tooltip":"Input: English (US) · Click to switch · Right-click: Fcitx5 config","class":"en"}\n'
                ;;
        esac
        ;;
esac
