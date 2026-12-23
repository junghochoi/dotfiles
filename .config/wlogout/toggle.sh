#!/usr/bin/env bash
set -euo pipefail

if pkill -u "$(id -u)" -x wlogout 2>/dev/null; then
    exit 0
fi

read -r h_margin v_margin < <(
    python3 - <<'PY' 2>/dev/null || echo "436 428"
import json
import subprocess

width, height = 1920.0, 1080.0
try:
    monitors = json.loads(
        subprocess.check_output(['hyprctl', '-j', 'monitors'], text=True, timeout=2)
    )
    focused = next((m for m in monitors if m.get('focused')), monitors[0] if monitors else None)
    if focused:
        w = float(focused['width'])
        h = float(focused['height'])
        if focused.get('transform', 0) in (1, 3, 5, 7):
            w, h = h, w
        scale = float(focused.get('scale', 1.0)) or 1.0
        width, height = w / scale, h / scale
except Exception:
    pass

# 5 cards x 192px + 4 x 22px gaps = 1048px wide, 224px tall
h_margin = max(48, int((width - 1048) / 2))
v_margin = max(120, int((height - 224) / 2))
print(h_margin, v_margin)
PY
)

cd "$HOME/.config/wlogout"
exec wlogout \
    --buttons-per-row 5 \
    --column-spacing 22 \
    --row-spacing 0 \
    --protocol layer-shell \
    --margin-top "$v_margin" \
    --margin-bottom "$v_margin" \
    --margin-left "$h_margin" \
    --margin-right "$h_margin"
