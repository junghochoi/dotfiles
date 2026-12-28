# Installing the dotfiles

| Where | What to install |
| --- | --- |
| Home server or SSH account | [1. Core](#1-core) only. Pick extras from [2. Optional CLI tools](#2-optional-cli-tools) as needed. |
| Laptop or desktop with a different desktop environment | Follow the same steps as the server. Keep your existing desktop. Optionally add [Kitty](#kitty-terminal). |
| Personal Arch workstation running Hyprland | Install the packages in 1 and 2, then use [3. Personal workstation](#3-personal-workstation) to link everything. Finish the tmux and Neovim steps from 1 after linking. |

The shell, tmux and editor configs are portable. Package commands below use
Arch Linux. On other systems, use your package manager's equivalents. Run
commands as your normal user in Bash or Zsh. In interactive Zsh, run
`setopt interactivecomments` before pasting blocks with comments.

## 1. Core

### Packages and checkout

```sh
sudo pacman -Syu --needed git zsh starship fzf tmux neovim ripgrep fd \
  base-devel tree-sitter-cli curl unzip nodejs yarn
# Skip the clone if you already have ~/dotfiles.
git clone https://github.com/junghochoi/dotfiles.git ~/dotfiles
cd ~/dotfiles
```

Neovim uses a C compiler and the Tree-sitter CLI to build parsers. Node.js
and Yarn build the Markdown preview plugin on first install, even on a server.
If you use SSH, select a Nerd Font in the terminal on the **client** for icons.

### Link only the terminal configs

**For a server or CLI-only install**, use the following helper. Skip this
block on the full Hyprland workstation, which uses Stow in section 3.
Running `stow .` at the repository root would also link desktop files.

```sh
link_dotfiles() {
  local item dest
  for item in "$@"
  do
    dest="$HOME/$item"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      printf 'Keeping existing %s\n' "$dest"
      continue
    fi
    mkdir -p "$(dirname "$dest")" && ln -s "$HOME/dotfiles/$item" "$dest"
  done
}

link_dotfiles .zshrc .config/starship.toml .config/tmux .config/nvim \
  .config/theme/active/tmux.conf .config/theme/active/nvim.lua
```

If a destination is skipped, inspect it with `ls -ld`. Move any old config
you want to replace to a backup outside the checkout, then repeat the call.
Keep the checkout in place. Edits to linked files change the repository.

The last two links supply tmux and Neovim colors. Starship follows the
repository's own palette link. No desktop theme command or graphical service
is needed. Skip the `theme` alias on a server.

### Zsh and Git

Run `zsh` to try the prompt. To make it your login shell, run
`chsh -s "$(command -v zsh)"` if your system permits it. On a remote machine,
test a second SSH login before closing your existing session.

The sample [.gitconfig](.gitconfig) contains a personal name and email.
Merge any aliases you want into your own `~/.gitconfig` and set your own
`user.name` and `user.email` with `git config --global`. The branch aliases use fzf.

### tmux and TPM

Clone the tmux plugin manager once, then start tmux.

```sh
git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm
tmux
```

Press **Ctrl+Space**, release, then **Shift+I** to install plugins including
vim-tmux-navigator. If an existing server uses the old prefix, first run
`tmux source-file ~/.config/tmux/tmux.conf` in a shell.

### Neovim

Launch `nvim` with internet access. lazy.nvim bootstraps itself. Run
`:Lazy restore` to use the checked-in lockfile, then `:TSUpdate`. Restart
Neovim and run `:checkhealth`. If Markdown preview failed to build, check
`yarn --version` and run `:Lazy build markdown-preview.nvim`. Leave
`~/.config/nvim-work` absent unless you have the separate work modules.

**A home server can stop here.** Verify the prompt in Zsh, check that
`tmux show-options -gv prefix` prints `C-Space` inside tmux, and open
`:Lazy` in Neovim to check for failed plugin installs.

## 2. Optional CLI tools

### Shell utilities

Choose the tools you use. On the full workstation, install the first group
for the configured shortcuts and Settings app.

```sh
sudo pacman -S --needed zoxide eza bat fastfetch btop less
# Only for repositories using Git LFS
sudo pacman -S --needed git-lfs
git lfs install
```

For a CLI-only install, use the helper from section 1 in the same shell.
Remove any entries for tools you skipped. Stow handles these on the workstation.

```sh
link_dotfiles .config/fastfetch .config/btop
```

Open a new Zsh shell and try `ff` (Fastfetch), `ll` (eza), `cat` (bat) and
`z` (zoxide). Zsh also loads
NVM from `~/.nvm` and Docker completions if present.

### Language servers, formatters and linters

Install the tools for the languages you edit. The default
[LSP config](.config/nvim/lua/config/lspconfig.lua) enables Lua, HTML and
clangd. For all three, run the following, then `:MasonInstall html-lsp`
inside Neovim. Restart and check `:checkhealth vim.lsp` and `:ConformInfo`
in a source file.

```sh
sudo pacman -S --needed lua-language-server clang npm
```

Install only the [formatters](.config/nvim/lua/plugins/conform.lua) and
[linters](.config/nvim/lua/plugins/nvim-lint.lua) your projects use.
Make the corresponding commands available on PATH.

| Files | Tool |
| --- | --- |
| C/C++ | `clang-format` from `clang` |
| Go | `gofmt` from `go` |
| JavaScript, TypeScript, JSX, TSX, CSS, SCSS, HTML, JSON | `prettier` |
| Bazel, Dart, Java, Kotlin | `buildifier`, Dart SDK, `google-java-format`, `ktfmt` respectively |
| Python | `pyformat` (skipped for .cfg files) |
| Terraform | `terraform` for formatting, `tflint` for the tflint filetype |

## 3. Personal workstation

**For the Arch Linux machine running Hyprland.** Kitty can also be installed
on its own. The full desktop setup assumes
systemd, working graphics drivers and a Lua-capable Hyprland build (the
reference machine runs 0.57.2). The shortcut viewer and Settings app expect
`~/dotfiles`. The entry point is [hyprland.lua](.config/hypr/hyprland.lua).
Skip `.archive_config/` and the older checklist in
[manual/setup-arch-rice.sh](manual/setup-arch-rice.sh).

### Kitty terminal

Install Kitty and the configured font on the computer where you open terminal
windows. For SSH, the server can use just the core setup in section 1.

```sh
sudo pacman -S --needed kitty ttf-jetbrains-mono-nerd
kitty --version
fc-match "JetBrainsMono Nerd Font"
```

The font check should return JetBrainsMono Nerd Font. Choose one way to link
[kitty.conf](.config/kitty/kitty.conf) and its color palette.

- **Full Hyprland setup** — Continue to Desktop packages. The Stow step below
  links both Kitty and the shared theme.
- **Kitty on another desktop** — After the CLI setup, use the section 1 helper
  to run `link_dotfiles .config/kitty .config/theme/active/kitty.conf`.
  You can skip the rest of section 3.

After linking, launch `kitty` from your desktop or press **Super+T** in
Hyprland. Kitty uses your login shell. To start Zsh by default, follow
[Zsh and Git](#zsh-and-git) and sign in again.

- **Appearance** — Expect JetBrainsMono Nerd Font at 11.5 pt, a beam cursor
  and a top tab bar. Colors come from `~/.config/theme/active/kitty.conf`.
  If colors are missing, check that `test -r ~/.config/theme/active/kitty.conf`
  succeeds. The bundled `current-theme.conf` is unused.
- **Local overrides** — The last include loads `~/.config/kitty-work/kitty.conf`.
  If Kitty reports a missing file, create an empty override with
  `mkdir -p ~/.config/kitty-work && touch ~/.config/kitty-work/kitty.conf`.
  Put machine-specific settings there to keep the shared config unchanged.

### Desktop packages

Install the core packages from section 1 and the shell utilities from
section 2 first. The audio setup assumes PipeWire with WirePlumber.
Review any prompts to replace an existing audio stack.

```sh
sudo pacman -S --needed stow yazi
# Optional Yazi previews and archive support
sudo pacman -S --needed ffmpeg 7zip jq poppler resvg

# Compositor, lock screen, wallpaper, night light, authentication and portals
sudo pacman -S --needed hyprland xorg-xwayland hyprpaper hypridle hyprlock \
  hyprsunset hyprpolkitagent xdg-utils xdg-desktop-portal \
  xdg-desktop-portal-hyprland xdg-desktop-portal-gtk

# Bar, launcher, notifications, media keys, screenshots and clipboard
sudo pacman -S --needed waybar wofi swaync swayosd libnotify \
  brightnessctl playerctl grim slurp satty hyprpicker wl-clipboard cliphist

# Settings, Control Center, shortcut viewer and workspace overlays
sudo pacman -S --needed python python-gobject python-cairo gtk3 gtk-layer-shell \
  gsettings-desktop-schemas dconf procps-ng

# Network, Bluetooth, removable drives, sound and screen sharing
sudo pacman -S --needed networkmanager nm-connection-editor bluez bluez-utils \
  blueman udiskie udisks2 pipewire pipewire-audio pipewire-alsa pipewire-pulse \
  wireplumber pavucontrol gst-plugin-pipewire

# Fonts, icons, GTK/Qt styling and wallpaper colors
sudo pacman -S --needed ttf-0xproto-nerd \
  ttf-hack-nerd ttf-nerd-fonts-symbols noto-fonts noto-fonts-emoji \
  papirus-icon-theme adw-gtk-theme qt5ct qt6ct qt5-wayland qt6-wayland imagemagick

# English/Korean input and applications bound to Super+E and Super+B
sudo pacman -S --needed fcitx5 fcitx5-gtk fcitx5-qt fcitx5-configtool \
  fcitx5-hangul noto-fonts-cjk dolphin obsidian
```

Stow links [Yazi’s config](.config/yazi/yazi.toml) with the desktop files.
Use **Super+Y** to open Yazi in Kitty, or run `y` in Zsh to change the shell’s
working directory to the folder you exit from.

### AUR packages

Use an existing AUR helper or build `yay` as your normal user. Review the
PKGBUILD and any install scripts before building.

```sh
# Only if yay is missing
git clone https://aur.archlinux.org/yay.git ~/yay
cd ~/yay
less PKGBUILD
makepkg -si
cd ~/dotfiles
```

```sh
# Power menu, configured cursor and Catppuccin GTK themes
yay -S --needed wlogout bibata-cursor-theme \
  catppuccin-gtk-theme-mocha catppuccin-gtk-theme-latte

# Optional Chrome shortcut, wallpaper GUI and dynamic color extraction
yay -S --needed google-chrome waypaper matugen-bin
```

Super+A runs `google-chrome-stable`. Change
[`bindings.lua`](.config/hypr/bindings.lua) if you use another browser.
The wallpaper picker falls back to Wofi. The theme script can use ImageMagick
without Matugen. For matching Everforest GTK windows, install themes named
`Everforest-Dark` and `Everforest-Light` or let the script select its GTK fallback.

### Back up settings and link the full workstation with Stow

Stow treats the repository as one package. The function below keeps the personal
`.gitconfig`, macOS exports, TLP file and install notes out of your home directory.
Creating the parent directories first keeps Stow from linking all of
`~/.config` or `~/.local` into Git.

```sh
mkdir -p ~/.config/systemd/user ~/.local/share/applications ~/Pictures/wallpapers
stow_dotfiles() {
  stow --dir="$HOME/dotfiles" --target="$HOME" \
    --ignore='(^|/)(INSTALL\.md|tlp\.conf|\.stow-local-ignore.*|\.gitconfig|karabiner|raycast\.rayconfig)$' \
    "$@" .
}
stow_dotfiles --simulate --verbose
```

Inspect the preview. Move conflicting files to a backup **outside** the
checkout. For example, if Stow reports an existing `~/.zshrc`, run
`mv -i ~/.zshrc ~/.zshrc.before-dotfiles`. Repeat for each conflict and
rerun the preview. Keep the entire `~/.config/theme` directory available for
Stow to link as a unit so that switching the `active` symlink works.

Before applying a theme, also back up these files under `~/.config` if present —
`kdeglobals`, `gtk-3.0/settings.ini`, `gtk-4.0/settings.ini`, `qt5ct/qt5ct.conf`
and `qt6ct/qt6ct.conf`. The switcher writes these files and updates
desktop preferences through GSettings, even when Stow reports no conflict.

```sh
stow_dotfiles --verbose
systemctl --user daemon-reload
test -r ~/.config/theme/active/colors.lua && ~/.config/theme/theme
Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
```

Expect a list of palettes and `config ok`. Keep the checkout in place.
Editing linked files changes the checkout. If you open a new shell, define
`stow_dotfiles` again before using it.

### Personal settings to check before login

- **Displays** — [monitors.lua](.config/hypr/monitors.lua) sets HDMI-A-1,
  DP-3 (2560×1440 at 144 Hz) and eDP-1 (scale 1.2). If unsure, comment out
  the three named rules and keep the final automatic rule. Check names with
  `hyprctl monitors all` after login. Match the laptop panel name in
  [lid-switch.sh](.config/hypr/scripts/lid-switch.sh) too.
- **Power** — [hypridle.conf](.config/hypr/hypridle.conf) locks after five
  minutes and suspends after fifteen. Closing the lid without an external
  monitor also suspends. Change `BAT0` in [Waybar](.config/waybar/config.jsonc)
  to match `ls /sys/class/power_supply` or remove the battery module.
- **Keyboard** — [input.lua](.config/hypr/input.lua) assumes a US layout.
  [hyprlock.conf](.config/hypr/hyprlock.conf) enables fingerprint auth.
  Set `fingerprint:enabled = false` if unused, or install `fprintd` and run
  `fprintd-enroll` on supported hardware.
- **Clipboard** — [autostart.lua](.config/hypr/autostart.lua) records text
  and images with Cliphist. Remove its `wl-paste` watcher line before login
  if you don't want clipboard history.

### Start desktop services and sign in

Enable only the services you use. If another network manager controls your
connections, plan the switch locally before enabling NetworkManager.

```sh
sudo systemctl enable --now NetworkManager.service
sudo systemctl enable --now bluetooth.service
sudo systemctl enable --now swayosd-libinput-backend.service
systemctl --user enable --now pipewire.socket pipewire-pulse.socket wireplumber.service
systemctl --user enable hyprpolkitagent.service
```

Log out completely. Choose **Hyprland** in your display manager or sign in on
a local TTY and run `start-hyprland`. Autostart imports the Wayland environment,
starts Hypridle, Hyprpaper and SwayOSD, and launches Waybar, Fcitx5, SwayNC,
the Control Center and other helpers. Avoid running a second notification
daemon. A config reload alone won't rerun startup.

Open Kitty with **Super+T** and run these checks inside Hyprland.

```sh
~/.config/theme/theme catppuccin
hyprctl configerrors
hyprctl monitors all
systemctl --user is-active hypridle hyprpaper swayosd-server hyprpolkitagent
wpctl status
```

The first theme switch regenerates the Qt paths for your home directory.
Use `theme --pick` in Zsh to change palettes. Included wallpapers work
immediately. Add personal images to `~/Pictures/wallpapers`.

If a user service is inactive, run the following inside Kitty. The Arch
Polkit agent can be installed outside PATH, so the autostart command may
skip it. If your session doesn't activate `graphical-session.target`, add
`hyprpolkitagent.service` alongside `hypridle.service` in the first command
of [autostart.lua](.config/hypr/autostart.lua).

```sh
systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP HYPRLAND_INSTANCE_SIGNATURE
systemctl --user start hypridle hyprpaper swayosd-server hyprpolkitagent
journalctl --user -b -u hypridle -u hyprpaper -u swayosd-server -u hyprpolkitagent
```

For Korean input, open `fcitx5-configtool`, add **Keyboard – English (US)**
and **Hangul** to the same group, and test the Waybar EN/KO button.
The repository supplies styling but no input-method profile.

| Test | Expected result |
| --- | --- |
| Super+Space / Super+F1 | App launcher / live shortcut list |
| Super+, / Super+Shift+N | Settings / Control Center |
| Super+N / Super+Escape | Notifications / power menu |
| Super+Y / Super+C | Yazi / clipboard history |
| Print | Region capture in Satty |
| Super+Ctrl+X | Lock screen |
| Super+Ctrl+R | Reload Hyprland |

Return to [tmux and TPM](#tmux-and-tpm) and [Neovim](#neovim) to finish
plugin setup if this is a new workstation.

### Kanata home-row modifiers and Caps Lock as Esc/Ctrl

Review [kanata.kbd](.config/kanata/kanata.kbd) first. Membership in `input`
allows reading input events, including keystrokes. Only grant it to a trusted
account. Reuse existing groups and check for existing uinput rules first.

```sh
yay -S --needed kanata
sudo pacman -S --needed which
getent group uinput || sudo groupadd --system uinput
sudo usermod -aG input,uinput "$USER"
sudo modprobe uinput
printf '%s\n' 'KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"' \
  | sudo tee /etc/udev/rules.d/99-kanata-uinput.rules
```

Reboot for group membership and the udev rule to take effect. Then run
`id` and `ls -l /dev/uinput` to verify access.

```sh
systemctl --user enable --now kanata.service
systemctl --user status kanata.service
```

Undo remapping with `systemctl --user disable --now kanata.service`.

### Other integrations

- **SDDM** — For a graphical login, install `sddm` and run
  `sudo systemctl enable sddm.service` if no other display manager is enabled.
  For Sugar Candy, run `yay -S --needed sddm-theme-sugar-candy-git`, verify
  `/usr/share/sddm/themes/Sugar-Candy` exists, then run
  `~/dotfiles/manual/sddm/install-sddm-theme.sh` as your user. It uses sudo
  to overwrite the theme override, wallpaper and `/etc/sddm.conf.d/10-rice.conf`.
  Rerun after changing themes.
- **Power** — The desktop works without a power policy daemon. Choose
  `power-profiles-daemon` or `tlp` if desired. For TLP, install `tlp`, review [tlp.conf](tlp.conf)
  for hardware-specific settings, back up `/etc/tlp.conf`, then run
  `sudo install -m644 ~/dotfiles/tlp.conf /etc/tlp.conf` and
  `sudo systemctl enable --now tlp.service`. Avoid running both managers.
- **Displays** — `kanshi` is optional and isn't autostarted. Adjust
  [its profiles](.config/kanshi/config) before running it to avoid conflicting
  with Hyprland's monitor rules.
- **Browser** — Open `~/.config/theme/startpage/index.html` as a local file
  and use its URL as your browser home page.
- **Other desktops** — The [KDE helper](manual/README.md) uses `kdotool`.
  On macOS, use Karabiner-Elements with `.config/karabiner/karabiner.json`
  and Raycast's import feature with `.config/raycast.rayconfig`. Review personal
  settings before importing. Neither is part of the Hyprland session.

## Update or unlink

Inspect `git -C ~/dotfiles status --short` before pulling. Theme changes and
plugin updates can modify tracked files. Save local changes first, then run
`git -C ~/dotfiles pull --ff-only`. Existing links pick up edits automatically.

**CLI-only install** — To remove the links created by the helper, run this
as your normal user. It checks the link target before removing each link.

```sh
for item in .zshrc .config/starship.toml .config/tmux .config/nvim \
  .config/theme/active/tmux.conf .config/theme/active/nvim.lua \
  .config/fastfetch .config/btop .config/kitty .config/theme/active/kitty.conf
do
  dest="$HOME/$item"
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$HOME/dotfiles/$item" ]; then
    unlink "$dest"
  fi
done
```

**Full workstation** — For new files, repeat the Stow preview and link steps.
To unlink, define `stow_dotfiles` from section 3 in a TTY after leaving
Hyprland. Disable any optional user services you enabled from this repo first.

```sh
stow_dotfiles --simulate --verbose --delete
stow_dotfiles --delete
systemctl --user daemon-reload
```

Restore your backups. Unlinking leaves installed software, the login shell,
system services, generated settings and desktop preferences in place.
