# Desktop themes

Start in `~/dotfiles/.config/theme`. The live path `~/.config/theme` points here.
Run `./theme` to list palettes. An asterisk marks the selection on disk.

```sh
./theme everforest    # Everforest Dark Medium
./theme catppuccin    # Catppuccin Mocha
```

The `theme` command in interactive Zsh is an alias from `~/dotfiles/.zshrc`.
In scripts or agent shells, use `~/.config/theme/theme` directly. The generator
uses Python 3.11+ and the standard library (`tomllib`).

## Where to make changes

- **Colors** live in [palettes.toml](palettes.toml). To add a palette, copy a
  complete section, give it a unique lowercase name such as `[nord]`, and
  replace the values with six hex digits each, without a leading `#`.
  Run `./theme nord` to generate and select it.
- **Output formats and reload commands** live in [theme](theme). When adding
  a component, reuse an existing output if possible. Add any new palette
  keys to every section.
- **Layout, fonts and behavior** generally live in the component files below.
  SwayNC's radius and notification opacity are set in the generator.

Each run with a palette name rewrites that palette's generated files and
atomically replaces the relative `active` symlink. Hand edits inside
`everforest/` or `catppuccin/` will be overwritten. Regenerate every palette
after changing shared output formats.

## Component map

Paths in the middle column are relative to `~/dotfiles/.config/`.

| Generated file under `theme/active/` | Consumer | When changes appear |
| --- | --- | --- |
| `colors.lua` | `hypr/appearance.lua` | `hyprctl reload` |
| `colors.css` | `waybar/style.css` | Waybar receives SIGUSR2 |
| `colors.css` | `hypr/keybindings.css` | Next shortcut menu |
| `wofi.css` | `wofi/style.css` (symlink) | Next launcher |
| `swayosd.css` | `swayosd/style.css` (symlink) | `swayosd-server` restarts |
| `wlogout.css`, `wlogout-icons/` | `wlogout/style.css`, `wlogout/wlogout-icons` (symlinks) | Next power menu |
| `notifications.css` | `swaync/style.css` | `swaync-client -rs` |
| `kitty.conf` | `kitty/kitty.conf` | Kitty receives SIGUSR1 |
| `lock.conf` | `hypr/hyprlock.conf` | Next lock screen |
| `wallpaper` | `hypr/hyprpaper.conf`, `hypr/hyprlock.conf` | `hyprpaper` restarts / next lock screen |

Waybar and Wofi use GTK named colors such as `@rice_accent`. SwayNC imports
`/etc/xdg/swaync/style.css` first, then overrides its GTK 4 CSS variables.
Neovim, tmux and system GTK/Qt themes are currently independent.

## Verify changes

**`--no-reload` still changes the selection.** To test generation without
touching the live desktop, run this from the theme directory in a subshell.

```sh
(
  set -eu
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  cp theme palettes.toml "$tmp/"
  cd "$tmp"
  for name in everforest catppuccin; do
    ./theme "$name" --no-reload
    test "$(readlink active)" = "$name"
    for file in colors.css colors.lua notifications.css wofi.css swayosd.css wlogout.css kitty.conf lock.conf; do
      test -s "active/$file"
    done
    for icon in lock logout suspend reboot shutdown; do
      test -s "active/wlogout-icons/${icon}.svg"
      test -s "active/wlogout-icons/${icon}-focus.svg"
    done
    luac -p active/colors.lua
  done
)
```

This smoke test needs `luac` and checks generation and Lua syntax. Add new
palette names to the loop. For a visual check, record `readlink active`,
switch themes in Hyprland, check `hyprctl configerrors`, and open Wofi
(Super+Space) and SwayNC (Super+N). Reapply the original theme when done.

Reloads require access to the desktop session. The switcher skips missing
commands and processes and reports failed reloads without rolling back the
selection. If the desktop looks stale, rerun the selected theme from a
terminal inside Hyprland. Check `readlink -f ~/.config/theme/active` if
multiple components cannot find their files.
