#!/usr/bin/env bash
set -euo pipefail

# Sync active rice theme into SDDM (requires sddm-theme-sugar-candy or similar)
theme_dir="/usr/share/sddm/themes/sugar-candy"
active_dir="$HOME/.config/theme/active"

if [ ! -d "$theme_dir" ]; then
    echo "Install an SDDM theme first (e.g. yay -S sddm-theme-sugar-candy-git) or adjust theme_dir."
    exit 1
fi

sudo cp "$active_dir/wallpaper" "$theme_dir/Backgrounds/rice-wallpaper"
sudo sed "s|Background=.*|Background=\"Backgrounds/rice-wallpaper\"|" "$active_dir/sddm.conf" | sudo tee "$theme_dir/theme.conf.user" >/dev/null
sudo mkdir -p /etc/sddm.conf.d
printf '[Theme]\nCurrent=sugar-candy\nCursorTheme=Bibata-Modern-Ice\n' | sudo tee /etc/sddm.conf.d/10-rice.conf >/dev/null
echo "Synced SDDM theme with $(readlink -f "$active_dir")"
