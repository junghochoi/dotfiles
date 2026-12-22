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
-- bind("SUPER + G", launch_or_focus("^chrome-gemini.google.com__-Default$", "google-chrome-stable --app=https://gemini.google.com"), "Gemini")
-- bind("SUPER + N", launch_or_focus("^chrome-www[.]notion[.]so__junghochoi_Home-Page-2-0-18af38c876e7806eae3ee51d732df329-Default$", "google-chrome-stable --app=https://www.notion.so/junghochoi/Home-Page-2-0-18af38c876e7806eae3ee51d732df329"), "Notion")
--
-- Keep familiar default shortcuts alongside the archived custom bindings.
-- bind("SUPER + Q", hl.dsp.exec_cmd("kitty"), "New terminal")
-- bind("SUPER + Return", hl.dsp.exec_cmd("kitty"), "New terminal")
bind("SUPER + W", hl.dsp.window.close(), "Close window")
bind("SUPER + E", hl.dsp.exec_cmd("dolphin"), "File manager")
bind("SUPER + SPACE", hl.dsp.exec_cmd("pkill -x wofi || wofi --show drun"), "Application launcher")
bind("SUPER + N", hl.dsp.exec_cmd("swaync-client -t"), "Toggle notification center")
bind("SUPER + F1", hl.dsp.exec_cmd("python3 ~/dotfiles/.config/hypr/keybindings.py"), "Show keyboard shortcuts")
bind("SUPER + V", hl.dsp.window.float({ action = "toggle" }), "Toggle floating")
bind("SUPER + P", hl.dsp.window.pseudo(), "Toggle pseudotiling")
bind("SUPER + ALT + R", hl.dsp.layout("togglesplit"), "Toggle split")
bind("SUPER + ALT + E", require("equalize"), "Equalize tiles")
bind("SUPER + M", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }), "Toggle maximize")
bind("SUPER + CTRL + R", hl.dsp.reload_config(), "Reload configuration")
bind("SUPER + SHIFT + X", hl.dsp.exec_cmd("pidof hyprlock || hyprlock"), "Lock screen")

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
for i = 1, 10 do
    local key = i % 10
    bind("SUPER + " .. key, hl.dsp.focus({ workspace = i }), "Workspace " .. i)
    bind("SUPER + CTRL + " .. key, hl.dsp.window.move({ workspace = i }), "Window to workspace " .. i)
end
bind("SUPER + S", hl.dsp.workspace.toggle_special("magic"), "Toggle scratchpad")
bind("SUPER + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }), "Window to scratchpad")
bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "e+1" }), "Next workspace")
bind("SUPER + mouse_up", hl.dsp.focus({ workspace = "e-1" }), "Previous workspace")
hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true })

for key, command in pairs({
    XF86AudioRaiseVolume = "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+",
    XF86AudioLowerVolume = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
    XF86AudioMute = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
    XF86AudioMicMute = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle",
}) do
    hl.bind(key, hl.dsp.exec_cmd(command), { locked = true, repeating = true })
end
for key, command in pairs({
    XF86AudioNext = "playerctl next", XF86AudioPrev = "playerctl previous",
    XF86AudioPlay = "playerctl play-pause", XF86AudioPause = "playerctl play-pause",
}) do
    hl.bind(key, hl.dsp.exec_cmd(command), { locked = true })
end
-- Brightness keys require brightnessctl; keep them guarded until it is installed.
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("command -v brightnessctl >/dev/null && brightnessctl -e4 -n2 set 5%+"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("command -v brightnessctl >/dev/null && brightnessctl -e4 -n2 set 5%-"), { locked = true, repeating = true })
