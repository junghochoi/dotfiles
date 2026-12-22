-- Waybar shows {name}. Keep workspace IDs stable and leave custom names alone.
local function update_counts()
    for _, ws in ipairs(hl.get_workspaces()) do
        local number = tostring(ws.id)
        if not ws.special and (ws.name == number or ws.name:match("^(%d+) %+%d+$") == number) then
            local name = number
            local maximized = ws.fullscreen_window
            if ws.visible and maximized and maximized.fullscreen == 1 then
                local count = 0
                for _, win in ipairs(ws:get_windows()) do
                    if win.mapped and not win.hidden and not win.pinned and
                        win.stable_id ~= maximized.stable_id and not win.allowed_over_fullscreen then
                        count = count + 1
                    end
                end
                if count > 0 then name = number .. " +" .. count end
            end
            if name ~= ws.name then
                hl.dispatch(hl.dsp.workspace.rename({ workspace = ws.id, name = name }))
            end
        end
    end
end

-- Let Hyprland finish the layout change before reading the window list.
local pending
local function schedule_update()
    if pending then return end
    pending = hl.timer(function()
        pending = nil
        update_counts()
    end, { timeout = 50, type = "oneshot" })
end

for _, event in ipairs({
    "workspace.active", "workspace.move_to_monitor",
    "window.fullscreen", "window.open", "window.close", "window.move_to_workspace",
    "window.pin", "window.active",
}) do
    hl.on(event, schedule_update)
end
