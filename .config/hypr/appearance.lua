-- Archived gap/border preferences, with standalone colors and decoration.
hl.config({
    general = {
        gaps_in = 1, gaps_out = 1, border_size = 2, layout = "dwindle",
        col = { active_border = "rgba(33ccffee)", inactive_border = "rgba(595959aa)" },
    },
    decoration = {
        rounding = 10,
        shadow = { enabled = true, range = 4, render_power = 3, color = 0xee1a1a1a },
        blur = { enabled = true, size = 3, passes = 1 },
    },
    dwindle = { preserve_split = true },
    animations = { enabled = true },
})
