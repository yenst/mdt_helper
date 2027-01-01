local H = MDTHelper
local L = H.L

local issecretvalue = issecretvalue or function() return false end

------------------------------------------------------------------------
-- Get raw forces values for a unit token (12.0.5+ API)
-- Returns rawValue, rawPercent, rawPercentText or nil. Values may be SECRET — do NOT
-- call tonumber/tostring on them. Use SetFormattedText for display.
------------------------------------------------------------------------
local function GetRawForces(unitToken)
    if issecretvalue(unitToken) or not unitToken then return nil end
    if not C_ScenarioInfo or not C_ScenarioInfo.GetUnitCriteriaProgressValues then return nil end
    local ok, value, percent, percentText = pcall(C_ScenarioInfo.GetUnitCriteriaProgressValues, unitToken)
    if not ok then return nil end
    return value, percent, percentText
end

-- From 12.0.7 onward the numeric API uses [0, 1]. Keep supporting older
-- percentage-point values as well, including sub-1% mobs on older builds.
local normalized = not GetBuildInfo or (select(4, GetBuildInfo()) or 120007) >= 120007
local function PercentagePoints(percent)
    if normalized and percent <= 1 then return percent * 100 end
    return percent
end

-- Non-secret version for calculations (returns nil if values are secret)
function H:GetUnitForcesInfo(unitToken)
    local value, percent = GetRawForces(unitToken)
    if issecretvalue(value) or issecretvalue(percent) then return nil end
    if value == nil or percent == nil then return nil end
    value = tonumber(value) or 0
    percent = tonumber(percent) or 0
    if value <= 0 and percent <= 0 then return nil end
    return value, PercentagePoints(percent)
end

-- The third return is already localized and scaled, without a percent sign.
-- Send secret text straight to SetFormattedText. Never scale a secret number
-- if an older API or another addon omitted the display string.
local function DisplayValue(unit, tooltip)
    local _, pct, text = GetRawForces(unit)
    local fmt = tooltip and L["|cFF33FF99Forces:|r %s"] or "%s"
    if issecretvalue(text) then return fmt .. "%%", text end
    if type(text) == "string" and text ~= "" then
        if not text:find("%", 1, true) then fmt = fmt .. "%%" end
        return fmt, text
    end
    if issecretvalue(pct) or type(pct) ~= "number" then return end
    return tooltip and L["|cFF33FF99Forces:|r %.2f%%"] or "%.1f%%", PercentagePoints(pct)
end

------------------------------------------------------------------------
-- Runtime state
------------------------------------------------------------------------
H.livePullPercent = 0
H.livePullValue = 0

------------------------------------------------------------------------
-- Nameplate overlay using SetFormattedText (works with secret values)
------------------------------------------------------------------------
local overlays = {} -- one label per base plate, independent of pooled UnitFrames
local active = {}   -- [unit token] = overlay, even after the API releases the unit
local pending = {}  -- units added before the scenario has supplied their values
local ellesmerePlates

local function ShouldShowForces()
    if not H.db or not H.db.enabled or not H.db.forcesOverlay then return false end
    if H.db.forcesTestMode then return true end
    return H.activeDungeon and not H.keyCompleted
end

local function HideOverlay(unit)
    pending[unit] = nil
    local overlay = active[unit]
    if not overlay then return end
    active[unit] = nil
    overlay.unit = nil
    overlay.text:Hide()
    overlay.text:ClearAllPoints()
end

local function HideAllOverlays()
    for unit in pairs(active) do HideOverlay(unit) end
    wipe(pending)
end

local function PlateAnchor(nameplate)
    -- EllesmereUI hides Blizzard's UnitFrame and parks its health bar
    -- offscreen. Stay on the base plate even if EUI handles the event later.
    if ellesmerePlates then return nameplate end
    local uf = nameplate.unitFrame or nameplate.UnitFrame
    if not uf or (uf.IsForbidden and uf:IsForbidden()) then return nameplate end
    local bar = uf.healthBar
    if not bar or (bar.IsForbidden and bar:IsForbidden()) then return nameplate end
    local alpha = uf.GetAlpha and uf:GetAlpha()
    if issecretvalue(alpha) or alpha == 0 then return nameplate end
    return bar
end

local function ShowOverlay(nameplate, unit, retry)
    if issecretvalue(unit) or not unit then return end
    HideOverlay(unit)
    if not nameplate then
        if not retry then pending[unit] = true end
        return
    end
    if nameplate.IsForbidden and nameplate:IsForbidden() then return end
    local overlay = overlays[nameplate]
    if overlay and overlay.unit then HideOverlay(overlay.unit) end
    local fmt, value = DisplayValue(unit)
    if not fmt then
        if not retry then pending[unit] = true end
        return
    end

    if not overlay then
        local label = nameplate:CreateFontString(nil, "OVERLAY")
        label:SetDrawLayer("OVERLAY", 7)
        label:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE")
        label:SetTextColor(0.2, 1.0, 0.6, 1.0)
        overlay = { text = label }
        overlays[nameplate] = overlay
    end
    local fs = overlay.text
    if not pcall(fs.SetFormattedText, fs, fmt, value) then
        fs:Hide()
        return
    end
    local anchor = PlateAnchor(nameplate)
    local pos = H.db.forcesPosition or "RIGHT"
    -- EUI can size its click target independently from the painted bar.
    -- Keep the public plate anchor and let the user adjust the visual gap.
    local gap = H.db.forcesOffset or 2
    if pos == "BOTTOM" then
        fs:SetPoint("TOP", anchor, "BOTTOM", 0, -gap)
    elseif pos == "LEFT" then
        fs:SetPoint("RIGHT", anchor, "LEFT", -gap, 0)
    elseif pos == "RIGHT" then
        fs:SetPoint("LEFT", anchor, "RIGHT", gap, 0)
    else -- TOP
        fs:SetPoint("BOTTOM", anchor, "TOP", 0, gap)
    end

    active[unit], overlay.unit = overlay, unit
    fs:Show()
end

-- Called on instance, scenario and settings changes. A target or mouseover
-- change doesn't alter an enemy's contribution, so it needs no scan.
function H:RefreshForcesOverlays()
    HideAllOverlays()
    if not ShouldShowForces() or not C_NamePlate or not C_NamePlate.GetNamePlates then return end
    for _, plate in pairs(C_NamePlate.GetNamePlates()) do
        if not (plate.IsForbidden and plate:IsForbidden()) then
            local unit
            if plate.GetUnit then unit = plate:GetUnit() else unit = plate.namePlateUnitToken end
            ShowOverlay(plate, unit)
        end
    end
end

------------------------------------------------------------------------
-- Tooltip: show forces % on mouseover
------------------------------------------------------------------------
local function InitTooltip()
    if not TooltipDataProcessor or not TooltipDataProcessor.AddTooltipPostCall then return end
    -- Since 12.1.5 Blizzard adds its own enemy forces line.
    if Enum.TooltipDataLineType and Enum.TooltipDataLineType.UnitCriteriaProgress then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
        if not H.db or not H.db.enabled or not H.db.forcesTooltip then return end
        if not H.activeDungeon then return end
        -- Only decorate the mouseover tooltip; other addons' tooltips may be unnamed.
        if tooltip ~= GameTooltip then return end
        local tooltipName = tooltip:GetName()
        if not tooltipName then return end
        local fmt, value = DisplayValue("mouseover", true)
        if not fmt then return end
        tooltip:AddLine(" ")
        local n = tooltip:NumLines()
        local textLeft = _G[tooltipName .. "TextLeft" .. n]
        if textLeft and pcall(textLeft.SetFormattedText, textLeft, fmt, value) then tooltip:Show() end
    end)
end

------------------------------------------------------------------------
-- Core records the forces count at combat start. Only the scenario delta
-- is safe to use here, since individual mob values can be secret.
------------------------------------------------------------------------
function H:ScanPullForces()
    if not self.activeDungeon then return 0, 0 end
    local gained = self.totalForcesGained or 0
    local snapshot = self.combatForcesSnapshot or 0
    local needed = self.totalForcesRequired or 0
    local delta = math.max(0, gained - snapshot)
    local deltaPct = needed > 0 and (delta / needed * 100) or 0
    return deltaPct, delta
end

------------------------------------------------------------------------
-- Diagnostic refresh
------------------------------------------------------------------------
function H:ForcesRefresh()
    print("|cff00ccffMDTHelper|r: --- Forces Refresh ---")
    print("  ShouldShow: " .. tostring(ShouldShowForces()))
    self:RefreshForcesOverlays()
    local shown = 0
    for _ in pairs(active) do shown = shown + 1 end
    print("  Overlays shown: " .. shown)
    print("  --- End ---")
end

------------------------------------------------------------------------
-- Event-driven updates
------------------------------------------------------------------------
local function UpdateUnit(unit, retry)
    if not ShouldShowForces() or issecretvalue(unit) or not unit then return end
    if C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        ShowOverlay(C_NamePlate.GetNamePlateForUnit(unit), unit, retry)
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, unit)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        ellesmerePlates = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUINameplates")
        self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
        self:RegisterEvent("SCENARIO_UPDATE")
        self:RegisterEvent("SCENARIO_CRITERIA_UPDATE")
        self:RegisterEvent("CHALLENGE_MODE_START")
        self:RegisterEvent("CHALLENGE_MODE_RESET")
        self:RegisterEvent("CHALLENGE_MODE_COMPLETED")
        self:RegisterEvent("PLAYER_LEAVING_WORLD")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        InitTooltip()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        UpdateUnit(unit)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if not issecretvalue(unit) and unit then HideOverlay(unit) end
    elseif event == "SCENARIO_UPDATE" or event == "CHALLENGE_MODE_START" then
        H:RefreshForcesOverlays()
    elseif event == "SCENARIO_CRITERIA_UPDATE" then
        -- Core receives this event first. Its deferred guide repaint uses
        -- these counters, so live progress needs no polling or extra redraw.
        if H.activeDungeon and H.inCombat and not H.keyCompleted then
            H.livePullPercent, H.livePullValue = H:ScanPullForces()
        end
        -- Retry once. Friends and other non-contributors can stay empty
        -- for the rest of the key without being queried on every kill.
        for token in pairs(pending) do UpdateUnit(token, true) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if H.livePullPercent ~= 0 or H.livePullValue ~= 0 then
            H.livePullPercent, H.livePullValue = 0, 0
            if H.UpdateUI then H:UpdateUI() end
        end
    elseif event == "PLAYER_LEAVING_WORLD" or event == "CHALLENGE_MODE_RESET"
        or event == "CHALLENGE_MODE_COMPLETED" then
        HideAllOverlays()
    end
end)
