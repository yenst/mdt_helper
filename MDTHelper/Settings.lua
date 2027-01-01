local _, H = ...
local L, UI = H.L, H.UI

-- The two options panels use the same definitions, ranges and setters. The
-- getters read H.db on demand because saved variables arrive at ADDON_LOADED.
local function UpdateGuide() H:UpdateUI() end
local function UpdateMap() H:RefreshMapPopout() end
local function UpdatePlates() H:RefreshForcesOverlays() end
local function UpdateFilters() H:CheckInstance("settings") end

local function Toggle(key, label, tip, onChange, inlineHelp)
    return {
        kind = "toggle", label = label, tip = tip, inlineHelp = inlineHelp,
        get = function() return H.db[key] end,
        set = function(value)
            H.db[key] = value
            if onChange then onChange() end
        end,
    }
end

local function Percent(key, label, tip, low, high, onChange)
    return {
        kind = "slider", label = label, tip = tip, low = low, high = high, step = 5, suffix = "%",
        get = function() return math.floor(H.db[key] * 100 + 0.5) end,
        set = function(value)
            local previous = H.db[key]
            H.db[key] = value / 100
            if onChange then onChange(previous) end
        end,
    }
end

local function MapSize(i, label, tip)
    return {
        kind = "slider", label = label, tip = tip, low = 150, high = 800, step = 10, suffix = " px",
        get = function() return H.db.mapPopoutSize and H.db.mapPopoutSize[i] or 300 end,
        set = function(value)
            local size = H.db.mapPopoutSize or { 300, 300 }
            size[i] = value
            H.db.mapPopoutSize = size
            MDTHelperMapPopout:SetSize(size[1], size[2])
            UpdateMap()
        end,
    }
end

local guide = {
    { kind = "toggle", label = L["Enable Overlay"], tip = L["Show the route guide, map and forces overlays in dungeons."],
      get = function() return H.db.enabled end, set = function(v) H:SetOverlayEnabled(v) end },
    { kind = "toggle", label = L["Minimap Button"], tip = L["Show the MDTHelper map pin on the minimap."],
      available = function() return H:HasMinimapIcon() end,
      get = function() return H:IsMinimapShown() end, set = function(v) H:SetMinimapShown(v) end },
    Toggle("locked", L["Lock Windows"], L["Prevent moving and resizing the guide and map."], UpdateGuide),
    Toggle("compactMode", L["Compact Mode"], L["Keep the current pull collapsed to a single row. Also works in minimized mode."], UpdateGuide),
    Toggle("minimized", L["Minimized Mode"], L["Show the current and next pull only"], UpdateGuide),
    Percent("bgAlpha", L["Opacity"], L["Guide and map background opacity"], 10, 100, UpdateGuide),
    Percent("uiScale", L["UI Scale"], L["Scale of the route guide frame"], 50, 200, function(old)
        local point = H.db.framePoint
        if point then
            local ratio = old / H.db.uiScale
            point[3], point[4] = point[3] * ratio, point[4] * ratio
        end
        MDTHelperGuide:SetScale(H.db.uiScale)
        UI.Place(MDTHelperGuide, "framePoint")
        UpdateGuide()
    end),
    { kind = "button", label = L["Reset Position & Size"], set = function() H:ResetGuidePosition() end },
}
local map = {
    { kind = "toggle", label = L["Map Only"], tip = L["Show only the dungeon map window. Pull tracking continues in the background."],
      get = function() return H.db.mapOnly end, set = function(v) H:SetMapOnly(v) end },
    Toggle("mapFullRoute", L["Full Route on Map"], L["Follow the current pull with the full route marked. Right-click Reset view to fit all pulls on this floor."], UpdateMap),
    Toggle("mapShowSurround", L["Surrounding Mobs"], L["Show nearby enemies in the current pull view."], UpdateMap),
    Toggle("mapEditPulls", L["Edit MDT Pulls on Map"], L["Change the selected MDT route directly. Left-click to move a mob into this pull. Right-click to remove it. Linked mobs move together."], UpdateMap),
    MapSize(1, L["Map Width"], L["Width of the map popout window"]),
    MapSize(2, L["Map Height"], L["Height of the map popout window"]),
    { kind = "button", label = L["Reset Map Position & Size"], set = function()
        H.db.mapPopoutPoint, H.db.mapPopoutSize = nil, nil
        local frame = MDTHelperMapPopout
        frame:SetSize(300, 300)
        UI.Place(frame, "mapPopoutPoint")
        H:ResetMapView()
    end },
}
local tracking = {
    { kind = "toggle", label = L["Auto-Advance Pulls"], tip = L["Automatically advance to the next pull based on enemy forces gained"],
      get = function() return H.db.autoAdvance end, set = function(v) H:SetAutoAdvance(v) end },
    Percent("pullThreshold", L["Pull Accuracy"], L["Adjust how much of the planned pull you need to finish before advancing."], 50, 100),
    Toggle("efficiencyTracker", L["Efficiency Tracker"], L["Show ahead/behind indicator comparing actual vs planned forces"], UpdateGuide),
    Toggle("forcesOverlay", L["Forces on Nameplates"], L["Show forces percentage on enemy nameplates in M+ dungeons"], UpdatePlates),
    { kind = "choice", label = L["Forces Position"], tip = L["Choose which side of the nameplate shows enemy forces."],
      order = { "TOP", "BOTTOM", "LEFT", "RIGHT" },
      values = { TOP = L["Top"], BOTTOM = L["Bottom"], LEFT = L["Left"], RIGHT = L["Right"] },
      get = function() return H.db.forcesPosition end,
      set = function(v) H.db.forcesPosition = v; UpdatePlates() end },
    { kind = "slider", label = L["Nameplate Gap"], low = -150, high = 150, step = 1, suffix = " px",
      tip = L["Positive values move the label outward. Use a negative value if your nameplate addon enlarges the click area."],
      get = function() return H.db.forcesOffset end,
      set = function(v) H.db.forcesOffset = v; UpdatePlates() end },
}
-- A native criteria tooltip line cannot be disabled by this addon.
if not (Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.UnitCriteriaProgress) then
    tracking[#tracking + 1] = Toggle("forcesTooltip", L["Forces in Tooltip"], L["Show forces percentage in enemy tooltips in M+ dungeons"])
end
tracking[#tracking + 1] = Toggle("autoImport", L["Auto-Import Leader Routes"], L["Add and select routes shared by your group leader in MDT, even when the overlay is hidden."])
tracking[#tracking + 1] = {
    kind = "button", label = L["Import Bundled Routes"],
    tip = L["Add missing bundled community routes to MDT, including routes you previously deleted. Existing routes and your selection are preserved."],
    set = function() H:ImportBundledRoutes() end,
}

local roleTip = L["MDTHelper checks your group role first, then your specialization. If neither is known, the guide can still open."]
local filters = {
    Toggle("includeNonMythic", L["Include Non-Mythic Dungeons"],
        L["Mythic and Mythic+ are included by default. Enable this for Normal, Heroic, Timewalking and other dungeon difficulties."], UpdateFilters, true),
    Toggle("showAsTank", L["Show as Tank"], roleTip, UpdateFilters),
    Toggle("showAsHealer", L["Show as Healer"], roleTip, UpdateFilters),
    Toggle("showAsDPS", L["Show as DPS"], roleTip, UpdateFilters, true),
}

H.optionPages = {
    { name = L["Guide"], icon = "pin", rows = guide },
    { name = L["Map"], icon = "map", rows = map },
    { name = L["Tracking"], icon = "tracking", rows = tracking },
    { name = L["Filters"], icon = "settings", rows = filters },
}

------------------------------------------------------------------------
-- Native Settings canvas
------------------------------------------------------------------------
local canvas = CreateFrame("Frame")
canvas:SetSize(400, 416)
canvas:Hide()

local mark = canvas:CreateTexture(nil, "ARTWORK")
mark:SetSize(36, 36)
mark:SetPoint("TOPLEFT", 16, -14)
mark:SetTexture(H.IconTexture)
local heading = canvas:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
heading:SetPoint("TOPLEFT", mark, "TOPRIGHT", 10, 0)
heading:SetText("MDTHelper")
local subtitle = canvas:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
subtitle:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -4)
subtitle:SetText(L["Live route guide for MDT dungeon routes"])

local tabs, selected = {}, 1
local syncing = false
local function ShowPage(index)
    selected, syncing = index, true
    for i, tab in ipairs(tabs) do
        tab.page:SetShown(i == index)
        tab.line:SetShown(i == index)
        local color = i == index and UI.accent or { 0.82, 0.84, 0.90 }
        tab.icon:SetVertexColor(unpack(color))
        tab.label:SetTextColor(unpack(color))
        if i == index then
            local y = -4
            for _, control in ipairs(tab.controls) do
                local option = control.option
                local visible = not option.available or option.available()
                control:SetShown(visible)
                if visible then
                    control:SetPoint("TOPLEFT", 0, y)
                    control.refresh()
                    y = y - control:GetHeight() - 3
                end
            end
        end
    end
    syncing = false
end

function H:RefreshNativeSettings()
    if canvas:IsShown() then ShowPage(selected) end
end

function H:RefreshSettings()
    self:RefreshNativeSettings()
    if self.RefreshEllesmere then self:RefreshEllesmere() end
end

local function Tooltip(widget, opt)
    if not opt.tip then return end
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(opt.label)
        GameTooltip:AddLine(opt.tip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function MakeRow(page, opt)
    local row = CreateFrame("Frame", nil, page)
    row:SetSize(362, 27)
    row.option = opt
    if opt.kind == "toggle" then
        local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        cb:SetSize(26, 26)
        cb:SetPoint("TOPLEFT", -3, 0)
        cb:SetHitRectInsets(0, -330, 0, 0)
        local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 6, 0)
        text:SetText(opt.label)
        if opt.inlineHelp then
            row:SetHeight(78)
            local help = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            help:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -6)
            help:SetWidth(330)
            help:SetJustifyH("LEFT")
            help:SetTextColor(0.76, 0.79, 0.85)
            help:SetText(opt.tip)
        end
        cb:SetScript("OnClick", function(self)
            opt.set(self:GetChecked())
            if H.RefreshEllesmere then H:RefreshEllesmere() end
        end)
        Tooltip(cb, opt)
        row.refresh = function() cb:SetChecked(opt.get()) end
    elseif opt.kind == "button" then
        local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btn:SetSize(216, 24)
        btn:SetPoint("LEFT")
        btn:SetText(opt.label)
        btn:SetScript("OnClick", function() opt.set(); ShowPage(selected) end)
        Tooltip(btn, opt)
        row.refresh = function() end
    elseif opt.kind == "slider" then
        row:SetHeight(42)
        local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("TOPLEFT", 0, -4)
        label:SetText(opt.label)
        local value = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        value:SetPoint("TOPRIGHT", -4, -4)
        local slider = CreateFrame("Slider", nil, row, "OptionsSliderTemplate")
        slider:SetSize(358, 17)
        slider:SetPoint("BOTTOMLEFT", 0, 1)
        slider:SetMinMaxValues(opt.low, opt.high)
        slider:SetValueStep(opt.step)
        slider:SetObeyStepOnDrag(true)
        slider.Low:SetText("")
        slider.High:SetText("")
        slider.Text:SetText("")
        local function Format(v) value:SetText(math.floor(v + 0.5) .. opt.suffix) end
        slider:SetScript("OnValueChanged", function(_, v)
            if syncing then return end
            opt.set(v)
            Format(v)
        end)
        Tooltip(slider, opt)
        row.refresh = function()
            local v = opt.get()
            slider:SetValue(v)
            Format(v)
        end
    elseif opt.kind == "choice" then
        local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("LEFT")
        label:SetText(opt.label)
        local choices = {}
        for i, key in ipairs(opt.order) do
            local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            btn:SetSize(59, 23)
            btn:SetPoint("LEFT", 118 + (i-1)*60, 0)
            btn:SetText(opt.values[key])
            btn.indicator = btn:CreateTexture(nil, "OVERLAY")
            btn.indicator:SetSize(38, 2)
            btn.indicator:SetPoint("BOTTOM", 0, 1)
            UI.OnTheme(function() btn.indicator:SetColorTexture(unpack(UI.accent)) end)
            btn:SetScript("OnClick", function() opt.set(key); row.refresh() end)
            Tooltip(btn, opt)
            choices[key] = btn
        end
        row.refresh = function()
            local current = opt.get()
            for key, btn in pairs(choices) do
                btn:SetEnabled(key ~= current)
                btn.indicator:SetShown(key == current)
            end
        end
    end
    return row
end

local tabStep = math.floor((canvas:GetWidth() - 32) / #H.optionPages)
for index, spec in ipairs(H.optionPages) do
    local tab = CreateFrame("Button", nil, canvas)
    tab:SetSize(tabStep - 2, 28)
    tab:SetPoint("TOPLEFT", 16 + (index - 1)*tabStep, -62)
    tab.icon = UI.Glyph(tab, spec.icon, 16)
    tab.icon:ClearAllPoints()
    tab.icon:SetPoint("LEFT", 5, 0)
    tab.label = tab:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    tab.label:SetPoint("LEFT", tab.icon, "RIGHT", 4, 0)
    tab.label:SetPoint("RIGHT", -2, 0)
    tab.label:SetJustifyH("LEFT")
    tab.label:SetWordWrap(false)
    tab.label:SetText(spec.name)
    tab.line = tab:CreateTexture(nil, "OVERLAY")
    tab.line:SetSize(tab:GetWidth(), 2)
    tab.line:SetPoint("BOTTOM")
    tab:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    tab:GetHighlightTexture():SetAlpha(0.1)
    tab:SetScript("OnClick", function() ShowPage(index) end)
    tab.controls = {}
    tab.page = CreateFrame("Frame", nil, canvas)
    tab.page:SetPoint("TOPLEFT", 20, -96)
    tab.page:SetSize(364, 304)
    tab.page:Hide()
    for _, opt in ipairs(spec.rows) do tab.controls[#tab.controls + 1] = MakeRow(tab.page, opt) end
    tabs[index] = tab
end

UI.OnTheme(function()
    for _, tab in ipairs(tabs) do tab.line:SetColorTexture(unpack(UI.accent)) end
    if canvas:IsShown() then ShowPage(selected) end
end)
canvas.OnCommit = function() end
canvas.OnDefault = function() end
canvas.OnRefresh = function() ShowPage(selected) end
canvas:SetScript("OnShow", canvas.OnRefresh)
H.settingsCategory = Settings.RegisterCanvasLayoutCategory(canvas, "MDTHelper")
Settings.RegisterAddOnCategory(H.settingsCategory)

-- Only open a settings UI outside combat, even for launcher and slash clicks.
local deferred = CreateFrame("Frame")
function H:ToggleSettings(native)
    if InCombatLockdown() then
        if deferred.native == nil then print("|cff00ccffMDTHelper|r: " .. L["Settings will open after combat."]) end
        deferred.native = not not native
        deferred:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if not native and self.OpenEllesmere and self:OpenEllesmere() then return end
    Settings.OpenToCategory(self.settingsCategory:GetID())
end
deferred:SetScript("OnEvent", function(self, event)
    self:UnregisterEvent(event)
    local native = self.native
    self.native = nil
    H:ToggleSettings(native)
end)
