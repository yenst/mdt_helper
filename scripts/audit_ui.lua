-- Optional UI exercise for audit_routes.py. Only the dungeon model and
-- enemy positions come from the supplied MDT installation. Rendering uses
-- our observable test frames and a stand-in for the client's map artwork.
return function(locale)
    local S = dofile("tests/ui_mock.lua")(locale)
    local checkRouteMap = dofile("tests/check_route_map.lua")
    local H = S.H
    for line in io.lines("MDTHelper/MDTHelper.toc") do
        local module = line:match("^(%w+)%.lua")
        if module then S:load(module) end
    end
    S:fire("ADDON_LOADED", "MDTHelper")
    S:fire("PLAYER_LOGIN")
    H.activeDungeon = true
    S.tile = { GetTexture = function() return "fixture" end }
    local floors, states, samples, positions, fitted, overviews = 0, 0, 0, 0, 0, 0
    local fitButton = S:find("glyph", "fit")
    local function Finite(n)
        assert(type(n) == "number" and n == n and math.abs(n) < math.huge, "Invalid map coordinate")
    end
    function DrawLine(_, _, x1, y1, x2, y2, thickness)
        Finite(x1)
        Finite(y1)
        Finite(x2)
        Finite(y2)
        Finite(thickness)
        assert(thickness > 0 and (x1 ~= x2 or y1 ~= y2), "Degenerate map line")
        S.lines = S.lines + 1
    end

    local function CheckBlips(floor)
        for _, frame in ipairs(S.objects) do
            if frame.mobName and frame.parent == MDTHelperMapPanel and frame:IsVisible() then
                Finite(frame.point[4])
                Finite(frame.point[5])
                Finite(frame.width)
                assert(frame.sublevel == floor and frame.width > 0, "Invalid map marker")
                samples = samples + 1
            end
        end
    end

    local function Walk(layout, floor, sum, needed)
        H.db.mapOnly = layout == "map"
        H.db.minimized = layout == "minimized" or layout == "both"
        H.db.compactMode = layout == "compact" or layout == "both"
        H.db.mapFullRoute = layout == "compact" or layout == "map"
        H.currentPullIdx, H.totalForcesGained = 1, 0
        for _, pull in ipairs(H.pulls) do pull.completed = false end
        H:_DoUpdateUI()
        for i, pull in ipairs(H.pulls) do
            assert(H.currentPullIdx == i and MDTHelperGuide:IsShown() == (not H.db.mapOnly))
            assert(MDTHelperMapPopout:IsShown() and MDTHelperMapPanel:GetScale() > 0)
            Finite(MDTHelperGuide:GetHeight())
            Finite(MDTHelperMapPanel:GetScale())
            if i == 1 or i == #H.pulls then CheckBlips(floor) end
            if H.db.mapFullRoute then
                local view, count = checkRouteMap(S, floor)
                positions = positions + count
                fitted = fitted + view.fitted
                if i == 1 then
                    fitButton.scripts.OnClick(fitButton, "RightButton")
                    local all = checkRouteMap(S, floor, true)
                    assert(all.fitted == count)
                    overviews = overviews + 1
                    fitButton.scripts.OnClick(fitButton, "LeftButton")
                    local restored = checkRouteMap(S, floor)
                    assert(view.left == restored.left and view.top == restored.top and view.scale == restored.scale)
                end
            end
            local draws = S.lines
            H:_DoUpdateUI()
            assert(draws == S.lines, "Unchanged route redrew its outlines")
            states = states + 1
            H.totalForcesGained = H.totalForcesGained + pull.totalForces
            H:AdvancePull()
        end
        assert(H.totalForcesGained == sum and H.totalForcesRequired == needed)
    end

    function S:exercise(floor, sum, needed)
        floors = floors + 1
        for _, size in ipairs({ {150, 150}, {240, 360}, {300, 300}, {800, 240} }) do
            MDTHelperMapPopout:SetSize(unpack(size))
            MDTHelperMapScrollFrame:SetSize(size[1], size[2] - 26)
            H.db.frameHeight = size[2] == 150 and 40 or nil
            for _, layout in ipairs({ "expanded", "minimized", "compact", "both", "map" }) do
                Walk(layout, floor, sum, needed)
            end
        end
        H.db.mapOnly, H.db.minimized, H.db.compactMode, H.db.mapFullRoute = false, false, false, false
        H.currentPullIdx, H.totalForcesGained = 1, 0
    end

    function S:report()
        assert(samples > 0 and S.lines > 0 and overviews > 0, "Expected markers, outlines and route fits")
        print(("%s: %d floors, %d pull/layout states, %d marker samples and %d map lines checked")
            :format(locale, floors, states, samples, S.lines))
        print(("%d planned marker positions checked, %d focused markers in bounds, %d whole-route fits checked")
            :format(positions, fitted, overviews))
    end
    return S
end
