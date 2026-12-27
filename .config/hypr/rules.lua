hl.window_rule({
    name = "suppress-maximize",
    match = { class = ".*" },
    suppress_event = "maximize",
})
hl.window_rule({
    name = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

hl.window_rule({
    name = "float-pavucontrol",
    match = { class = "^(org\\.pulseaudio\\.pavucontrol|pavucontrol)$" },
    float = true,
    center = true,
    size = "860 560",
})
hl.window_rule({
    name = "float-blueman",
    match = { class = "^blueman-manager$" },
    float = true,
    center = true,
    size = "760 520",
})
hl.window_rule({
    name = "float-nm-editor",
    match = { class = "^nm-connection-editor$" },
    float = true,
    center = true,
    size = "760 520",
})
hl.window_rule({
    name = "float-waypaper",
    match = { class = "^waypaper$" },
    float = true,
    center = true,
    size = "960 640",
})
hl.window_rule({
    name = "float-satty",
    match = { class = "^com\\.gabm\\.satty$" },
    float = true,
    center = true,
})
hl.window_rule({
    name = "float-portal-dialogs",
    match = { class = "^(xdg-desktop-portal-gtk|org\\.gnome\\.Calculator|polkit-gnome-authentication-agent-1)$" },
    float = true,
    center = true,
})
hl.window_rule({
    name = "float-rice-dashboard",
    match = { class = "^rice-float$" },
    float = true,
    center = true,
    size = "1120 720",
})
hl.window_rule({
    name = "float-rice-settings",
    match = { class = "^(rice-settings|settings\\.py)$" },
    float = true,
    center = true,
    size = "940 620",
})
hl.window_rule({
    name = "float-rice-control-center",
    match = { class = "^(rice-control-center|control-center\\.py)$" },
    float = true,
    size = "360 520",
})
hl.window_rule({
    name = "pip-floating",
    match = { title = "^Picture-in-Picture$" },
    float = true,
    pin = true,
})

hl.layer_rule({
    name = "waybar-frosted",
    match = { namespace = "^waybar$" },
    blur = true,
    ignore_alpha = 0.2,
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
hl.layer_rule({
    name = "swaync-control-center-frosted",
    match = { namespace = "^swaync-control-center$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
hl.layer_rule({
    name = "swaync-notification-frosted",
    match = { namespace = "^swaync-notification-window$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
hl.layer_rule({
    name = "rice-control-center-frosted",
    match = { namespace = "^rice-control-center$" },
    blur = true,
    ignore_alpha = 0.2,
    animation = "fade",
})
hl.layer_rule({
    name = "slurp-no-anim",
    match = { namespace = "^selection$" },
    no_anim = true,
})

hl.window_rule({
    name = "keyboard-shortcuts",
    match = { title = "^Hyprland Shortcuts$" },
    float = true,
    center = true,
})

-- The cue owns its fade and should appear at full strength immediately.
hl.layer_rule({
    name = "workspace-cue",
    match = { namespace = "^workspace-cue$" },
    no_anim = true,
})
