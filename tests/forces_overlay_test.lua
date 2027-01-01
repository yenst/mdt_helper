-- Run from the repository root with lua5.1 tests/forces_overlay_test.lua.
-- Load the real combat and scenario event handlers before the overlay.
local secret = setmetatable({}, {
    __tostring = function() error("read secret text") end,
    __mul = function() error("scaled a secret number") end,
})

local function newLabel()
    local label = {}
    function label:SetDrawLayer() end
    function label:SetFont() end
    function label:SetTextColor() end
    function label:Show() self.shown = true end
    function label:Hide() self.shown = false end
    function label:ClearAllPoints() self.point = nil end
    function label:SetPoint(...) self.point = { ... } end
    function label:SetFormattedText(fmt, value)
        if self.reject then error("unavailable format") end
        self.fmt, self.value = fmt, value
        if value ~= secret then self.rendered = string.format(fmt, value) end
    end
    return label
end

local function setup(opts)
    opts = opts or {}
    local s = { plates = {}, forces = {}, reads = {}, scans = 0, repaints = 0 }
    local frames = {}
    _G.CreateFrame = function()
        local f = { events = {} }
        function f:RegisterEvent(event) self.events[event] = true end
        function f:UnregisterEvent(event) self.events[event] = nil end
        function f:SetScript(_, fn) self.handler = fn end
        frames[#frames + 1] = f
        return f
    end
    function s:emit(event, token)
        for _, frame in ipairs(frames) do
            if frame.events[event] then frame:handler(event, token) end
        end
    end
    function s:plate(token)
        local plate = { unitToken = token, labels = {}, UnitFrame = { healthBar = {} } }
        function plate:GetUnit() return self.unitToken end
        function plate:IsForbidden() return self.forbidden end
        function plate:CreateFontString()
            local label = newLabel()
            self.labels[#self.labels + 1] = label
            return label
        end
        self.plates[token] = plate
        return plate
    end
    _G.MDTHelperDB = { autoAdvance = false }
    _G.GetLocale = function() return opts.locale or "enUS" end
    _G.GetBuildInfo = function() return nil, nil, nil, opts.build or 120107 end
    _G.SlashCmdList = {}
    _G.issecretvalue = function(value) return value == secret end
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
    _G.C_Timer = { NewTicker = function() error("unexpected periodic timer") end }
    _G.C_AddOns = { IsAddOnLoaded = function(name)
        return name == "EllesmereUINameplates" and opts.ellesmere
    end }
    _G.C_NamePlate = {
        GetNamePlates = function() s.scans = s.scans + 1; return s.plates end,
        GetNamePlateForUnit = function(unit) return s.plates[unit] end,
    }
    _G.C_Scenario = { GetStepInfo = function() return nil, nil, 1 end }
    _G.C_ScenarioInfo = {
        GetCriteriaInfo = function()
            return { isWeightedProgress = true, quantityString = tostring(s.gained or 0), totalQuantity = 1000 }
        end,
        GetUnitCriteriaProgressValues = function(token)
            s.reads[token] = (s.reads[token] or 0) + 1
            local data = s.forces[token]
            if data then return unpack(data) end
        end,
    }
    _G.Enum = { TooltipDataType = { Unit = 2 }, TooltipDataLineType = {
        UnitCriteriaProgress = opts.nativeTooltip and 50,
    } }
    _G.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) s.tooltipHook = fn end }
    _G.GameTooltip = { lines = 0 }
    function GameTooltip:GetName() return "GameTooltip" end
    function GameTooltip:NumLines() return self.lines end
    function GameTooltip:AddLine()
        self.lines = self.lines + 1
        self.left = newLabel()
        _G["GameTooltipTextLeft" .. self.lines] = self.left
    end
    function GameTooltip:Show() self.shown = true end

    local H = {}
    for _, file in ipairs({ "Locales", "Core", "ForcesOverlay" }) do
        assert(loadfile("MDTHelper/" .. file .. ".lua"))("MDTHelper", H)
    end
    H.HookMDTComm = function() end
    H.UpdateUI = function() s.repaints = s.repaints + 1 end
    s:emit("ADDON_LOADED", "MDTHelper")
    s:emit("PLAYER_LOGIN")
    H.activeDungeon = true
    return H, s
end

local function test(name, fn)
    fn()
    print("PASS " .. name)
end

test("EllesmereUI plates use the base frame even before Blizzard's UnitFrame is hidden", function()
    local H, s = setup({ ellesmere = true })
    local p = s:plate("nameplate1")
    s.forces.nameplate1 = { 25, 0.025, "2.5" }
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    local fs = p.labels[1]
    assert(fs.shown and fs.rendered == "2.5%" and fs.point[2] == p)
    p.UnitFrame = { GetAlpha = function() return 0 end, healthBar = {} }
    for _, position in ipairs({ "TOP", "RIGHT", "BOTTOM", "LEFT" }) do
        H.db.forcesPosition = position
        H:RefreshForcesOverlays()
        assert(fs.point[2] == p and fs.point[3] == position and #p.labels == 1)
    end
    for _ = 1, 50 do
        s:emit("PLAYER_TARGET_CHANGED")
        s:emit("UPDATE_MOUSEOVER_UNIT")
    end
    assert(s.scans == 4 and s.reads.nameplate1 == 5, "retargeting must not scan plates")
end)

test("signed gap adjusts for custom hitboxes on all four sides without allocating labels", function()
    local H, s = setup({ ellesmere = true })
    local p = s:plate("nameplate1")
    s.forces.nameplate1 = { 25, 0.025, "2.5" }
    for _, gap in ipairs({ 2, 0, -9, 15 }) do
        H.db.forcesOffset = gap
        for side, offset in pairs({ TOP = {0, gap}, BOTTOM = {0, -gap}, RIGHT = {gap, 0}, LEFT = {-gap, 0} }) do
            H.db.forcesPosition = side
            H:RefreshForcesOverlays()
            local point = p.labels[1].point
            assert(point[2] == p and point[3] == side and point[4] == offset[1] and point[5] == offset[2])
            assert(#p.labels == 1)
        end
    end
end)

test("visible health bars stay aligned and disabled or forbidden plates stay clean", function()
    local H, s = setup()
    local p = s:plate("nameplate41")
    local forbidden = s:plate("nameplate2")
    forbidden.forbidden = true
    s.forces.nameplate41 = { 12, 0.012, "1.2%" }
    H:RefreshForcesOverlays()
    local fs = p.labels[1]
    assert(fs.shown and fs.point[2] == p.UnitFrame.healthBar and fs.rendered == "1.2%")
    assert(not s.reads.nameplate2)
    p.UnitFrame.GetAlpha = function() return secret end
    H:RefreshForcesOverlays()
    assert(fs.point[2] == p)
    H.db.forcesOverlay = false
    H:RefreshForcesOverlays()
    assert(not fs.shown and not fs.point)
    H.db.forcesOverlay, H.db.enabled = true, false
    H:RefreshForcesOverlays()
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate41")
    assert(not fs.shown and s.scans == 2 and s.reads.nameplate41 == 2)
    H.db.enabled = true
    H:RefreshForcesOverlays()
    assert(fs.shown)
    H.activeDungeon = false
    H:RefreshForcesOverlays()
    assert(not fs.shown)
end)

test("token removal after API release and pooled nameplate reuse", function()
    local _, s = setup()
    local p = s:plate("nameplate1")
    s.forces.nameplate1 = { 15, 0.015 }
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    local fs = p.labels[1]
    assert(fs.shown and fs.rendered == "1.5%")
    s.plates.nameplate1 = nil
    s:emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    assert(not fs.shown)
    s.plates.nameplate1 = p
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    s.plates.nameplate1, s.plates.nameplate2, p.unitToken = nil, p, "nameplate2"
    s.forces.nameplate2 = { 20, 0.02 }
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate2")
    s:emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    assert(fs.shown and fs.rendered == "2.0%" and #p.labels == 1)
    local second = s:plate("nameplate2")
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate2")
    assert(not fs.shown and second.labels[1].shown)
    s:emit("PLAYER_LEAVING_WORLD")
    assert(not second.labels[1].shown)
end)

test("missing values get one criteria retry and a fresh pass on scenario changes", function()
    local _, s = setup()
    local p = s:plate("nameplate1")
    s:plate("nameplate2")
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate2")
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate3")
    local latePlate = s:plate("nameplate3")
    s.forces.nameplate3 = { 10, 0.01 }
    assert(#p.labels == 0)
    s.forces.nameplate1 = { 2, 0.002, "0.2" }
    s:emit("SCENARIO_CRITERIA_UPDATE")
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(p.labels[1].shown and s.reads.nameplate1 == 2 and s.reads.nameplate2 == 2)
    assert(latePlate.labels[1].shown and s.reads.nameplate3 == 1)
    s.forces.nameplate1 = nil
    s:emit("SCENARIO_UPDATE")
    assert(not p.labels[1].shown)
    s:emit("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(s.reads.nameplate1 == 3, "removed tokens must not retry")
end)

test("secret text is handed straight to the client and missing data clears stale labels", function()
    local H, s = setup()
    local p = s:plate("nameplate1")
    s.forces.nameplate1 = { secret, secret, secret }
    assert(H:GetUnitForcesInfo("nameplate1") == nil)
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    local fs = p.labels[1]
    assert(fs.shown and fs.value == secret and fs.fmt == "%s%%")
    s.forces.nameplate1 = { secret, secret }
    H:RefreshForcesOverlays()
    assert(not fs.shown)
    s.forces.nameplate1 = { 25, 0.025 }
    local count, percent = H:GetUnitForcesInfo("nameplate1")
    assert(count == 25 and percent == 2.5)
    fs.reject = true
    H:RefreshForcesOverlays()
    assert(not fs.shown)
    fs.reject = false
    H:RefreshForcesOverlays()
    assert(fs.shown and fs.rendered == "2.5%")
    C_ScenarioInfo.GetUnitCriteriaProgressValues = nil
    H:RefreshForcesOverlays()
    assert(not fs.shown)
end)

test("legacy tooltip respects locale, native progress and addon visibility", function()
    local H, s = setup({ locale = "zhCN", build = 120005 })
    s.forces.mouseover = { 5, 0.5 }
    s.tooltipHook({})
    H.db.enabled = false
    s.tooltipHook(GameTooltip)
    assert(GameTooltip.lines == 0)
    H.db.enabled = true
    s.tooltipHook(GameTooltip)
    assert(GameTooltip.shown and GameTooltip.left.rendered == "|cFF33FF99敌方部队：|r 0.50%")
    s.forces.mouseover = { secret, secret, secret }
    s.tooltipHook(GameTooltip)
    assert(GameTooltip.left.value == secret and GameTooltip.left.fmt == "|cFF33FF99敌方部队：|r %s%%")
    local _, modern = setup({ nativeTooltip = true })
    assert(not modern.tooltipHook, "Blizzard already has a forces line")
end)

test("live combat deltas stay independent of nameplates and clear at combat or key end", function()
    local H, s = setup()
    H.db.forcesOverlay = false
    H.totalForcesGained, H.totalForcesRequired = 100, 1000
    s:emit("PLAYER_REGEN_DISABLED")
    s.gained = 125
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.livePullPercent == 2.5 and H.livePullValue == 25)
    local paints = s.repaints
    s:emit("PLAYER_REGEN_ENABLED")
    assert(H.livePullPercent == 0 and H.livePullValue == 0 and s.repaints > paints)
    H.db.forcesOverlay = true
    local p = s:plate("nameplate1")
    s.forces.nameplate1 = { 20, 0.02 }
    s:emit("NAME_PLATE_UNIT_ADDED", "nameplate1")
    s:emit("PLAYER_REGEN_DISABLED")
    s.gained = 145
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.livePullPercent == 2 and H.livePullValue == 20)
    s:emit("CHALLENGE_MODE_COMPLETED")
    assert(H.livePullPercent == 0 and H.livePullValue == 0 and not p.labels[1].shown)
    s:emit("CHALLENGE_MODE_START")
    assert(p.labels[1].shown)
    s:emit("CHALLENGE_MODE_RESET")
    assert(not p.labels[1].shown)
end)
