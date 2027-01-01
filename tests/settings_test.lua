-- Run with lua5.1 tests/settings_test.lua. Probe actual TOC order on both panels.
local mock = dofile("tests/ui_mock.lua")
local function setup(E, saved, native, locale)
    local S = mock(locale)
    _G.IsInInstance = function() return S.inDungeon or false end
    _G.GetInstanceInfo = function() return "Test dungeon", "party", S.difficulty, "", 5, 0, false, 12 end
    _G.UnitGroupRolesAssigned = function() return S.role end
    _G.EllesmereUI, _G.MDTHelperDB = E, saved
    _G.Enum = native and { TooltipDataLineType = { UnitCriteriaProgress = 0 } }
    for line in io.lines("MDTHelper/MDTHelper.toc") do
        local name = line:match("^(%w+)%.lua")
        if name then S:load(name) end
    end
    S:fire("ADDON_LOADED", "MDTHelper")
    S:fire("PLAYER_LOGIN")
    return S, S.H
end
local function press(widget, button) widget.scripts.OnClick(widget, button or "LeftButton") end
local function clickText(S, text)
    for _, obj in ipairs(S.objects) do if obj.text == text and obj.parent.controls then return press(obj.parent) end end
    error("Missing tab " .. text)
end
local function option(H, label)
    for _, page in ipairs(H.optionPages) do
        for _, row in ipairs(page.rows) do if row.label == label then return row end end
    end
end
local function test(label, fn)
    local ok, err = pcall(fn)
    if not ok then error(label .. " " .. err, 0) end
    print("PASS " .. label)
end

test("native tabs, saved values, both reset buttons and no slider writes on open", function()
    local S, H = setup(nil, { uiScale = 1.33, bgAlpha = 0.682, locked = true,
        framePoint = { "TOPLEFT", "TOPLEFT", 55, -123 }, mapPopoutSize = { 203.8, 611.2 } })
    H:_DoUpdateUI()
    S.options:Show()
    assert(S:find("text", "Compact Mode"):IsVisible() and not S:find("text", "Minimap Button"):IsVisible())
    assert(not S:find("text", "Map Only"):IsVisible() and not S:find("text", "Auto-Advance Pulls"):IsVisible())
    assert(S:find("text", "Lock Windows").parent:GetChecked())
    assert(H.db.bgAlpha == 0.682 and H.db.uiScale == 1.33)
    local slider = S:find("kind", "Slider")
    slider:SetValue(65)
    assert(H.db.bgAlpha == 0.65)
    press(S:find("text", "Reset Position & Size"))
    assert(H.db.framePoint == nil and H.db.uiScale == 1 and MDTHelperGuide:GetPoint() == "TOPRIGHT")
    clickText(S, "Map")
    assert(S:find("text", "Map Only"):IsVisible() and not S:find("text", "Compact Mode"):IsVisible())
    assert(H.db.mapPopoutSize[1] == 203.8 and H.db.mapPopoutSize[2] == 611.2)
    option(H, "Map Width").set(250)
    assert(MDTHelperMapPopout:GetWidth() == 250 and MDTHelperMapPopout:GetHeight() == 611.2)
    press(S:find("text", "Reset Map Position & Size"))
    assert(H.db.mapPopoutSize == nil and MDTHelperMapPopout:GetWidth() == 300)
    clickText(S, "Tracking")
    local count = 0
    function H:RefreshForcesOverlays() count = count + 1 end
    assert(S:find("text", "Right").indicator:IsVisible() and not S:find("text", "Bottom").indicator:IsVisible())
    press(S:find("text", "Bottom"))
    assert(H.db.forcesPosition == "BOTTOM" and not S:find("text", "Bottom").enabled)
    assert(S:find("text", "Bottom").indicator:IsVisible() and not S:find("text", "Right").indicator:IsVisible())
    option(H, "Forces on Nameplates").set(false)
    SlashCmdList.MDTHELPER("toggle")
    assert(count == 3 and not H.db.enabled and not H.db.forcesOverlay)
    assert(option(H, "Forces in Tooltip"))
    H:ToggleSettings()
    assert(S.opened == 7)
end)

test("native tabs fit the full settings canvas with optional launcher and legacy tooltip", function()
    for _, locale in ipairs({ "enUS", "zhCN" }) do
        local S, H = setup(nil, nil, false, locale)
        function H:HasMinimapIcon() return true end
        S.options:Show()
        local counts = { 8, 7, 9, 4 }
        local right = 0
        for i, page in ipairs(H.optionPages) do
            clickText(S, page.name)
            local tab
            for _, obj in ipairs(S.objects) do if obj.controls and obj.page:IsShown() then tab = obj end end
            assert(tab and tab.label:GetText() == page.name and #tab.controls == counts[i])
            local left = tab.points.TOPLEFT[4]
            assert(left > right and tab.line.width == tab.width)
            right = left + tab.width
            assert(right <= S.options:GetWidth() - 16)
            local bottom = 0
            for index, row in ipairs(tab.controls) do
                assert(row:IsVisible() and row:GetWidth() <= tab.page:GetWidth())
                local top = -row.points.TOPLEFT[5]
                assert(top >= bottom + 3, "overlapping controls")
                local opt = page.rows[index]
                if opt.inlineHelp then
                    local help = row.children[2]
                    assert(help:IsVisible() and help:GetText() == opt.tip)
                    assert(help:GetWidth() + 29 <= row:GetWidth() and row:GetHeight() >= 70)
                end
                bottom = top + row:GetHeight()
            end
            assert(bottom <= tab.page:GetHeight())
            assert(bottom - tab.page.points.TOPLEFT[5] <= S.options:GetHeight() - 12)
        end
    end
end)

test("dungeon filters default safely for existing profiles and preserve independent role preferences", function()
    local S, H = setup(nil, { minimized=true, showAsHealer=false, includeNonMythic="false", showAsTank=1 })
    S.options:Show()
    clickText(S, "Filters")
    assert(H.db.minimized and not H.db.includeNonMythic and H.db.showAsTank and not H.db.showAsHealer and H.db.showAsDPS)
    local other = S:find("text", "Include Non-Mythic Dungeons").parent
    local healer = S:find("text", "Show as Healer").parent
    assert(not other:GetChecked() and not healer:GetChecked())
    other.scripts.OnEnter(other)
    assert(GameTooltip.lines[1]:find("Mythic+", 1, true))
    other:SetChecked(true)
    press(other)
    local saved = MDTHelperDB
    local zh, restored = setup(nil, saved, false, "zhCN")
    zh.options:Show()
    clickText(zh, "筛选")
    assert(zh:find("text", "包含非史诗难度地下城").parent:GetChecked())
    assert(not zh:find("text", "担任治疗者时显示").parent:GetChecked())
    assert(restored.db.minimized and restored.db.showAsDPS and restored.db.showAsTank)
end)

test("filter checkboxes start and stop the actual guide, map and forces in the current dungeon", function()
    local S, H = setup()
    S.inDungeon, S.difficulty, S.role = true, 2, "TANK"
    local syncs, forces = 0, false
    function H:SyncMDTDungeon() syncs = syncs + 1; return true end
    function H:BuildRoute()
        self.dungeonIdx, self.totalForcesRequired = 1, 100
        self.pulls[1] = { clonePositions={}, enemies={}, totalForces=100 }
        self.allClonePositions = { {} }
    end
    function H:RefreshForcesOverlays() forces = self.activeDungeon end
    MDT = { dungeonMaps = { { [0]="Fixture", "Upper" } } }
    MDTHelperMapScrollFrame:SetSize(240, 334)
    H:CheckInstance()
    S.options:Show()
    clickText(S, "Filters")
    local function toggle(label, value, visible, mapClosed)
        local control = S:find("text", label).parent
        control:SetChecked(value)
        press(control)
        assert(H.activeDungeon == visible and forces == visible)
        assert(MDTHelperGuide:IsShown() == visible)
        assert(MDTHelperMapPopout:IsShown() == (visible and not mapClosed))
    end
    assert(not H.activeDungeon and syncs == 0)
    toggle("Include Non-Mythic Dungeons", true, true)
    toggle("Show as Healer", false, true)
    toggle("Show as Tank", false, false)
    toggle("Show as Tank", true, true)
    toggle("Show as Tank", false, false)
    H:ToggleMapPopout()
    assert(MDTHelperMapPopout:IsShown() and not MDTHelperGuide:IsShown())
    H:ToggleMapPopout()
    toggle("Show as Tank", true, true, true)
    assert(syncs == 1, "hiding an existing role must not restart MDT")
    toggle("Include Non-Mythic Dungeons", false, false)
    assert(not H._lastInstanceID and #H.pulls == 0 and H.db.enabled)
end)

test("invalid saved geometry is repaired while false preferences and seed history survive", function()
    local _, H = setup({}, { mapPopoutPoint = false, framePoint = {"BAD", "BOTTOM", 20, 20},
        frameHeight = -4000, mapPopoutSize = { -3, 9000 }, pullThreshold = "1.5", bgAlpha = -2,
        forcesPosition = "MIDDLE", forcesOffset = -400, uiScale = 0/0, compactMode = true, autoImport = false,
        bundledRouteSeeds = { alpha = true } }, true)
    assert(not H.db.mapPopoutPoint and not H.db.framePoint and H.db.frameHeight == 40)
    assert(H.db.mapPopoutSize[1] == 150 and H.db.mapPopoutSize[2] == 800)
    assert(H.db.pullThreshold == 1 and H.db.bgAlpha == 0.1 and H.db.uiScale == 1 and H.db.forcesPosition == "RIGHT")
    assert(H.db.compactMode and not H.db.autoImport and H.db.bundledRouteSeeds.alpha)
    assert(H.db.forcesOffset == -150)
    assert(not option(H, "Forces in Tooltip"), "Blizzard owns this line on modern clients")
end)

test("combat defers the last settings request and native options remain reachable", function()
    local opens = 0
    local S, H = setup({
        RegisterPlugin = function() return true end,
        OpenPlugin = function(id, key) assert(id == "MDTHelper" and key == "Route"); opens = opens + 1; return true end,
    })
    S.combat = true
    H:ToggleSettings(true)
    SlashCmdList.MDTHELPER("eui")
    assert(opens == 0 and not S.opened)
    S.combat = false
    S:fire("PLAYER_REGEN_ENABLED")
    S:fire("PLAYER_REGEN_ENABLED")
    assert(opens == 1 and not S.opened)
    SlashCmdList.MDTHELPER("settings")
    assert(S.opened == 7)
end)

test("EUI plugin search and settings share live setters with WoW", function()
    local spec, calls, refreshes = nil, {}, 0
    local E = {
        RegisterPlugin = function(id, data) assert(id == "MDTHelper"); spec = data; return true end,
        GetPluginModuleKey = function(id, key) return id .. ":" .. key end,
        GetActiveModule = function() return "MDTHelper:Route" end,
        RefreshPage = function() refreshes = refreshes + 1 end,
        OpenPlugin = function() return false end,
    }
    local S, H = setup(E, { autoAdvance = false, pullThreshold = 0.95 }, true)
    local mod = spec.modules[1]
    assert(mod.key == "Route" and table.concat(mod.pages, ",") == "Guide,Map,Tracking,Filters")
    local before = #S.objects
    E.Widgets = {}
    for _, kind in ipairs({"Slider","Toggle","Dropdown","Button","SectionHeader"}) do
        E.Widgets[kind] = function(_, parent, label, y, ...)
            assert(parent == 5 and y <= 0)
            calls[label] = { kind = kind, ... }
            return nil, 40
        end
    end
    for _, page in ipairs(mod.pages) do assert(mod.buildPage(page, 5, -2) > 200) end
    assert(#S.objects == before and not H.db.autoAdvance and refreshes == 0)
    assert(not calls["Forces in Tooltip"] and not calls["Minimap Button"])
    local slider = calls["Pull Accuracy (%)"]
    assert(slider[1] == 50 and slider[2] == 100 and slider[3] == 5 and slider[4]() == 95)
    slider[5](75)
    assert(H.db.pullThreshold == 0.75)
    calls["Auto-Advance Pulls"][2](true)
    calls["Forces Position"][3]("TOP")
    assert(H.db.autoAdvance and H.db.forcesPosition == "TOP")
    S.options:Show()
    clickText(S, "Tracking")
    assert(S:find("text", "Auto-Advance Pulls").parent:GetChecked())
    calls["Auto-Advance Pulls"][2](false)
    assert(not S:find("text", "Auto-Advance Pulls").parent:GetChecked())
    calls["Auto-Advance Pulls"][2](true)
    local gap = calls["Nameplate Gap (px)"]
    assert(gap[1] == -150 and gap[2] == 150 and gap[4]() == 2)
    gap[5](-7)
    assert(H.db.forcesOffset == -7)
    local guide = S:find("glyph", "play")
    press(guide)
    assert(not H.db.autoAdvance and refreshes == 1)
    assert(not S:find("text", "Auto-Advance Pulls").parent:GetChecked())
    clickText(S, "Filters")
    S.inDungeon, S.difficulty, S.role = true, 2, "DAMAGER"
    function H:SyncMDTDungeon() return false end
    assert(not calls["Include Non-Mythic Dungeons"][1]() and calls["Show as DPS"][1]())
    calls["Include Non-Mythic Dungeons"][2](true)
    assert(H.activeDungeon and S:find("text", "Include Non-Mythic Dungeons").parent:GetChecked())
    calls["Show as DPS"][2](false)
    local dps = S:find("text", "Show as DPS").parent
    assert(not dps:GetChecked() and not H.activeDungeon)
    dps:SetChecked(true)
    press(dps)
    assert(H.activeDungeon and calls["Show as DPS"][1]() and refreshes == 2)
    assert(calls["Show as Tank"][1]() and calls["Show as Healer"][1]())
    H:ToggleSettings()
    assert(S.opened == 7)
end)

test("EUI skin opt-in, live recolor and partial or rejected plugin APIs", function()
    local skinFn, change, accent = nil, nil, 0.1
    local E = {
        RegisterSkin = function(id, fn) assert(id == "MDTHelper"); skinFn = fn end,
        RegisterPlugin = function() return false end, OpenPlugin = function() error("unregistered") end,
    }
    local S, H = setup(E)
    local label = S:find("text", "Map")
    assert(not H.UI.skin and H.UI.accent[1] ~= accent and label.font[1] == "client-font")
    skinFn({
        OnLooksChanged = function(fn) change = fn end,
        GetAccentColor = function() return accent, 0.7, 0.8 end,
        GetPanelColor = function() return 0.1, 0.1, 0.1, 0.9 end,
        GetFont = function() return "custom-font", "" end,
    })
    assert(H.UI.accent[1] == 0.1 and label.font[1] == "custom-font" and label.font[3] == "")
    assert(label.textColor[1] == 0.1 and MDTHelperMapPopout.backdrop[4] == 0.9)
    accent = 0.4
    change()
    assert(label.textColor[1] == 0.4)
    H:ToggleSettings()
    assert(S.opened == 7)
end)

test("EUI applies font shadows to existing labels and newly allocated rows", function()
    local skinFn, change
    local S, H = setup({ RegisterSkin = function(_, fn) skinFn = fn end })
    local label = S:find("text", "Map")
    local function Font(fs)
        assert(fs.font and fs.font[2] > 0)
        fs.shadows = (fs.shadows or 0) + 1
    end
    skinFn({ Font = Font, OnLooksChanged = function(fn) change = fn end })
    local row = UIParent:CreateFontString()
    H.UI.Font(row, 10)
    assert(row.shadows == 1 and label.shadows == 1)
    change()
    assert(row.shadows == 2 and label.shadows == 2)
end)

test("EUI movers use the existing saved anchors across guide scales and localization", function()
    local elements
    local S, H = setup({
        RegisterPlugin = function() return true end,
        GetPluginModuleKey = function() return "plugin:MDTHelper:Route" end,
        MakeUnlockElement = function(spec) return spec end,
        RegisterUnlockElements = function(_, list) elements = list end,
    }, { uiScale = 1.5 }, false, "zhCN")
    H:_DoUpdateUI()
    local guide, map = unpack(elements)
    assert(guide.elementOptions.page == "指引" and map.elementOptions.page == "地图")
    assert(guide.getSize() == 360 and map.getSize() == 300)
    guide.savePos(guide.key, "CENTER", "CENTER", 30, -15)
    assert(H.db.framePoint[3] == 20 and H.db.framePoint[4] == -10)
    assert(guide.loadPos().x == 30 and guide.loadPos().y == -15)
    assert(select(4, MDTHelperGuide:GetPoint()) == 20)
    assert(guide.noInitHook and map.noInitHook)
    option(H, H.L["UI Scale"]).set(200)
    assert(select(4, MDTHelperGuide:GetPoint()) == 15)
    assert(guide.loadPos().x == 30 and guide.loadPos().y == -15)
    map.savePos(map.key, "CENTER", "CENTER", -40, 0)
    assert(H.db.mapPopoutPoint[3] == -40 and map.loadPos().x == -40)
    guide.clearPos()
    assert(MDTHelperGuide:GetPoint() == "TOPRIGHT")
    guide.applyPos()
    assert(not guide.loadPos() and MDTHelperGuide:GetPoint() == "TOPRIGHT")
    local handle = S:find("glyph", "close").parent
    handle.scripts.OnDragStart(handle)
    MDTHelperMapPopout:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 60, -80)
    handle.scripts.OnDragStop(handle)
    assert(map.loadPos().x == 60 and map.loadPos().y == -80 and map.loadPos().point == "TOPLEFT")
end)

test("EUI core without its load-on-demand options opens native settings", function()
    local S, H = setup({
        RegisterPlugin = function() return true end,
        EnsureOptionsLoaded = function() return false end,
        OpenPlugin = function() error("Options addon is disabled") end,
    })
    H:ToggleSettings()
    assert(S.opened == 7)
end)
