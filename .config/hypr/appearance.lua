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

hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })
hl.animation({ leaf = "layersIn", enabled = true, speed = 1.2, bezier = "quick", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.0, bezier = "quick", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.2, bezier = "quick" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.0, bezier = "quick" })

hl.window_rule({
    name = "maximized-border",
    match = { fullscreen_state_internal = 1 },
    border_color = "rgb(ffb347)",
    border_size = 3,
})
