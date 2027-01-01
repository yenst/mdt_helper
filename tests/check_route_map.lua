-- Project the actual scroll-child anchors into screen coordinates. Full Route
-- keeps the entire floor marked even when only the current area is in view.
return function(S, floor, fitAll)
    local H, panel, scroll = S.H, MDTHelperMapPanel, MDTHelperMapScrollFrame
    local w, h = scroll:GetSize()
    local z = panel:GetScale()
    local view = { width=w, height=h, labels={}, markers={}, fitted=0 }
    local function key(p) return p.enemyIdx .. ":" .. p.cloneIdx end
    local function project(f)
        local tile = f.point[2]
        local x = (tile.point[4] - scroll:GetHorizontalScroll()) * z
        local y = (-tile.point[5] - scroll:GetVerticalScroll()) * z
        -- All markers share the first 215-unit tile's origin, including
        -- when the visible artwork is the custom fifteen-column grid.
        view.scale, view.left, view.top = tile.width * z / 215, x, y
        local scale = z * f:GetScale()
        return { x=x + f.point[4] * scale, y=y - f.point[5] * scale, frame=f, scale=scale }
    end
    for _, f in ipairs(S.objects) do
        if f.ring and f.enemyIdx and f:IsVisible() then
            assert(f.sublevel == floor and f.parent == panel, "A marker is on a different floor or map")
            assert(not view.markers[key(f)], "Duplicate map marker")
            view.markers[key(f)] = project(f)
        elseif f.parent == panel and type(f.text) == "table" and f:IsVisible() then
            local index = tonumber(f.text.text)
            assert(index and not view.labels[index], "Invalid or duplicate pull label")
            local label = project(f)
            label.size = f.text.font[2] * label.scale
            assert(label.size >= 11.99 and label.size <= 20.01, "Unbounded pull label size")
            view.labels[index] = label
        end
    end
    local function inside(p, radius)
        local margin = math.min(p.x, p.y, w - p.x, h - p.y)
        assert(margin >= radius - 0.01, ("Marker at %.1f,%.1f clipped in %.1f x %.1f"):format(p.x, p.y, w, h))
    end
    local current = H.currentPullIdx
    local all = fitAll or not view.labels[current]
    local positions = 0
    for i, pull in ipairs(H.pulls) do
        local count, x, y = 0, 0, 0
        for _, cp in ipairs(pull.clonePositions) do
            if cp.sublevel == floor then
                local marker = assert(view.markers[key(cp)], "Missing planned marker")
                assert(not marker.frame.offRoute)
                assert(math.abs(marker.x - view.left - cp.x * view.scale) < 0.01)
                assert(math.abs(marker.y - view.top + cp.y * view.scale) < 0.01)
                if i == current or all then
                    local radius = cp.isBoss and 16 or 9
                    inside(marker, radius)
                    assert(marker.x + radius <= w - 88 or marker.y + radius <= h - 26, "Marker behind zoom controls")
                    view.fitted = view.fitted + 1
                end
                x, y, count = x + marker.x, y + marker.y, count + 1
                positions = positions + 1
            end
        end
        local label = view.labels[i]
        if count > 0 then
            assert(label and math.abs(label.x - x / count) < 0.01 and math.abs(label.y - y / count) < 0.01,
                "Pull label drifted away from its markers")
            if i == current or all then inside(label, 9) end
        else
            assert(not label, "Label for an empty or off-floor pull")
        end
    end
    return view, positions
end
