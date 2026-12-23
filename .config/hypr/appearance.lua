local c = dofile(os.getenv("HOME") .. "/.config/theme/active/colors.lua")

hl.config({
    general = {
        gaps_in = 2,
        gaps_out = 4,
        border_size = 2,
        layout = "dwindle",
        resize_on_border = true,
        col = {
            active_border = {
                colors = { "rgba(" .. c.accent .. "ee)", "rgba(" .. c.accent2 .. "ee)" },
                angle = 45,
            },
            inactive_border = "rgba(" .. c.edge .. "88)",
        },
    },
    decoration = {
        rounding = 12,
        rounding_power = 2.5,
        active_opacity = 1.0,
        inactive_opacity = 0.94,
        dim_inactive = true,
        dim_strength = 0.08,
        shadow = {
            enabled = true,
            range = 18,
            render_power = 3,
            color = tonumber("99" .. c.deep, 16),
            color_inactive = tonumber("55" .. c.deep, 16),
        },
        blur = {
            enabled = true,
            size = 7,
            passes = 3,
            vibrancy = 0.25,
            noise = 0.015,
            contrast = 0.95,
            new_optimizations = true,
            xray = false,
            popups = true,
        },
    },
    dwindle = {
        preserve_split = true,
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
        animate_manual_resizes = true,
        animate_mouse_windowdragging = true,
    },
    animations = { enabled = true },
})

hl.curve("overshot", { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.05 } } })
hl.curve("smoothOut", { type = "bezier", points = { { 0.36, 0 }, { 0.66, -0.56 } } })
hl.curve("smoothIn", { type = "bezier", points = { { 0.25, 1 }, { 0.5, 1 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })
hl.curve("easy", { type = "spring", mass = 1, stiffness = 260, damping = 24 })

hl.animation({ leaf = "global", enabled = true, speed = 4, bezier = "smoothIn" })
hl.animation({ leaf = "border", enabled = true, speed = 4.0, bezier = "smoothIn" })
hl.animation({ leaf = "windows", enabled = true, speed = 3.5, spring = "easy" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 3.2, spring = "easy", style = "popin 84%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.8, bezier = "quick", style = "popin 84%" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3.2, spring = "easy" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 1.8, bezier = "quick" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.4, bezier = "quick" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 1.2, bezier = "quick", style = "fade" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 1.0, bezier = "quick", style = "fade" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 1.2, bezier = "quick" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1.0, bezier = "quick" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.8, bezier = "overshot", style = "slidefade 20%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 2.6, bezier = "smoothIn", style = "slidefadevert -30%" })

hl.workspace_rule({
    workspace = "special:magic",
    gaps_out = 48,
    gaps_in = 6,
})
hl.window_rule({
    name = "scratchpad-border",
    match = { workspace = "special:magic" },
    border_color = "rgb(" .. c.green .. ")",
    border_size = 3,
})

hl.window_rule({
    name = "maximized-border",
    match = { fullscreen_state_internal = 1 },
    border_color = "rgb(" .. c.yellow .. ")",
    border_size = 3,
})
