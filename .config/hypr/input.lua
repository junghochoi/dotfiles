hl.config({
    input = {
        kb_layout = "us",
        repeat_rate = 40,
        repeat_delay = 600,
        numlock_by_default = true,
        follow_mouse = 1,
        touchpad = { natural_scroll = true, scroll_factor = 0.2 },
    },
})
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.window_rule({ name = "terminal-scroll", match = { class = "(Alacritty|kitty)" }, scroll_touchpad = 1.5 })
hl.window_rule({ name = "ghostty-scroll", match = { class = "com.mitchellh.ghostty" }, scroll_touchpad = 0.2 })
