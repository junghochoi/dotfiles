# Personal Hyprland configuration

Entry point: hyprland.lua. The existing ~/.config/hypr symlink points here.
Super+F1 opens a searchable popup of essential live keybindings using keybindings.py and Wofi: window management, workspace management, moving windows between displays, then applications. Repeated directional and numbered bindings are grouped. Esc closes it; selecting a row does not execute the binding.
Migrated from ../../.archive_config/hypr; the archive is unchanged.

- monitors.lua: archived 1440p/144 Hz external display at scale 1, laptop at scale 1.2 on its right.
- input.lua: US layout, repeat 40/600, numlock, natural scrolling and terminal scroll overrides.
- appearance.lua: archived 1-pixel gaps and 2-pixel borders; independent colors and default-style decoration. The scratchpad (special:magic) gets 48-pixel outer gaps and a green 3-pixel border so it reads as an overlay.
- rules.lua suppresses maximize events and handles XWayland drag focus.
- bindings.lua: custom H/J/K/L navigation, Alt movement, Ctrl swaps, app launch/focus, and default utility bindings.
- environment.lua/autostart.lua: input-method environment and fcitx5 startup.

Super+T/A/B/G/N launches or focuses Kitty/Chrome/Obsidian/Gemini/Notion using native Lua and direct commands. Webapp class matching assumes Chrome's Default profile; check hyprctl clients if another profile is used.
Super+R launches installed Wofi. Super+Q/Return opens a new Kitty. Super+C closes a window.
Super+J focuses down; toggle split moved to Super+Shift+J to avoid conflict.
Alt+J/K moves the current workspace between monitors. Super+Shift+H/L moves only the focused window to the left/right monitor.
Super+Ctrl+R reloads configuration without depending on a terminal's session environment.
Super+Shift+X locks the screen.
Super+Escape toggles the wlogout power menu (also clickable from Waybar's right-side power icon).

Hypridle, Hyprlock, Hyprpaper, Hyprsunset and the desktop portal retain their own .conf formats.
The lock screen loads a blurred per-theme wallpaper from ~/.config/theme/active/wallpaper (falling back to $rice_deep), with 12-hour clock, date, battery status, fingerprint unlock, and theme colors on all monitors.
Hyprpaper loads ~/.config/theme/active/wallpaper with fit_mode = cover across all monitors (splash disabled) via the user systemd hyprpaper.service started from autostart.lua and restarted on theme switches.
Hypridle starts with Hyprland (autostart.lua): dims display and keyboard backlight at 150 seconds, locks with a 5-second grace period at 300 seconds, turns displays off at 330 seconds, and suspends at 900 seconds.
Waybar starts with Hyprland; its configuration and styling live in ~/.config/waybar.
The Control Center (~/.config/rice-apps/control-center.py) starts hidden with Hyprland and stays resident; the Waybar icon and Super+Shift+N only signal it to show or hide. Its top margin follows control-center-margin-top in ~/.config/swaync/config.json.
Wlogout uses ~/.config/wlogout/layout (five single-row actions: Lock, Logout, Suspend, Reboot, Shutdown, navigated with Arrow/Tab + Enter and Esc to close), a frosted blur layer rule for logout_dialog in rules.lua, themed SVGs/CSS via ~/.config/theme/active, and ~/.config/wlogout/toggle.sh for monitor-aware margins.
SwayOSD starts with Hyprland (top center, below Waybar) and handles volume, brightness, and media OSD popups with frosted blur in rules.lua and theme styling in ~/.config/swayosd; keys fall back to wpctl, brightnessctl, and playerctl if SwayOSD is not running.
No screensaver, theme imports, shader effects, or unavailable inherited defaults are started.
Brightness keys use SwayOSD (with brightnessctl fallback) and work alongside Hypridle's brightnessctl dimming. Hyprsunset is not installed or started.
The unavailable custom screen-share picker was omitted so the portal can use its default.

Check: Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
Reload: hyprctl -i 0 reload
Errors: hyprctl -i 0 configerrors
Input-method environment and autostart changes take full effect on the next desktop login.
