hl.window_rule({ name = "suppress-maximize", match = { class = ".*" }, suppress_event = "maximize" })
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
