local c = dofile(os.getenv("HOME") .. "/.config/theme/active/colors.lua")
hl.config({
    general = {
        gaps_in = 1, gaps_out = 1, border_size = 2, layout = "dwindle",
        col = { active_border = "rgba(" .. c.accent .. "ee)", inactive_border = "rgba(" .. c.edge .. "aa)" },
    },
    decoration = {
        rounding = 10,
        shadow = { enabled = true, range = 4, render_power = 3, color = tonumber("ee" .. c.deep, 16) },
        blur = { enabled = true, size = 6, passes = 2, vibrancy = 0.1696 },
    },
    dwindle = { preserve_split = true },
    animations = { enabled = true },
})

hl.window_rule({
    name = "maximized-border",
    match = { fullscreen_state_internal = 1 },
    border_color = "rgb(ffb347)",
    border_size = 3,
})
