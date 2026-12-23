#!/usr/bin/env bash
set -euo pipefail

# Official Arch repo packages for the full desktop rice
OFFICIAL_PKGS=(
    hyprland hyprpaper hyprlock hypridle hyprpicker hyprsunset hyprpolkitagent
    xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
    waybar wofi swaync swayosd
    grim slurp satty wl-clipboard cliphist
    network-manager-applet blueman pavucontrol udiskie power-profiles-daemon
    kanshi brightnessctl playerctl
    kitty zsh starship fastfetch btop yazi eza bat zoxide fzf tmux neovim
    fcitx5 fcitx5-gtk fcitx5-qt fcitx5-configtool
    adw-gtk-theme python-gobject gtk-layer-shell qt5ct qt6ct qt5-wayland qt6-wayland
    papirus-icon-theme ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji
    stow imagemagick
)

# AUR packages (install with yay or paru)
AUR_PKGS=(
    wlogout
    waypaper
    matugen-bin
    eww
    bibata-cursor-theme
    catppuccin-gtk-theme-mocha
    catppuccin-gtk-theme-latte
    sddm-theme-sugar-candy-git
)

echo "=== 1. Official packages ==="
echo "sudo pacman -S --needed ${OFFICIAL_PKGS[*]}"
echo ""
echo "=== 2. AUR packages ==="
echo "yay -S --needed ${AUR_PKGS[*]}"
echo ""
echo "=== 3. Enable services & stow ==="
cat <<'EOF'
sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon swayosd-libinput-backend.service
cd ~/dotfiles && stow --restow .
systemctl --user daemon-reload
systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE
systemctl --user enable --now swayosd-server.service hyprpaper.service
systemctl --user restart xdg-desktop-portal xdg-desktop-portal-gtk 2>/dev/null || true
~/.config/theme/theme catppuccin
EOF
