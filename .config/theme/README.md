# Desktop themes

Start in `~/dotfiles/.config/theme`. The live path `~/.config/theme` points here.
Run `theme` (or `~/.config/theme/theme`) to list palettes. An asterisk marks the active selection.

```sh
theme catppuccin        # Catppuccin Mocha (Dark)
theme catppuccin-latte  # Catppuccin Latte (Light)
theme everforest        # Everforest Dark Medium
theme everforest-light  # Everforest Light Medium
theme --toggle          # Flip dark <-> light for the active family
theme --pick            # Interactive frosted Wofi theme picker
theme --from-wallpaper ~/Pictures/wallpapers/img.jpg  # Dynamic matugen/extractor theme
theme --all             # Regenerate all palettes without changing active
```

## Component map

Paths in the middle column are relative to `~/dotfiles/.config/`.

| Generated file under `theme/active/` | Consumer | Reload |
| --- | --- | --- |
| `colors.lua` | `hypr/appearance.lua`, `hypr/environment.lua` | `hyprctl reload` |
| `colors.css` | `waybar/style.css`, `hypr/keybindings.css` | Waybar SIGUSR2 |
| `wofi.css` | `wofi/style.css` (symlink) | Next launcher |
| `swayosd.css` | `swayosd/style.css` (symlink) | `swayosd-server.service` restart |
| `wlogout.css`, `wlogout-icons/` | `wlogout/style.css`, `wlogout/wlogout-icons` | Next power menu |
| `notifications.css` | `swaync/style.css` | `swaync-client -rs` |
| `kitty.conf` | `kitty/kitty.conf` | Kitty SIGUSR1 |
| `lock.conf`, `wallpaper` | `hypr/hyprlock.conf`, `hypr/hyprpaper.conf` | `hyprpaper.service` restart / next lock |
| `btop.theme` | `btop/themes/current.theme` (symlink) | Next `btop` |
| `tmux.conf` | `tmux/tmux.conf` | `tmux source-file` |
| `nvim.lua` | `nvim/lua/core/options.lua` | Next Neovim launch |
| `starship.toml` | `starship.toml` (symlink) | Immediate in next prompt |
| `fastfetch.jsonc` | `fastfetch/config.jsonc` (symlink) | Next `fastfetch` |
| `yazi.toml` | `yazi/theme.toml` (symlink) | Next `yazi` |
| `gtk.css`, `gtk-settings.ini` | `gtk-3.0/`, `gtk-4.0/` (symlinks) | `gsettings` + next GTK app |
| `qt.conf` | `qt5ct/colors/rice.conf`, `qt6ct/colors/rice.conf` | Next Qt app |
| `fcitx5.conf` | `fcitx5/themes/rice/theme.conf` (symlink) | `fcitx5-remote -r` |
| `eww.scss` | `eww/eww.scss` | `eww reload` |
| `startpage.css` | `theme/startpage/index.html` | Browser tab reload |
| `sddm.conf` | `manual/sddm/install-sddm-theme.sh` | Run SDDM sync script |
