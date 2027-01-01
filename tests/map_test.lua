-- Lua layout and interaction checks. WoW paints the textures and fonts.
local mock = dofile("tests/ui_mock.lua")
local function setup(width, height)
    local S = mock()
    S:load("Locales", "Core", "Widgets", "RouteGuide", "MapPopout")
    local H = S.H
    H.activeDungeon, H.dungeonIdx, H.totalForcesRequired = true, 1, 150
    _G.MDT = {
        dungeonMaps = { { [0]="Fixture", "Upper", "Lower" } },
        dungeonSubLevels = { { "First floor", "Second floor" } },
    }
    H.allClonePositions = { {}, {} }
    for i = 1, 3 do
        local x, y = 190 + (i-1)*200, -180 - (i-1)*80
        local cp = { name="Enemy " .. i, x=x, y=y, sublevel=1, enemyIdx=i, cloneIdx=1, displayId=i, forces=50 }
        H.allClonePositions[1][i] = cp
        H.pulls[i] = { clonePositions = { cp }, totalForces = 50, enemies = {
            { name=cp.name, forces=50, numClones=1, displayId=i },
        } }
    end
    H.allClonePositions[1][4] = { name="Nearby", x=195, y=-185, sublevel=1, enemyIdx=4, cloneIdx=1, displayId=4, forces=3 }
    H.allClonePositions[2][1] = { name="Lower", x=195, y=-200, sublevel=2, enemyIdx=5, cloneIdx=1, displayId=5, forces=5 }
    MDTHelperMapPopout:SetSize(width or 300, height or 300)
    MDTHelperMapScrollFrame:SetSize(width or 300, (height or 300)-26)
    S.map, S.panel, S.scroll, S.guide = MDTHelperMapPopout, MDTHelperMapPanel, MDTHelperMapScrollFrame, MDTHelperGuide
    function S:mapButton(glyph)
        for _, b in ipairs(self.objects) do
            if b.glyph == glyph and b.parent.parent == self.map then return b end
        end
        error("No map control: " .. glyph)
    end
    function S:blip(name)
        for _, b in ipairs(self.objects) do
            if b.parent == self.panel and b.mobName == name and b:IsVisible() then return b end
        end
    end
    function S:visibleText(text)
        for _, b in ipairs(self.objects) do if b.text == text and b:IsVisible() then return b end end
    end
    return S, H
end

local function test(label, fn)
    local ok, err = pcall(fn)
    if not ok then error(label .. " " .. err, 0) end
    print("PASS " .. label)
end
local function press(widget) widget.scripts.OnClick(widget, "LeftButton") end
local checkRouteMap = dofile("tests/check_route_map.lua")

-- A wide route with a long north/south pack and a boss nearly touching
-- the southern edge. The coordinates are synthetic MDT units.
local function wideRoute(w, h)
    local S, H = setup(w, h)
    H.db.mapFullRoute = true
    MDT.dungeonMaps[1][1] = { customTextures = "Wide" }
    MDT.dungeonSubLevels[1] = { "One floor" }
    H.allClonePositions[1] = {}
    local function place(p, x, y, boss)
        local list = H.pulls[p].clonePositions
        local cp = { name="Pack " .. p, x=x, y=-y, sublevel=1, enemyIdx=p,
            cloneIdx=#list+1, displayId=p, forces=1, isBoss=boss }
        table.insert(list, cp)
        table.insert(H.allClonePositions[1], cp)
    end
    for _, p in ipairs(H.pulls) do p.clonePositions = {} end
    place(1, 650, 513)
    place(1, 708, 422)
    place(2, 360, 64)
    place(2, 490, 246, true)
    place(3, 288, 544, true)
    for i = 4, 6 do H.pulls[i] = { enemies={}, clonePositions={}, totalForces=0 } end
    place(4, 127, 240)
    place(5, 793, 380)
    H:_DoUpdateUI()
    return S, H
end

test("full route follows the selected pack on one map and keeps distant pulls marked", function()
    local S, H = wideRoute(240, 360)
    local first = checkRouteMap(S, 1)
    assert(first.width == 240 and first.height == 334 and math.abs(first.scale - 1) < 0.001)
    assert(math.abs(first.labels[1].x - 120) < 0.001 and math.abs(first.labels[1].y - 246.5) < 0.001)
    assert(first.labels[2].x < 0 and first.labels[2].y < 0)
    local tile = S:find("texture", "Wide\\1_1.png")
    local anchor = first.markers["1:1"].frame.point[2]
    assert(tile.point[4] == anchor.point[4] and tile.point[5] == anchor.point[5])
    assert(math.abs(tile.width * 15 * S.panel:GetScale() - 840) < 0.001)
    local draws, portraits, frames = S.lines, S.portraits, #S.objects
    for i = 1, 25 do H.totalForcesGained = i; H:_DoUpdateUI() end
    assert(draws == S.lines and portraits == S.portraits and frames == #S.objects)
    press(S:mapButton("next"))
    local second = checkRouteMap(S, 1)
    assert(second.labels[2].x > 0 and second.labels[2].y > 0)
    assert(math.abs(first.scale - second.scale) < 0.001)
    assert(first.left ~= second.left and first.top ~= second.top)
    H:AdvancePull()
    assert(checkRouteMap(S, 1).markers["3:1"].frame.mobIsBoss)
    for i = 4, 6 do
        H:AdvancePull()
        local view = checkRouteMap(S, 1, i == 6)
        assert((view.labels[i] ~= nil) == (i ~= 6))
    end
    assert(S.panel:GetScale() < 2, "Unmapped selections should fit the route")
    H:RetreatPull()
    assert(math.abs(checkRouteMap(S, 1).scale - 1) < 0.001)
end)

test("neighboring packs remain visible at the southern edge without moving the chosen pack", function()
    local S, H = wideRoute(240, 360)
    local p2, p3 = H.pulls[2].clonePositions, H.pulls[3].clonePositions
    p2[1].x, p2[1].y, p2[2].x, p2[2].y = 737, -406, 792, -351
    p3[1].x, p3[1].y = 655, -380
    H:RefreshMapPopout()
    local view = checkRouteMap(S, 1)
    assert(math.abs(view.left + 559) < 0.001 and math.abs(view.top + 221) < 0.001)
    for i = 2, 3 do
        local label = view.labels[i]
        assert(label.x > 0 and label.x < view.width and label.y > 0 and label.y < view.labels[1].y)
    end
    assert(view.labels[4].x < 0 and not view.markers["4:1"].frame.offRoute)
end)

test("resizing a full route fills the frame and reuses the same map at every aspect ratio", function()
    local S, H = wideRoute(240, 360)
    local function size(w, h)
        S.map:SetSize(w, h)
        S.scroll:SetSize(w, h-26)
        H:RefreshMapPopout()
        local view = checkRouteMap(S, 1)
        assert(view.left <= 0.01 and view.top <= 0.01)
        assert(view.left + view.scale * 840 >= w - 0.01)
        assert(view.top + view.scale * 555 >= h - 26 - 0.01)
    end
    local objects = #S.objects
    for _ = 1, 2 do
        size(560, 240); size(800, 240); size(300, 300); size(150, 150)
        size(150, 800); size(800, 150); size(240, 360)
    end
    assert(#S.objects == objects, "Resizing should reuse existing textures and frames")
    local tile = S:find("texture", "Wide\\1_1.png")
    press(S:mapButton("route"))
    assert(tile.point[4] == 0 and tile.point[5] == 0)
    assert(math.abs(S.panel:GetWidth() - 240) < 0.001 and math.abs(S.panel:GetHeight() - 240*555/840) < 0.001)
end)

test("manual pan and zoom survive progress and reset on selection, fit or preset switch", function()
    local S, H = wideRoute(240, 360)
    local fit = S.panel:GetScale()
    local scroll = S.scroll
    scroll.scripts.OnMouseWheel(scroll, 6)
    scroll.scripts.OnMouseDown(scroll, "LeftButton")
    S.x, S.y = 25, -5
    scroll.scripts.OnUpdate(scroll)
    scroll.scripts.OnMouseUp(scroll, "LeftButton")
    local x, y, z = scroll:GetHorizontalScroll(), scroll:GetVerticalScroll(), S.panel:GetScale()
    assert(z > fit and x > 0)
    H.totalForcesGained = 2
    H:_DoUpdateUI()
    H:RefreshMapPopout(true)
    assert(x == scroll:GetHorizontalScroll() and y == scroll:GetVerticalScroll() and z == S.panel:GetScale())
    H:AdvancePull()
    assert(S.panel:GetScale() == fit and checkRouteMap(S, 1).labels[2].x > 0)
    press(S:mapButton("plus"))
    press(S:mapButton("fit"))
    assert(S.panel:GetScale() == fit)
    press(S:mapButton("plus"))
    H._loadedPreset = { value = { currentDungeonIdx=1 } }
    H:_DoUpdateUI()
    assert(S.panel:GetScale() == fit)
end)

test("right-click fit and zooming out reveal all pulls on the same scroll child", function()
    local S, H = wideRoute(240, 360)
    local follow = S.panel:GetScale()
    local fit = S:mapButton("fit")
    fit.scripts.OnEnter(fit)
    assert(GameTooltip.lines[1]:find("Right-click",1,true))
    fit.scripts.OnLeave(fit)
    fit.scripts.OnClick(fit, "RightButton")
    local overview = checkRouteMap(S, 1, true)
    assert(overview.fitted == 7 and S.panel:GetScale() < follow)
    H.totalForcesGained = 2
    H:_DoUpdateUI()
    assert(checkRouteMap(S, 1, true).scale == overview.scale)
    press(fit)
    assert(S.panel:GetScale() == follow)
    fit.scripts.OnClick(fit, "RightButton")
    H:AdvancePull()
    assert(S.panel:GetScale() == follow)
    local scroll = S.scroll
    scroll.scripts.OnMouseDown(scroll, "LeftButton")
    S.x, S.y = -999, -999
    scroll.scripts.OnUpdate(scroll)
    scroll.scripts.OnMouseUp(scroll, "LeftButton")
    scroll.scripts.OnMouseWheel(scroll, -100)
    checkRouteMap(S, 1, true)
    local minimum = S.panel:GetScale()
    press(S:mapButton("plus"))
    assert(S.panel:GetScale() > minimum)
    scroll.scripts.OnMouseWheel(scroll, 100)
    for _, f in ipairs(S.objects) do
        if f.parent == S.panel and type(f.text) == "table" and f:IsVisible() then
            assert(f.text.font[2] * f:GetScale() * S.panel:GetScale() <= 20.01)
        end
    end
    press(S:mapButton("minus"))
    assert(S.panel:GetScale() < 10)
end)

test("zoom steps remain reversible when a short window needs room for the controls", function()
    local S, H = wideRoute(765, 150)
    H.db.mapOnly, H.totalForcesRequired = true, 300
    S.scroll:SetSize(765, 106)
    local pack = H.pulls[2].clonePositions
    pack[1].x, pack[1].y = 796, -401
    pack[2].x, pack[2].y = 337, -308
    H.currentPullIdx = 2
    H:_DoUpdateUI()
    local original = checkRouteMap(S, 1)
    local zoom = S.panel:GetScale()
    for _, step in ipairs({-1, 1}) do
        S.scroll.scripts.OnMouseWheel(S.scroll, step)
        assert(math.abs(S.panel:GetScale() - zoom - step * 0.3) < 0.0001)
        press(S:mapButton(step < 0 and "plus" or "minus"))
        local restored = checkRouteMap(S, 1)
        assert(original.left == restored.left and original.top == restored.top and original.scale == restored.scale)
    end
    S.scroll.scripts.OnMouseWheel(S.scroll, -100)
    local minimum = checkRouteMap(S, 1, true)
    press(S:mapButton("minus"))
    assert(checkRouteMap(S, 1, true).scale == minimum.scale)
end)

test("an edge boss stays clear of controls and spread out packs widen the view", function()
    local S, H = wideRoute(240, 360)
    local boss = H.pulls[3].clonePositions[1]
    boss.x, boss.y = 839, -554
    H.currentPullIdx = 3
    H:_DoUpdateUI()
    local edge = checkRouteMap(S, 1)
    assert(edge.markers["3:1"].y < edge.height - 26 - 15)
    table.insert(H.pulls[3].clonePositions, table.remove(H.pulls[4].clonePositions))
    H:RefreshMapPopout()
    assert(checkRouteMap(S, 1).scale < edge.scale)
    local fit = S:mapButton("fit")
    fit.scripts.OnClick(fit, "RightButton")
    checkRouteMap(S, 1, true)
end)

test("full route edits address one clone and reframe only an automatic view", function()
    local S, H = wideRoute(240, 360)
    local first = checkRouteMap(S, 1)
    local blip = first.markers["1:1"].frame
    local edits = 0
    function H:TogglePullMob(e, c, add)
        assert(e == 1 and c == 1 and not add)
        edits = edits + 1
    end
    for _, edit in ipairs({true, false}) do
        H.db.mapEditPulls = edit
        blip.scripts.OnMouseDown(blip, "RightButton")
        blip.scripts.OnMouseUp(blip, "RightButton")
    end
    assert(edits == 1)
    local list = H.pulls[1].clonePositions
    table.insert(list, table.remove(H.pulls[2].clonePositions, 1))
    H._editingPull = true
    H:RefreshMapPopout(true)
    H:_DoUpdateUI()
    assert(checkRouteMap(S, 1).scale < first.scale)
    table.insert(H.pulls[2].clonePositions, table.remove(list))
    H:RefreshMapPopout(true)
    assert(checkRouteMap(S, 1).scale == first.scale)
    press(S:mapButton("plus"))
    local x, y, z = S.scroll:GetHorizontalScroll(), S.scroll:GetVerticalScroll(), S.panel:GetScale()
    table.insert(list, table.remove(H.pulls[2].clonePositions, 1))
    H:RefreshMapPopout(true)
    assert(x == S.scroll:GetHorizontalScroll() and y == S.scroll:GetVerticalScroll() and z == S.panel:GetScale())
end)

test("full route dims off-route enemies, restores them on hover and clears dimming on reuse", function()
    local S, H = setup(240, 360)
    H.db.mapFullRoute = true
    H:_DoUpdateUI()
    local nearby = assert(S:blip("Nearby"))
    local active = assert(S:blip("Enemy 1"))
    local other = assert(S:blip("Enemy 2"))
    assert(nearby.alpha < 0.5 and active.alpha == 1 and other.alpha == 1)
    assert(nearby.level < other.level and other.level < active.level)
    nearby.scripts.OnEnter(nearby)
    assert(nearby.alpha == 1 and GameTooltip:IsOwned(nearby))
    nearby.scripts.OnLeave(nearby)
    assert(nearby.alpha < 0.5)
    table.insert(H.pulls[1].clonePositions, H.allClonePositions[1][4])
    H:RefreshMapPopout(true)
    assert(S:blip("Nearby") == nearby and nearby.alpha == 1 and not nearby.offRoute)
end)

test("modern floor changes clear the old tiles and all stale selection offsets", function()
    local S, H = wideRoute(560, 240)
    _G.MDT, _G.MythicDungeonToolsAPI = nil, {}
    local tile = S.map:CreateTexture()
    tile:SetTexture("other-floor")
    _G.MDTFrame = {}
    for i = 1, 12 do MDTFrame["mapPanelTile" .. i] = tile end
    H._loadedPreset = { value = { currentSublevel = 2 } }
    local previous = S:find("texture", "Wide\\1_1.png")
    press(S:mapButton("plus"))
    H:_DoUpdateUI()
    assert(not previous:IsShown() and not next(checkRouteMap(S, 2).labels))
    assert(S.scroll:GetVerticalScroll() == 0 and S.scroll:GetHorizontalScroll() == 0)
    local first = S:find("texture", "other-floor")
    assert(math.abs(first.width - 215 * (214/555)) < 0.001)
    H._loadedPreset.value.currentSublevel = 1
    H:_DoUpdateUI()
    local view = checkRouteMap(S, 1)
    assert(view.labels[1] and view.markers['1:1'])
    local count = 0
    for _, t in ipairs(S.objects) do
        if t ~= tile and t:IsVisible() and t.texture == "other-floor" then
            assert(t.parent == S.panel)
            count = count + 1
        end
    end
    assert(count == 12, "One legacy tile grid should be visible")
    H.dungeonIdx, MDTFrame = 2, nil
    H:_DoUpdateUI()
    assert(not previous:IsShown() and S:visibleText("Map unavailable in MDT"))
end)

test("narrow header, full route fit, nearby toggles, action hints and navigation limits", function()
    local S, H = setup(150, 150)
    H:_DoUpdateUI()
    local title = assert(S:visibleText("1/3"))
    assert(title.points.LEFT[2] == S:mapButton("next") and title.points.RIGHT[2] == S:mapButton("route"))
    for _, b in ipairs(S.objects) do
        if b.glyph then
            assert(b.hint and b.width >= 20 and b.height >= 20 and b._icon.width == 15)
            b.scripts.OnEnter(b)
            assert(GameTooltip:IsOwned(b) and GameTooltip.text)
            b.scripts.OnLeave(b)
        end
    end
    local prev, nextPull = S:mapButton("prev"), S:mapButton("next")
    assert(prev.unavailable and not nextPull.unavailable)
    press(prev)
    assert(H.currentPullIdx == 1 and S:blip("Nearby"))
    local focus = S.panel:GetScale()
    local eye = S:mapButton("nearby")
    press(eye)
    assert(eye.glyph == "hidden" and not S:blip("Nearby"))
    press(S:mapButton("route"))
    assert(eye.unavailable and S.panel:GetScale() < focus and S:blip("Enemy 3"))
    press(eye)
    assert(not H.db.mapShowSurround)
    press(nextPull)
    press(nextPull)
    assert(nextPull.unavailable and H.currentPullIdx == 3 and title.text == "3/3")
    press(nextPull)
    press(prev)
    assert(H.currentPullIdx == 2 and H.pulls[2].completed == false)
    press(S:mapButton("close"))
    assert(not H.db.mapPopout and not S.map:IsShown())
end)

test("scroll-only panning and forces updates skip all map outline and portrait work", function()
    local S, H = setup(420, 220)
    H:_DoUpdateUI()
    local objects, draws, portraits = #S.objects, S.lines, S.portraits
    assert(draws == 20 and portraits > 0)
    local scroll = S.scroll
    assert(not scroll.scripts.OnUpdate)
    scroll.scripts.OnMouseDown(scroll, "LeftButton")
    for i = 1, 50 do S.x, S.y = -2*i, 2*i; scroll.scripts.OnUpdate(scroll) end
    local x, y = scroll:GetHorizontalScroll(), scroll:GetVerticalScroll()
    assert(x > 0 and y > 0)
    scroll.scripts.OnMouseUp(scroll, "LeftButton")
    assert(not scroll.scripts.OnUpdate)
    for i = 1, 100 do H.totalForcesGained = i; H:_DoUpdateUI() end
    assert(#S.objects == objects and S.lines == draws and S.portraits == portraits)
    assert(x == scroll:GetHorizontalScroll() and y == scroll:GetVerticalScroll())
    local scale = S.panel:GetScale()
    press(S:mapButton("plus"))
    assert(S.panel:GetScale() > scale and S.lines > draws)
    press(S:mapButton("fit"))
    assert(S.panel:GetScale() == scale and scroll:GetHorizontalScroll() ~= x)
    press(S:mapButton("route"))
    local fullDraws = S.lines
    for _ = 1, 50 do H:_DoUpdateUI() end
    assert(S.lines == fullDraws)
    H:AdvancePull()
    assert(S.lines > fullDraws, "the current pull highlight must advance")
end)

test("legacy floor overrides persist until pull navigation and missing tiles clear stale enemies", function()
    local S, H = setup()
    H:_DoUpdateUI()
    local lower = S:find("idx", 2)
    assert(lower:IsShown() and lower.points.TOPLEFT[5] < -26)
    press(lower)
    H:_DoUpdateUI()
    assert(S:find("texture", "Interface\\WorldMap\\Fixture\\Lower1"):IsVisible() and not S:blip("Enemy 1"))
    H:AdvancePull()
    assert(S:blip("Enemy 2"))
    H.dungeonIdx = 2
    H:_DoUpdateUI()
    assert(not S:blip("Enemy 2") and S:visibleText("Map unavailable in MDT"))
    MDT.dungeonMaps[2] = MDT.dungeonMaps[1]
    H:_DoUpdateUI()
    assert(S:blip("Enemy 2") and not S:visibleText("Map unavailable in MDT"))
end)

test("modern floor follows rendered MDT tiles, including the large tile grid", function()
    local S, H = setup()
    _G.MDT, _G.MythicDungeonToolsAPI = nil, {}
    local tile = S.map:CreateTexture()
    tile:SetTexture("modern-upper")
    _G.MDTFrame = { mapPanelTile1 = tile }
    H._loadedPreset = { value = { currentSublevel = 1 } }
    H:_DoUpdateUI()
    assert(S:blip("Enemy 1"))
    tile:Hide()
    local lower = S.map:CreateTexture()
    lower:SetTexture("modern-lower")
    MDTFrame.largeMapPanelTile11 = lower
    H._loadedPreset.value.currentSublevel = 2
    H.db.mapFullRoute = true
    H:_DoUpdateUI()
    assert(S:blip("Lower") and not S:blip("Enemy 1"))
    assert(S:find("texture", "modern-lower").parent == S.panel)
    for _, obj in ipairs(S.objects) do assert(not obj.idx, "modern maps have no fake floor buttons") end
end)

test("the guide never places active blips on an unrelated planner map", function()
    local S, H = setup()
    local db = { currentDungeonIdx = 2 }
    _G.MDT, _G.MythicDungeonToolsAPI = nil, { GetDB = function() return db end }
    local tile = S.map:CreateTexture()
    tile:SetTexture("other-map")
    _G.MDTFrame = { mapPanelTile1 = tile }
    H:_DoUpdateUI()
    assert(S:visibleText("Map unavailable in MDT") and not S:blip("Enemy 1"))
    db.currentDungeonIdx = 1
    tile:SetTexture("active-map")
    H:_DoUpdateUI()
    assert(S:blip("Enemy 1") and not S:visibleText("Map unavailable in MDT"))
end)

test("shortfall shows once, stays readable in minimized and map-only modes and clears at completion", function()
    local S, H = setup(150, 150)
    H:_DoUpdateUI()
    local function warnings()
        local count = 0
        for _, obj in ipairs(S.objects) do if obj:IsVisible() and obj.text == "Route short by 28 forces" then count = count + 1 end end
        return count
    end
    local height = S.guide:GetHeight()
    assert(not H:GetRouteShortfall() and warnings() == 0)
    H.totalForcesRequired = 178
    H:_DoUpdateUI()
    local missing, planned = H:GetRouteShortfall()
    assert(missing == 28 and planned == 150 and warnings() == 1 and S.guide:GetHeight() == height + 18)
    H.db.minimized = true
    H:_DoUpdateUI()
    assert(warnings() == 1)
    H:SetMapOnly(true)
    assert(warnings() == 1 and S.scroll.points.TOPLEFT[5] == -44)
    H.totalForcesGained = 178
    H:_DoUpdateUI()
    assert(not H:GetRouteShortfall() and warnings() == 0 and S.scroll.points.TOPLEFT[5] == -26)
    H.totalForcesGained, H.keyCompleted = 0, true
    assert(not H:GetRouteShortfall())
end)

test("map editing requires a matching click with no drag, and respects disabled edits", function()
    local S, H = setup()
    H:_DoUpdateUI()
    local edits = {}
    function H:TogglePullMob(enemy, clone, add) edits[#edits+1] = {enemy,clone,add} end
    local mob = assert(S:blip("Enemy 1"))
    local down, up = mob.scripts.OnMouseDown, mob.scripts.OnMouseUp
    up(mob,"LeftButton")
    down(mob,"LeftButton")
    S.x = 11
    up(mob,"LeftButton")
    down(mob,"LeftButton")
    H:RefreshMapPopout()
    up(mob,"LeftButton")
    assert(#edits == 0)
    for _, button in ipairs({"LeftButton","RightButton"}) do down(mob, button); up(mob, button) end
    H.db.mapEditPulls = false
    down(mob,"LeftButton")
    up(mob,"LeftButton")
    assert(#edits == 2 and edits[1][1] == 1 and edits[1][3] and not edits[2][3])
end)

test("resize bounds, drag lock and no idle frame polling", function()
    local S, H = setup()
    H:_DoUpdateUI()
    local handle = S:find("texture", "Interface\\AddOns\\MDTHelper\\Media\\Icons\\resize.tga").parent
    handle.scripts.OnMouseDown(handle,"LeftButton")
    S.x, S.y = -800, -800
    handle.scripts.OnUpdate(handle)
    handle.scripts.OnMouseUp(handle)
    assert(H.db.mapPopoutSize[1] == 150 and H.db.mapPopoutSize[2] == 800)
    SlashCmdList.MDTHELPER("lock")
    assert(not handle:IsShown())
    local header = S:mapButton("close").parent
    header.scripts.OnDragStart(header)
    assert(not header.dragging)
    handle.scripts.OnMouseDown(handle,"LeftButton")
    for _, obj in ipairs(S.objects) do assert(not obj.scripts.OnUpdate) end
end)

test("minimized guide pools two compact rows even for long routes, empty and coincident pulls", function()
    local S, H = setup()
    H.db.minimized, H.db.compactMode = true, true
    for i=4,100 do H.pulls[i] = { enemies={}, clonePositions={}, totalForces=0 } end
    H.pulls[1].clonePositions[2] = H.pulls[1].clonePositions[1]
    H:_DoUpdateUI()
    local initial = #S.objects
    assert(S.lines == 20 and S:visibleText("1/100"))
    for i=2,100 do H.currentPullIdx = i; H:_DoUpdateUI() end
    assert(#S.objects == initial and S:visibleText("100/100"))
    H.db.compactMode = false
    H:_DoUpdateUI()
    assert(S:visibleText("100"), "empty pull still needs a row")
end)

test("resize from a centered map and a scaled bottom anchor keeps the opposite corner fixed", function()
    local S, H = setup()
    H.db.uiScale = 1.5
    H.db.framePoint = {"BOTTOMRIGHT", "BOTTOMRIGHT", -40, 100}
    H:_DoUpdateUI()
    S.map.left, S.map.top = 810, 690
    S.guide.left, S.guide.top = 1000, 460
    local grip = S:find("texture", "Interface\\AddOns\\MDTHelper\\Media\\Icons\\resize.tga").parent
    grip.scripts.OnMouseDown(grip, "LeftButton")
    S.x, S.y = 100, -100
    grip.scripts.OnUpdate(grip)
    grip.scripts.OnMouseUp(grip)
    assert(S.map:GetPoint() == "TOPLEFT" and H.db.mapPopoutPoint[3] == 810 and H.db.mapPopoutPoint[4] == -390)
    assert(S.map:GetWidth() == 400 and S.map:GetHeight() == 400)
    local guideGrip
    for _, obj in ipairs(S.objects) do if obj.parent == S.guide and obj.height == 6 then guideGrip = obj end end
    local original = S.guide:GetHeight()
    guideGrip.scripts.OnMouseDown(guideGrip, "LeftButton")
    S.y = S.y - 150
    guideGrip.scripts.OnUpdate(guideGrip)
    guideGrip.scripts.OnMouseUp(guideGrip)
    assert(S.guide:GetPoint() == "TOPLEFT" and H.db.framePoint[3] == 1000 and H.db.framePoint[4] == -260)
    assert(S.guide:GetHeight() == original + 100)
end)

test("reopening a preview uses the new planner selection, reopening in a run keeps the guide", function()
    local S, H = setup()
    local old, new, builds = {}, {}, 0
    local preview, clones = H.pulls[2], H.allClonePositions
    H._loadedPreset, H.activeDungeon = old, false
    MDT.GetCurrentPreset = function() return old end
    H:_DoUpdateUI()
    H:ToggleMapPopout()
    assert(not S.map:IsShown())
    MDT.GetCurrentPreset = function() return new end
    function H:BuildRoute()
        assert(not self._loadedPreset and #self.pulls == 0)
        self._loadedPreset, self.dungeonIdx, self.allClonePositions = self:GetCurrentMDTPreset(), 1, clones
        self.pulls[1], builds = preview, builds + 1
    end
    H:ToggleMapPopout()
    assert(S.map:IsShown() and S:blip("Enemy 2") and builds == 1 and H._loadedPreset == new)
    H.activeDungeon = true
    H:ToggleMapPopout()
    MDT.GetCurrentPreset = function() return old end
    H:ToggleMapPopout()
    assert(builds == 1 and H._loadedPreset == new and S.map:IsShown())
end)

test("short guides keep the active row visible and completed keys show no spurious delta", function()
    local S, H = setup()
    H.db.frameHeight, H.currentPullIdx = 40, 3
    H:_DoUpdateUI()
    local block = assert(S:visibleText("Enemy 3")).parent.parent
    local content = block.parent
    local top = -content.points.TOPLEFT[5] - block.points.TOPLEFT[5]
    assert(top >= 0 and top + block:GetHeight() <= H.db.frameHeight)
    H.pulls[3].enemies[2] = H.pulls[2].enemies[1]
    H:_DoUpdateUI()
    assert(block:GetHeight() > H.db.frameHeight and content.points.TOPLEFT[5] + block.points.TOPLEFT[5] == 0)
    H.pulls[1].completed, H.pulls[2].completed, H.pulls[3].completed = true, true, true
    H.totalForcesGained = 150
    H:_DoUpdateUI()
    assert(S:visibleText("150/150  100%"))
    H.totalForcesRequired = 178
    H:OnKeyCompleted()
    assert(S:visibleText("178/178  100%"))
end)
