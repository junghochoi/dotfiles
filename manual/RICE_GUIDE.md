# Arch + Hyprland Rice Guide

Quick reference for installing, using, customizing, and rolling back this desktop setup.

## 1. First-Time Arch Setup

Print the full install commands at any time with `~/dotfiles/manual/setup-arch-rice.sh`, or run:

```sh
# 1. Official Arch packages
sudo pacman -S --needed \
  hyprland hyprpaper hyprlock hypridle hyprpicker hyprsunset hyprpolkitagent \
  xdg-desktop-portal-hyprland xdg-desktop-portal-gtk \
  waybar wofi swaync swayosd \
  grim slurp satty wl-clipboard cliphist \
  network-manager-applet blueman pavucontrol udiskie power-profiles-daemon \
  kanshi brightnessctl playerctl \
  kitty zsh starship fastfetch btop yazi eza bat zoxide fzf tmux neovim \
  fcitx5 fcitx5-gtk fcitx5-qt fcitx5-configtool \
  adw-gtk-theme python-gobject gtk-layer-shell qt5ct qt6ct qt5-wayland qt6-wayland \
  papirus-icon-theme ttf-jetbrains-mono-nerd noto-fonts noto-fonts-emoji \
  stow imagemagick

# 2. AUR packages
yay -S --needed \
  wlogout waypaper matugen-bin eww \
  bibata-cursor-theme catppuccin-gtk-theme-mocha catppuccin-gtk-theme-latte \
  sddm-theme-sugar-candy-git

# 3. Services + dotfiles symlinks
sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon swayosd-libinput-backend.service
cd ~/dotfiles && git pull && stow --restow .
systemctl --user daemon-reload
systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE
systemctl --user enable --now swayosd-server.service hyprpaper.service
~/.config/theme/theme catppuccin
```

If `stow` warns about an existing file in `~/.config/` (for example `~/.config/starship.toml` or `~/.config/gtk-3.0/settings.ini`), move or delete that old file first and rerun `stow --restow .`.

## 2. Keyboard Shortcuts (`Super+F1` shows live bindings)

| Shortcut | Action |
| --- | --- |
| `Super + Space` | Wofi application launcher |
| `Super + T` / `A` / `B` | Launch or focus Kitty / Chrome / Obsidian |
| `Super + E` | Dolphin graphical file manager |
| `Super + Y` | Floating Yazi terminal file manager |
| `Super + N` | Toggle SwayNC Notification Center |
| `Super + Shift + N` | Toggle macOS-style Control Center popover (Wi-Fi, BT, Night Light, Focus, Dark/Light, Brightness & Sound sliders, Media, Quick Dock) |
| `Super + ,` | Open System Settings GUI hub (Appearance, Network, Bluetooth, Sound, Displays, Keyboard/IME, Power, System) |
| `Super + D` | Toggle Desktop Dashboard (Eww widget, or floating Fastfetch + Btop fallback) |
| `Super + Escape` | Toggle Wlogout power menu (Arrow/Tab + Enter, Esc cancels) |
| `Super + Shift + X` | Lock screen immediately (`hyprlock`) |
| `Print` or `Super + Shift + P` | Region screenshot + Satty annotation (saves to `~/Pictures/Screenshots` and copies) |
| `Shift + Print` | Full-screen screenshot |
| `Ctrl + Print` | Active-window screenshot |
| `Super + C` | Clipboard history picker (`cliphist` + Wofi) |
| `Super + Shift + C` | Clear clipboard history |
| `Super + Shift + K` | Screen color picker (`hyprpicker`, copies hex and shows toast) |
| `Super + Shift + T` | Interactive theme picker (Catppuccin / Everforest, dark & light) |
| `Super + Alt + T` | Instant Dark / Light mode toggle |
| `Super + Shift + W` | Wallpaper picker (`waypaper` or Wofi fallback) |
| `Super + Alt + N` | Toggle Night Light (4000K warm filter via `hyprsunset`) |
| `Super + M` | Toggle maximized window (yellow border + `+N` count in Waybar) |
| `Super + Alt + E` / `R` | Equalize tiles / toggle split |
| `Super + S` / `Super + Shift + S` | Toggle scratchpad / send window to scratchpad |
| `Super + Ctrl + R` | Reload Hyprland config |

Laptop lid behavior: closing the lid while connected to `DP-3` disables `eDP-1` (clamshell mode) and re-enables it when opened; closing it undocked locks and suspends.

## 3. Clicking & Scrolling on Waybar

| Module | Left-click | Right-click | Scroll |
| --- | --- | --- | --- |
| Arch icon (`󰣇`) | Wofi app launcher | System Settings GUI | — |
| Workspaces | Switch workspace | — | Previous / next workspace |
| Media (`mpris`) | Play / pause | Next track | Next / previous track |
| Clock | Toggle short/full date format | Desktop dashboard | Scroll calendar months (in tooltip) |
| CPU / RAM | Open floating `btop` | — | — |
| Volume | Open `pavucontrol` | Mute toggle | Volume up / down |
| Wi-Fi | Open `nm-connection-editor` | — | — |
| Bluetooth | Open `blueman-manager` | — | — |
| IME (`EN` / `KO`) | Switch EN / KO (`fcitx5`) | Open `fcitx5-configtool` | — |
| Control Center (``) | Open macOS Control Center popover | Open System Settings GUI | — |
| Bell (``) | Open SwayNC Notifications | Toggle Do Not Disturb | — |
| Power (``) | Open Wlogout power menu | — | — |

## 4. Global Theme Switcher (`theme`)

One command switches colors across Hyprland, Waybar, Wofi, SwayNC, SwayOSD, Wlogout, Hyprlock, Hyprpaper, Kitty, Starship, Fastfetch, Btop, Tmux, Neovim, Yazi, GTK 3/4, Qt5/6, Fcitx5, Eww, and the browser startpage:

```sh
theme                     # List all palettes (* = active)
theme catppuccin          # Catppuccin Mocha (Dark)
theme catppuccin-latte    # Catppuccin Latte (Light)
theme everforest          # Everforest Dark Medium
theme everforest-light    # Everforest Light Medium
theme --toggle            # Flip dark <-> light for the current family
theme --pick              # Open frosted Wofi picker
theme --from-wallpaper ~/Pictures/wallpapers/photo.jpg          # Dynamic dark palette
theme --from-wallpaper ~/Pictures/wallpapers/photo.jpg --mode light
```

Hyprland, Waybar, SwayNC, SwayOSD, Hyprpaper, Kitty, Tmux, GTK `gsettings`, Fcitx5, and Eww reload live. Neovim, Btop, Yazi, and Qt pick up the new theme on next launch.

## 5. Extras (Terminal, Browser, SDDM)

- **Fastfetch**: run `ff` or `fastfetch` in Kitty.
- **Yazi**: run `y` in Zsh (quitting Yazi changes your shell directory to wherever you navigated).
- **Modern `ls` / `cat`**: `ls`, `ll`, `lt` use `eza` with icons; `cat` uses `bat`.
- **Browser New-Tab Startpage**: open `file:///home/<your-user>/.config/theme/startpage/index.html` and set it as your home/new-tab page (use `/` to focus search; supports `!gh`, `!aw`, `!yt`, `!r` bangs). It automatically matches your active wallpaper and theme.
- **SDDM Login Screen**: run `~/dotfiles/manual/sddm/install-sddm-theme.sh` after switching themes to sync the login screen colors and wallpaper.

## 6. Rolling Back

- Undo the entire rice overhaul: `git revert HEAD` (or `git reset --hard 2449f0f`).
- Undo just one component (for example Waybar): `git checkout 2449f0f -- .config/waybar`.
