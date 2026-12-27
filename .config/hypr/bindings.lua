local function bind(key, action, description)
    hl.bind(key, action, { description = description })
end

-- Native launch-or-focus behavior; no external helper scripts.
local function launch_or_focus(class, command)
    return function()
        local windows = hl.get_windows({ class = class, mapped = true })
        if #windows > 0 then
            hl.dispatch(hl.dsp.focus({ window = windows[1] }))
        else
            hl.exec_cmd(command)
        end
    end
end

bind("SUPER + T", launch_or_focus("kitty", "kitty"), "Kitty")
bind("SUPER + A", launch_or_focus("google-chrome", "google-chrome-stable"), "Chrome")
bind("SUPER + B", launch_or_focus("md.obsidian.Obsidian", "obsidian -disable-gpu --enable-wayland-ime"), "Obsidian")

bind("SUPER + W", hl.dsp.window.close(), "Close window")
bind("SUPER + E", hl.dsp.exec_cmd("dolphin"), "File manager")
bind("SUPER + Y", hl.dsp.exec_cmd("kitty --class rice-float -e yazi"), "Yazi file manager")
bind("SUPER + SPACE", hl.dsp.exec_cmd("pkill -x wofi || wofi --show drun"), "Application launcher")
bind("SUPER + N", hl.dsp.exec_cmd("swaync-client -t -sw"), "Toggle notifications")
bind("SUPER + SHIFT + N", hl.dsp.exec_cmd("$HOME/.config/rice-apps/control-center.sh"), "Toggle Control Center")
bind("SUPER + COMMA", hl.dsp.exec_cmd("$HOME/.config/rice-apps/settings.py"), "System Settings")
bind("SUPER + F1", hl.dsp.exec_cmd("python3 ~/dotfiles/.config/hypr/keybindings.py"), "Toggle keyboard shortcuts")
bind("SUPER + V", hl.dsp.window.float({ action = "toggle" }), "Toggle floating")
bind("SUPER + P", hl.dsp.window.pseudo(), "Toggle pseudotiling")
bind("SUPER + ALT + R", hl.dsp.layout("togglesplit"), "Toggle split")
bind("SUPER + ALT + E", require("equalize"), "Equalize tiles")
bind("SUPER + M", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }), "Toggle maximize")
bind("SUPER + CTRL + R", hl.dsp.reload_config(), "Reload configuration")
bind("SUPER + CTRL + X", hl.dsp.exec_cmd("pidof hyprlock || hyprlock"), "Lock screen")
bind("SUPER + ESCAPE", hl.dsp.exec_cmd("$HOME/.config/wlogout/toggle.sh"), "Power menu")

-- Rice utilities: screenshots, clipboard, color picker, themes, wallpaper, night light
bind("Print", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh region"), "Screenshot region")
bind("SUPER + SHIFT + P", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh region"), "Screenshot region")
bind("SHIFT + Print", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh screen"), "Screenshot screen")
bind("CTRL + Print", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/screenshot.sh window"), "Screenshot window")
bind("SUPER + C", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/clipboard.sh pick"), "Clipboard history")
bind("SUPER + SHIFT + C", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/clipboard.sh clear"), "Clear clipboard history")
bind("SUPER + SHIFT + K", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/colorpicker.sh"), "Color picker")
bind("SUPER + SHIFT + T", hl.dsp.exec_cmd("$HOME/.config/theme/theme --pick"), "Theme picker")
bind("SUPER + ALT + T", hl.dsp.exec_cmd("$HOME/.config/theme/theme --toggle"), "Toggle light/dark theme")
bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/wallpaper.sh"), "Wallpaper picker")
bind("SUPER + ALT + N", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/nightlight.sh toggle"), "Toggle night light")

for key, direction in pairs({ H = "left", J = "down", K = "up", L = "right" }) do
    bind("SUPER + " .. key, hl.dsp.focus({ direction = direction }), "Focus " .. direction)
    bind("SUPER + SHIFT + " .. key, hl.dsp.window.move({ direction = direction }), "Move window " .. direction)
    bind("SUPER + ALT + " .. key, hl.dsp.window.swap({ direction = direction }), "Swap window " .. direction)
end
for _, direction in ipairs({ "left", "right", "up", "down" }) do
    bind("SUPER + " .. direction, hl.dsp.focus({ direction = direction }), "Focus " .. direction)
end
bind("ALT + J", hl.dsp.workspace.move({ monitor = "-1" }), "Workspace to previous monitor")
bind("ALT + K", hl.dsp.workspace.move({ monitor = "+1" }), "Workspace to next monitor")
bind("SUPER + CTRL + H", hl.dsp.window.move({ monitor = "left" }), "Window to left monitor")
bind("SUPER + CTRL + L", hl.dsp.window.move({ monitor = "right" }), "Window to right monitor")
-- Already-visible workspaces can change monitor focus without a workspace event.
local function focus_workspace(target)
    return function()
        hl.dispatch(hl.dsp.focus({ workspace = target }))
        hl.dispatch(hl.dsp.event("workspace-cue"))
    end
end

for i = 1, 10 do
    local key = i % 10
    bind("SUPER + " .. key, focus_workspace(i), "Workspace " .. i)
    bind("SUPER + CTRL + " .. key, hl.dsp.window.move({ workspace = i }), "Window to workspace " .. i)
end
bind("SUPER + S", hl.dsp.workspace.toggle_special("magic"), "Toggle scratchpad")
bind("SUPER + CTRL + S", hl.dsp.window.move({ workspace = "special:magic" }), "Window to scratchpad")
bind("SUPER + mouse_down", focus_workspace("e+1"), "Next workspace")
bind("SUPER + mouse_up", focus_workspace("e-1"), "Previous workspace")
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Smart laptop lid behavior: clamshell mode when docked, lock & suspend when undocked
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/lid-switch.sh close"), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd("$HOME/.config/hypr/scripts/lid-switch.sh open"), { locked = true })

local function osd_or(osd_args, fallback)
    return "(command -v swayosd-client >/dev/null && pgrep -x swayosd-server >/dev/null && swayosd-client "
        .. osd_args
        .. ") || ("
        .. fallback
        .. ")"
end

for key, command in pairs({
    XF86AudioRaiseVolume = osd_or("--output-volume raise --max-volume 100", "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"),
    XF86AudioLowerVolume = osd_or("--output-volume lower", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),
    XF86MonBrightnessUp = osd_or("--brightness raise", "command -v brightnessctl >/dev/null && brightnessctl -e4 -n2 set 5%+"),
    XF86MonBrightnessDown = osd_or("--brightness lower", "command -v brightnessctl >/dev/null && brightnessctl -e4 -n2 set 5%-"),
}) do
    hl.bind(key, hl.dsp.exec_cmd(command), { locked = true, repeating = true })
end
for key, command in pairs({
    XF86AudioMute = osd_or("--output-volume mute-toggle", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
    XF86AudioMicMute = osd_or("--input-volume mute-toggle", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),
    XF86AudioNext = osd_or("--playerctl next", "playerctl next"),
    XF86AudioPrev = osd_or("--playerctl prev", "playerctl previous"),
    XF86AudioPlay = osd_or("--playerctl play-pause", "playerctl play-pause"),
    XF86AudioPause = osd_or("--playerctl play-pause", "playerctl play-pause"),
}) do
    hl.bind(key, hl.dsp.exec_cmd(command), { locked = true })
end
