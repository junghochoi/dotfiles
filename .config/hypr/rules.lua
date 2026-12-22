hl.window_rule({
    name = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})
hl.layer_rule({
    name = "wofi-frosted",
    match = { namespace = "^wofi$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
hl.layer_rule({
    name = "swayosd-frosted",
    match = { namespace = "^swayosd$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
hl.layer_rule({
    name = "wlogout-frosted",
    match = { namespace = "^logout_dialog$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
