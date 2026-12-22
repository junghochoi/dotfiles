-- Dwindle applies splitratio to the focused tile's immediate parent.
return function()
    local active = hl.get_active_window()
    if not active or active.floating or not active.workspace or active.workspace.has_fullscreen then return end

    local tiles = {}
    for _, win in ipairs(active.workspace:get_windows()) do
        if win.mapped and not win.hidden and not win.floating then
            tiles[#tiles + 1] = win
        end
    end
    if #tiles < 2 then return end

    if #tiles == 3 then
        local function position(win, axis)
            local at = win.at
            return at[axis] or at[axis == "x" and 1 or 2]
        end
        local function aligned(axis)
            return position(tiles[1], axis) == position(tiles[2], axis)
                and position(tiles[2], axis) == position(tiles[3], axis)
        end
        local axis = aligned("y") and "x" or aligned("x") and "y"
        if axis then
            table.sort(tiles, function(a, b) return position(a, axis) < position(b, axis) end)
            -- One end controls the root split. The middle always controls the
            -- nested pair, so setting it last works for either tree direction.
            for _, step in ipairs({ {1, 2/3}, {3, 4/3}, {2, 1} }) do
                hl.dispatch(hl.dsp.focus({ window = tiles[step[1]] }))
                hl.dispatch(hl.dsp.layout("splitratio " .. step[2] .. " exact"))
            end
            hl.dispatch(hl.dsp.focus({ window = active }))
            return
        end
    end
    hl.dispatch(hl.dsp.layout("splitratio 1 exact"))
end
