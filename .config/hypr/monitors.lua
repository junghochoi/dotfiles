hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "0x0", scale = "auto" })
-- Preserve the archived modes/scales and external-left/laptop-right layout.
hl.monitor({ output = "DP-3", mode = "2560x1440@144", position = "0x0", scale = 1 })
hl.monitor({ output = "eDP-1", mode = "preferred", position = "160x1080", scale = 1.2 })
-- Other connected displays use their preferred mode.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
