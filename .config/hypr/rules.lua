hl.window_rule({ name = "kitty-workspace", match = { class = "kitty" }, workspace = "1" })
hl.window_rule({ name = "chrome-workspace", match = { class = "google-chrome" }, workspace = "2" })
hl.window_rule({ name = "obsidian-workspace", match = { class = ".*obsidian.*" }, workspace = "3" })
hl.window_rule({
    name = "notion-workspace",
    match = { class = [[chrome-www\.notion\.so__junghochoi_Home-Page-2-0-18af38c876e7806eae3ee51d732df329-Default]] },
    workspace = "3",
})
hl.window_rule({ name = "suppress-maximize", match = { class = ".*" }, suppress_event = "maximize" })
hl.window_rule({
    name = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})
