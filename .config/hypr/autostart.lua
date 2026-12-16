hl.on("hyprland.start", function()
    hl.exec_cmd("pgrep -x fcitx5 >/dev/null || fcitx5 -d")
    hl.exec_cmd("pgrep -x waybar >/dev/null || waybar")
end)
-- Optional: enable once you want the idle policy in hypridle.conf.
-- hl.on("hyprland.start", function()
--     hl.exec_cmd("pgrep -x hypridle >/dev/null || hypridle")
-- end)
