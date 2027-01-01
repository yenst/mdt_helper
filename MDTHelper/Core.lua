local AddonName, NS = ...
local L = NS.L

-- Keybinding display names (must be globals for Blizzard Key Bindings UI)
BINDING_HEADER_MDTHELPER = "MDT Helper"
BINDING_NAME_MDTHELPER_NEXT_PULL = L["Next Pull"]
BINDING_NAME_MDTHELPER_PREV_PULL = L["Previous Pull"]

local H = NS

-- MDT 6.2 split its route UI/data into a load-on-demand addon and removed the
-- old global `MDT` table. Keep the legacy path, but use the public API and the
-- rendered MDT frame as a compatibility bridge on newer versions.
local function GetLegacyMDT()
    return rawget(_G, "MDT")
end

function H:GetMDTAPI()
    return GetLegacyMDT() or rawget(_G, "MythicDungeonToolsAPI")
end

function H:GetMDTDB()
    local api = self:GetMDTAPI()
    if not api or not api.GetDB then return nil end
    local ok, db = pcall(api.GetDB, api)
    return ok and db or nil
end

function H:GetCurrentMDTPreset()
    local legacy = GetLegacyMDT()
    if legacy and legacy.GetCurrentPreset then
        local ok, preset = pcall(legacy.GetCurrentPreset, legacy)
        return ok and preset or nil
    end

    local db = self:GetMDTDB()
    if not db or not db.currentDungeonIdx or not db.currentPreset or not db.presets then return nil end
    local dungeonPresets = db.presets[db.currentDungeonIdx]
    local presetIdx = db.currentPreset[db.currentDungeonIdx]
    return dungeonPresets and presetIdx and dungeonPresets[presetIdx] or nil
end

function H:IsModernMDT()
    return not GetLegacyMDT() and rawget(_G, "MythicDungeonToolsAPI") ~= nil
end

-- MDT 6.3.10 replaced its AceGUI side panel (PresetDropDown, newPullButtons)
-- with its own UI kit. Kit controls are frames that keep their spec, including
-- a stable `id` and the player callbacks, in `kitProps`.
local function FindKitControl(parent, id, depth)
    if not parent or not parent.GetChildren or depth > 8 then return nil end
    for _, child in ipairs({ parent:GetChildren() }) do
        local props = child.kitProps
        if type(props) == "table" and props.id == id then return child end
        local found = FindKitControl(child, id, depth + 1)
        if found then return found end
    end
    return nil
end

function H:GetModernKitControl(id)
    local frame = rawget(_G, "MDTFrame")
    if not frame or not frame.sidePanel then return nil end
    return FindKitControl(frame.sidePanel, id, 1)
end

-- MDT 6.2 to 6.3.9 only.
local function GetModernPresetDropdown()
    local frame = rawget(_G, "MDTFrame")
    local group = frame and frame.sidePanel and frame.sidePanel.WidgetGroup
    return group and group.PresetDropDown
end

function H:CanSelectModernPreset()
    local routes = self:GetModernKitControl("routes")
    if routes and routes.Emit then return true end
    local dropdown = GetModernPresetDropdown()
    return dropdown ~= nil and dropdown.Fire ~= nil
end

-- Select (or re-select, to redraw) a preset of MDT's current dungeon through
-- the callback a player click uses. MDT then redraws its map and pull list.
function H:SelectModernPreset(presetIdx)
    local routes = self:GetModernKitControl("routes")
    if routes and routes.Emit then
        routes:Emit("onActivate", { idx = presetIdx }, presetIdx)
        return true
    end
    local dropdown = GetModernPresetDropdown()
    if not dropdown or not dropdown.Fire then return false end
    if dropdown.SetValue then dropdown:SetValue(presetIdx) end
    dropdown:Fire("OnValueChanged", presetIdx)
    return true
end

-- Show presets added to MDT's DB in its route list without changing the
-- selection or redrawing the route.
function H:RefreshModernPresetList()
    local search = self:GetModernKitControl("routeSearch")
    if search and search.Emit then
        -- The search box's change callback rebuilds the route list from the DB.
        search:Emit("onChange", search.GetValue and search:GetValue() or "", search)
        return
    end

    local legacy = GetLegacyMDT()
    local frame = rawget(_G, "MDTFrame") or (legacy and legacy.main_frame)
    local group = frame and frame.sidePanel and frame.sidePanel.WidgetGroup
    local dropdown = group and group.PresetDropDown
    local db = self:GetMDTDB()
    local presets = db and db.presets and db.presets[db.currentDungeonIdx]
    if not dropdown or not presets then return end
    local labels = {}
    for idx, preset in pairs(presets) do labels[idx] = preset.text end
    if dropdown.SetList then dropdown:SetList(labels) end
    -- Updating the labels must not fire a selection callback or reset a run.
    if dropdown.SetValue then dropdown:SetValue(db.currentPreset[db.currentDungeonIdx]) end
end

local MDT2_PREFIX = "!~MDT2~"
local UID_CHARACTERS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()"

-- MDT 6.2 keeps its serializer in the private, load-on-demand UI addon. The
-- wire format itself uses public WoW APIs, so mirror it here for sharing and
-- copying without reaching into MDT's private addon table.
function H:EncodeMDTPreset(preset, fromChat)
    local legacy = GetLegacyMDT()
    if legacy and legacy.TableToString then
        local ok, encoded = pcall(legacy.TableToString, legacy, preset, fromChat, 5)
        return ok and encoded or nil
    end

    if type(preset) ~= "table" or not C_EncodingUtil or not Enum
        or not Enum.CompressionMethod or not Enum.CompressionMethod.Deflate then
        return nil
    end
    local ok, encoded = pcall(function()
        local serialized = C_EncodingUtil.SerializeCBOR(preset)
        local compressed = C_EncodingUtil.CompressString(serialized, Enum.CompressionMethod.Deflate)
        return MDT2_PREFIX .. C_EncodingUtil.EncodeBase64(compressed)
    end)
    return ok and encoded or nil
end

function H:DecodeMDTPreset(encoded, printable)
    local legacy = GetLegacyMDT()
    if legacy and legacy.StringToTable then
        local ok, preset = pcall(legacy.StringToTable, legacy, encoded, not not printable)
        return ok and type(preset) == "table" and preset or nil
    end

    if type(encoded) ~= "string" or encoded:sub(1, #MDT2_PREFIX) ~= MDT2_PREFIX
        or not C_EncodingUtil or not Enum or not Enum.CompressionMethod then
        return nil
    end
    local ok, preset = pcall(function()
        local decoded = C_EncodingUtil.DecodeBase64(encoded:sub(#MDT2_PREFIX + 1))
        if not decoded then return nil end
        local decompressed = C_EncodingUtil.DecompressString(decoded, Enum.CompressionMethod.Deflate)
        if not decompressed then return nil end
        return C_EncodingUtil.DeserializeCBOR(decompressed)
    end)
    return ok and type(preset) == "table" and preset or nil
end

function H:EnsureMDTPresetUID(preset)
    if type(preset) ~= "table" or preset.uid then return end
    local legacy = GetLegacyMDT()
    if legacy and legacy.SetUniqueID then
        pcall(legacy.SetUniqueID, legacy, preset)
        return
    end

    local db = self:GetMDTDB()
    for _ = 1, 100 do
        local chars = {}
        for i = 1, 11 do
            local idx = math.random(1, #UID_CHARACTERS)
            chars[i] = UID_CHARACTERS:sub(idx, idx)
        end
        local candidate = table.concat(chars)
        local inUse = false
        if db and db.presets then
            for _, dungeonPresets in pairs(db.presets) do
                for _, existing in pairs(dungeonPresets) do
                    if type(existing) == "table" and existing.uid == candidate then
                        inUse = true
                        break
                    end
                end
                if inUse then break end
            end
        end
        if not inUse then
            preset.uid = candidate
            return
        end
    end
end

local function IsSecret(value)
    return issecretvalue and issecretvalue(value)
end

local function NormalizeDungeonName(name)
    if IsSecret(name) or type(name) ~= "string" then return nil end
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    -- Dungeon titles sometimes differ only in apostrophe placement or style.
    name = name:gsub("'", ""):gsub("’", "")
    return name ~= "" and name:lower() or nil
end

-- Modern MDT exposes its loaded dungeon indices through the sublevel table.
-- Older builds only support probing GetDungeonName by index.
local function ModernDungeonIndices(api)
    local indices = {}
    if api.GetDungeonSublevels then
        local ok, levels = pcall(api.GetDungeonSublevels, api)
        if ok and type(levels) == "table" then
            for idx, floors in pairs(levels) do
                if type(idx) == "number" and type(floors) == "table" then
                    indices[#indices + 1] = idx
                end
            end
            table.sort(indices)
        elseif C_AddOns and C_AddOns.IsAddOnLoaded and not C_AddOns.IsAddOnLoaded("MythicDungeonTools_UI") then
            -- GetDungeonName would retry loading the disabled UI on every call.
            return indices
        end
    end
    if #indices == 0 then
        for idx = 1, 200 do indices[idx] = idx end
    end
    return indices
end

-- MDT's modern public API does not expose its zone-to-dungeon table. Resolve
-- the current instance by matching Blizzard's localized instance/challenge
-- name to MDT's localized dungeon names instead.
function H:GetModernInstanceDungeonIdx()
    local api = self:GetMDTAPI()
    if not api or not api.GetDungeonName then return nil end

    local instanceName, instanceType = GetInstanceInfo()
    local instance = instanceType == "party" and NormalizeDungeonName(instanceName)
    local challenge

    if C_ChallengeMode and C_ChallengeMode.GetActiveChallengeMapID
        and C_ChallengeMode.GetMapUIInfo then
        local ok, mapID = pcall(C_ChallengeMode.GetActiveChallengeMapID)
        if ok and not IsSecret(mapID) and mapID then
            local infoOK, challengeName = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
            if infoOK then challenge = NormalizeDungeonName(challengeName) end
        end
    end

    if not instance and not challenge then return nil end
    local fallback
    for _, idx in ipairs(ModernDungeonIndices(api)) do
        local ok, name = pcall(api.GetDungeonName, api, idx)
        local normalized = ok and NormalizeDungeonName(name)
        if normalized and normalized == challenge then return idx end
        if normalized and normalized == instance and not fallback then
            if not challenge then return idx end
            fallback = idx
        end
    end
    return fallback
end

-- MDT 6.3.10+ keeps a summary of every pull, including rows scrolled out of
-- view, on its kit pull list. Each portrait carries the enemy's MDT data.
local function GetModernPullItems()
    local list = H:GetModernKitControl("pulls")
    local items = list and list.kitProps.items
    return type(items) == "table" and items or nil
end

local function ModernRouteFrameReady(expectedDungeonIdx)
    local frame = rawget(_G, "MDTFrame")
    if not frame or not frame.sidePanel then return false end
    local pullItems = GetModernPullItems()
    local pullButtons = frame.sidePanel.newPullButtons
    if not pullItems and not pullButtons then return false end

    local db = H:GetMDTDB()
    local preset = H:GetCurrentMDTPreset()
    -- MDT's <New Preset> sentinel has value = 0.
    local pulls = preset and type(preset.value) == "table" and preset.value.pulls
    if not db or type(pulls) ~= "table" then return false end
    if expectedDungeonIdx and db.currentDungeonIdx ~= expectedDungeonIdx then return false end

    for pullIdx, pull in ipairs(pulls) do
        if type(pull) ~= "table" then return false end
        local hasEnemies = false
        for enemyIdx, clones in pairs(pull) do
            if enemyIdx ~= "color" and type(clones) == "table" and next(clones) then
                hasEnemies = true
                break
            end
        end
        if pullItems then
            local item = pullItems[pullIdx]
            if not item or item.kind ~= "pull" then return false end
            if hasEnemies and (type(item.portraits) ~= "table" or not item.portraits[1]) then return false end
        elseif hasEnemies then
            local button = pullButtons[pullIdx]
            if not button or not button.enemyPortraits then return false end
            local hasPortraitData = false
            for _, portrait in pairs(button.enemyPortraits) do
                if portrait.enemyData and (not portrait.IsShown or portrait:IsShown()) then
                    hasPortraitData = true
                    break
                end
            end
            if not hasPortraitData then return false end
        end
    end
    return true
end

-- MDT 6.2's public API cannot select a dungeon directly. Its visible dungeon
-- buttons do have public frame scripts, so use the same click path a player
-- would use. This also bypasses MDT:CheckCurrentZone intentionally doing
-- nothing while C_ChallengeMode.IsChallengeModeActive() is true.
local function SelectModernDungeon(dungeonIdx)
    if not dungeonIdx then return true, false end
    local db = H:GetMDTDB()
    if not db then return false, false end

    local mdtFrame = rawget(_G, "MDTFrame")
    if not mdtFrame then
        local changed = db.currentDungeonIdx ~= dungeonIdx
        db.currentDungeonIdx = dungeonIdx
        return true, changed
    end

    for idx = 1, 40 do
        local button = rawget(_G, "MDTDungeonButton" .. idx)
        if button and button.dungeonIdx == dungeonIdx then
            if db.currentDungeonIdx == dungeonIdx then return true, false end
            local onClick = button.GetScript and button:GetScript("OnClick")
            if not onClick then return false, false end
            local ok = pcall(onClick, button, "LeftButton")
            return ok and db.currentDungeonIdx == dungeonIdx, ok
        end
    end

    return db.currentDungeonIdx == dungeonIdx, false
end

local function FinishModernMDTLoad()
    local mdtFrame = rawget(_G, "MDTFrame")
    if mdtFrame and H._modernLoadAlpha then
        if mdtFrame:IsShown() then mdtFrame:Hide() end
        mdtFrame:SetAlpha(H._modernLoadAlpha)
    end
    H._modernLoadAlpha = nil
    H._modernMDTLoading = nil
end

function H:CancelModernMDTLoad(expectedDungeonIdx)
    self._modernExpectedDungeonIdx = expectedDungeonIdx
    if not self._modernMDTLoading then return end
    self._modernMDTLoadGeneration = (self._modernMDTLoadGeneration or 0) + 1
    FinishModernMDTLoad()
end

-- A role filter can temporarily hide the current run. Its route, progress
-- and map preference still belong to this instance until the player leaves.
local pausedRun
local function HasRun()
    return H.activeDungeon or pausedRun ~= nil
end

-- MDT's route-change callback covers switching presets. Edits and floor
-- changes within the same preset are visible when the planner closes.
local function ShouldRefreshPlanner()
    if H._modernMDTLoading then return false end
    -- Don't adopt a planner selection when we couldn't identify the dungeon.
    if H._lastInstanceID and not (H._modernExpectedDungeonIdx or H.dungeonIdx) then return false end
    return HasRun() or (H.db.enabled and H.db.mapPopout)
end

local function PlannerChanged()
    if not ShouldRefreshPlanner() then return end
    if pausedRun and not H.db.mapPopout then
        pausedRun.refreshRoute = true
    else
        H:BuildRoute()
    end
end

local function HookPlannerFrame(frame)
    if not frame or not frame.HookScript or H._hookedMDTFrame == frame then return end
    H._hookedMDTFrame = frame
    frame:HookScript("OnShow", function()
        if H._modernLoadAlpha then
            C_Timer.After(0, function()
                if H._modernLoadAlpha and frame:IsShown() then frame:Hide() end
            end)
        end
    end)
    frame:HookScript("OnHide", function()
        if not ShouldRefreshPlanner() then return end
        local instance = H._lastInstanceID
        C_Timer.After(0.2, function()
            if H._lastInstanceID == instance and not frame:IsShown() then PlannerChanged() end
        end)
    end)
end

function H:EnsureModernMDTReady(forceRefresh, expectedDungeonIdx)
    if not self:IsModernMDT() then return true end
    if self.SeedBundledRoutes then self:SeedBundledRoutes() end
    if expectedDungeonIdx ~= self._modernExpectedDungeonIdx then
        self._modernExpectedDungeonIdx = expectedDungeonIdx
        self._modernMDTSettlePolls = 0
    end

    local selected, changed = SelectModernDungeon(expectedDungeonIdx)
    if selected and forceRefresh and self.SelectBundledRoute then
        local _, presetChanged = self:SelectBundledRoute(expectedDungeonIdx)
        changed = changed or presetChanged
    end
    if changed then self._modernMDTSettlePolls = 0 end
    if selected and ModernRouteFrameReady(expectedDungeonIdx) and not forceRefresh then
        HookPlannerFrame(rawget(_G, "MDTFrame"))
        if self.SeedBundledRoutes then self:SeedBundledRoutes() end
        self:HookModernPresetChanges()
        return true
    end
    if self._modernMDTLoading then return false end

    local api = self:GetMDTAPI()
    if not api or not api.ShowInterface then return false end
    self._modernMDTLoading = true
    self._modernMDTPollCount = 0
    self._modernMDTSettlePolls = 0
    self._modernMDTLoadGeneration = (self._modernMDTLoadGeneration or 0) + 1
    local loadGeneration = self._modernMDTLoadGeneration
    local existingFrame = rawget(_G, "MDTFrame")
    -- Only hide the planner if we opened it. A player already editing MDT
    -- should keep their window and its current opacity throughout loading.
    if not existingFrame or not existingFrame:IsShown() then
        self._modernLoadAlpha = existingFrame and existingFrame.GetAlpha and existingFrame:GetAlpha() or 1
        if existingFrame then existingFrame:SetAlpha(0) end
        pcall(api.ShowInterface, api, true)
    end

    local function PollMDT()
        if self._modernMDTLoadGeneration ~= loadGeneration then return end
        self._modernMDTPollCount = self._modernMDTPollCount + 1
        local mdtFrame = rawget(_G, "MDTFrame")
        if mdtFrame and self._modernLoadAlpha and self._hookedMDTFrame ~= mdtFrame then
            mdtFrame:SetAlpha(0)
        end
        HookPlannerFrame(mdtFrame)
        self:HookModernPresetChanges()
        local spinner = rawget(_G, "MDTInitSpinner")
        if spinner and self._modernLoadAlpha then spinner:Hide() end

        local dungeonSelected, selectionChanged = SelectModernDungeon(self._modernExpectedDungeonIdx)
        if dungeonSelected and forceRefresh and self.SelectBundledRoute then
            local _, presetChanged = self:SelectBundledRoute(self._modernExpectedDungeonIdx)
            selectionChanged = selectionChanged or presetChanged
        end
        if selectionChanged then
            self._modernMDTSettlePolls = 0
        elseif dungeonSelected then
            self._modernMDTSettlePolls = self._modernMDTSettlePolls + 1
        end

        -- Dungeon selection redraws MDT asynchronously. Require a short stable
        -- period before reading its rendered pull buttons and map children.
        local minimumSettlePolls = forceRefresh and 10 or 1
        if dungeonSelected and self._modernMDTSettlePolls >= minimumSettlePolls
            and ModernRouteFrameReady(self._modernExpectedDungeonIdx) then
            FinishModernMDTLoad()
            if self.SeedBundledRoutes then self:SeedBundledRoutes() end
            if self.activeDungeon or self.db.mapPopout then self:BuildRoute() end
            return
        end

        if self._modernMDTPollCount < 100 then
            C_Timer.After(0.1, PollMDT)
        else
            FinishModernMDTLoad()
            if self.activeDungeon or self.db.mapPopout then
                print(L["|cff00ccffMDTHelper|r: MDT route data did not finish loading"])
            end
        end
    end
    C_Timer.After(0, PollMDT)
    return false
end

-- Localize enemy name via MDT's translation table
local function LocalName(name)
    if not name then return L["Unknown"] end
    local legacy = GetLegacyMDT()
    local L = legacy and legacy.L
    return L and L[name] or name
end

H.pulls = {}
H.npcIdToEnemyInfo = {}
H.npcKills = {}
H.currentPullIdx = 1
H.totalForcesGained = 0
H.totalForcesRequired = 0
H.activeDungeon = false
H.completedCriteria = {}
H.keyCompleted = false
local defaults = {
    enabled = true, locked = false, minimized = false, compactMode = false, mapOnly = false,
    includeNonMythic = false, showAsTank = true, showAsHealer = true, showAsDPS = true,
    bgAlpha = 1, uiScale = 1, autoImport = true, autoAdvance = true, pullThreshold = 1,
    mapPopout = true, mapShowSurround = true, mapFullRoute = false, mapEditPulls = true,
    forcesOverlay = true, forcesPosition = "RIGHT", forcesOffset = 2, forcesTooltip = true, efficiencyTracker = true,
}

local function Bounded(n, low, high, fallback)
    if type(n) ~= "number" or n ~= n then return fallback end
    return math.max(low, math.min(n, high))
end

local function ReadSettings(db)
    if type(db) ~= "table" then db = {} end
    for key, default in pairs(defaults) do
        if type(db[key]) ~= type(default) then db[key] = default end
    end
    db.bgAlpha = Bounded(db.bgAlpha, 0.1, 1, 1)
    db.uiScale = Bounded(db.uiScale, 0.5, 2, 1)
    db.pullThreshold = Bounded(db.pullThreshold, 0.5, 1, 1)
    db.forcesOffset = Bounded(db.forcesOffset, -150, 150, 2)
    db.frameHeight = Bounded(db.frameHeight, 40, 750) -- nil means auto-size
    local size = db.mapPopoutSize
    db.mapPopoutSize = type(size) == "table" and {
        Bounded(size[1], 150, 800, 300), Bounded(size[2], 150, 800, 300),
    } or nil
    local sides = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true }
    if not sides[db.forcesPosition] then db.forcesPosition = "RIGHT" end
    sides.CENTER, sides.TOPLEFT, sides.TOPRIGHT, sides.BOTTOMLEFT, sides.BOTTOMRIGHT = true, true, true, true, true
    for _, key in ipairs({ "framePoint", "mapPopoutPoint" }) do
        local point = db[key]
        if type(point) ~= "table" or not sides[point[1]] or not sides[point[2]] then
            db[key] = nil
        else
            point[3] = Bounded(point[3], -32768, 32768, 0)
            point[4] = Bounded(point[4], -32768, 32768, 0)
        end
    end
    if type(db.dungeonOverride) ~= "number" then db.dungeonOverride = nil end
    return db
end

H.db = ReadSettings()
H.inCombat = false
H.combatForcesSnapshot = 0
H.livePullPercent = 0
H.livePullValue = 0

-- Run state belongs to the instance/key. Loading or refreshing the route must
-- never discard scenario updates received while MDT is preparing its frames.
local function ResetRun(clearRoute)
    H.keyCompleted = false
    H.inCombat = false
    H.currentPullIdx = 1
    H.totalForcesGained = 0
    H.pullForcesAccum = 0
    H.combatForcesSnapshot = 0
    H.livePullPercent = 0
    H.livePullValue = 0
    H._scenarioTotal = nil
    H._pendingBossKills = nil
    wipe(H.npcKills)
    wipe(H.completedCriteria)
    if clearRoute then
        H.dungeonIdx = nil
        H._loadedPreset = nil
        H.totalForcesRequired = 0
        H.mdtEnemies = nil
        H.allClonePositions = nil
        wipe(H.npcIdToEnemyInfo)
        wipe(H.pulls)
    else
        for _, pull in ipairs(H.pulls) do
            pull.completed, pull.incomplete, pull.bossDefeated = false, nil, nil
        end
    end
end

------------------------------------------------------------------------
-- Event frame
------------------------------------------------------------------------
local roleEvents = {
    PLAYER_ROLES_ASSIGNED = true, ROLE_CHANGED_INFORM = true,
    GROUP_ROSTER_UPDATE = true, PLAYER_SPECIALIZATION_CHANGED = true,
}

local function AllRolesEnabled()
    return H.db.showAsTank and H.db.showAsHealer and H.db.showAsDPS
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == AddonName then
        MDTHelperDB = ReadSettings(MDTHelperDB)
        H.db = MDTHelperDB

        H:HookMDTComm()
        frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        frame:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
        for name in pairs(roleEvents) do frame:RegisterEvent(name) end
        frame:RegisterEvent("CHALLENGE_MODE_START")
        frame:RegisterEvent("CHALLENGE_MODE_RESET")
        frame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
        frame:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        H:HookMDTComm()
        H:CheckInstance()
    elseif event == "PLAYER_DIFFICULTY_CHANGED" or roleEvents[event] then
        if roleEvents[event] and AllRolesEnabled() then return end
        if event == "PLAYER_SPECIALIZATION_CHANGED" and (IsSecret(arg1) or arg1 ~= "player") then return end
        H:CheckInstance(event)
    elseif event == "CHALLENGE_MODE_START" or event == "CHALLENGE_MODE_RESET" then
        local starting = event == "CHALLENGE_MODE_START"
        if not HasRun() then
            -- Inserting a key can precede both the difficulty update and
            -- IsChallengeModeActive. Never reset a newly initialized run twice.
            if starting then H:CheckInstance(event) end
            return
        end
        -- The challenge map can disambiguate a wing after key insertion.
        local idx = starting and H:IsModernMDT()
            and not H.db.dungeonOverride and H:GetModernInstanceDungeonIdx()
        local changed = idx and idx ~= H._modernExpectedDungeonIdx
        ResetRun(changed)
        if changed then
            if pausedRun and not H.db.mapPopout then
                H:CancelModernMDTLoad(idx)
            elseif H:EnsureModernMDTReady(true, idx) then
                H:BuildRoute()
            end
        end
        if starting and pausedRun then H:CheckInstance(event) end
        if H.UpdateUI then H:UpdateUI() end
    elseif event == "CHALLENGE_MODE_COMPLETED" and HasRun() then
        H:OnKeyCompleted()
    end
end)

------------------------------------------------------------------------
-- Combat tracking — detect incomplete pulls
------------------------------------------------------------------------
local combatFrame = CreateFrame("Frame")
combatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

combatFrame:SetScript("OnEvent", function(_, event)
    if not H.activeDungeon then return end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Entering combat: snapshot current forces
        H.inCombat = true
        H.combatForcesSnapshot = H.totalForcesGained
    elseif event == "PLAYER_REGEN_ENABLED" then
        H.inCombat = false
        local pull = H.pulls[H.currentPullIdx]
        if H.db.autoAdvance and pull and not pull.completed and pull.totalForces > 0 then
            -- Combat may have completed several pulls. Only flag progress
            -- belonging to the current pull, not the entire combat's forces.
            local threshold = H.db.pullThreshold or 1
            if H.pullForcesAccum > 0 and H.pullForcesAccum < pull.totalForces * threshold then
                pull.incomplete = true
                if H.UpdateUI then H:UpdateUI() end
            end
        end
    end
end)

------------------------------------------------------------------------
-- Scenario criteria — forces progress only
------------------------------------------------------------------------
local scenFrame = CreateFrame("Frame")
scenFrame:RegisterEvent("SCENARIO_CRITERIA_UPDATE")

-- Weighted criteria normally carry the raw forces in quantityString. Do not
-- treat the first digits of a formatted count as the entire value. Even a
-- trailing percent sign can accompany a raw count. The numeric quantity
-- fallback, in contrast, is the whole percentage of the total.
local function ReadForces(info)
    local total = info.totalQuantity
    if IsSecret(total) or type(total) ~= "number" or total <= 0 then return end
    local text = info.quantityString
    if IsSecret(text) then return end
    if type(text) == "string" then
        local count = text:match("^%s*([^/%%]+)")
        if count then
            count = count:gsub("%s", ""):gsub("\194\160", ""):gsub("\226\128\175", "")
            if count:match("^%d%d?%d?[,.]%d%d%d$") then
                count = count:gsub("[,.]", "")
            end
            local value = tonumber((count:gsub(",", ".")))
            if value and value >= 0 then return value, total end
        end
    end
    local percent = info.quantity
    if not IsSecret(percent) and type(percent) == "number" and percent >= 0 and percent <= 100 then
        return math.floor(percent * total / 100 + 0.5), total
    end
end

local function UpdateScenario()
    if not H.activeDungeon then return end
    if H.keyCompleted then return end
    if not C_ScenarioInfo or not C_ScenarioInfo.GetCriteriaInfo then return end
    local ok, numCriteria = pcall(function() return select(3, C_Scenario.GetStepInfo()) end)
    if not ok or IsSecret(numCriteria) or type(numCriteria) ~= "number" then return end
    local bossKills, changed = 0, false
    local gained, required
    for ci = 1, numCriteria do
        local ok2, info = pcall(C_ScenarioInfo.GetCriteriaInfo, ci)
        if ok2 and not IsSecret(info) and type(info) == "table" and not IsSecret(info.isWeightedProgress) then
            if info.isWeightedProgress then
                local qty, total = ReadForces(info)
                if qty and (not required or total > required) then
                    gained, required = qty, total
                end
            elseif not IsSecret(info.completed) and info.completed and not H.completedCriteria[ci] then
                H.completedCriteria[ci] = true
                bossKills = bossKills + 1
            end
        end
    end
    -- Progress is cumulative within a key. An older sample must not lower
    -- the baseline and credit its recovery as additional kills.
    if gained and gained >= H.totalForcesGained then
        local previous = H.totalForcesGained
        changed = gained ~= previous or required ~= H.totalForcesRequired
        H._scenarioTotal, H.totalForcesRequired = required, required
        H.totalForcesGained = gained
        H:CheckAutoAdvance(previous, gained)
    end
    for _ = 1, bossKills do H:CheckBossAdvance() end
    if (changed or bossKills > 0) and H.UpdateUI then H:UpdateUI() end
end
scenFrame:SetScript("OnEvent", UpdateScenario)

------------------------------------------------------------------------
-- Key completed — freeze state, mark all pulls done
------------------------------------------------------------------------
function H:OnKeyCompleted()
    self.keyCompleted = true
    self.totalForcesGained = self.totalForcesRequired
    self.livePullPercent, self.livePullValue, self.pullForcesAccum = 0, 0, 0
    self._pendingBossKills = nil
    for _, pull in ipairs(self.pulls) do
        pull.completed = true
        pull.incomplete = nil
    end
    self.currentPullIdx = math.max(#self.pulls, 1)
    if self.UpdateUI then self:UpdateUI() end
end

------------------------------------------------------------------------
-- Sync MDT to the dungeon the player is currently in
------------------------------------------------------------------------
function H:SyncMDTDungeon(forceRefresh)
    local legacy = GetLegacyMDT()
    if not legacy then
        local dungeonIdx = self.db.dungeonOverride or self:GetModernInstanceDungeonIdx()
        -- Unknown party instances must not inherit the last route viewed in MDT.
        if HasRun() and not dungeonIdx then return false end
        return self:EnsureModernMDTReady(forceRefresh, dungeonIdx)
    end

    if not legacy.GetDB then return end

    local db = legacy:GetDB()
    if not db then return end
    if self.SeedBundledRoutes then self:SeedBundledRoutes() end

    local dungeonIdx
    if self.db.dungeonOverride then
        -- Validate the override still exists in MDT
        if legacy.dungeonEnemies and legacy.dungeonEnemies[self.db.dungeonOverride] then
            dungeonIdx = self.db.dungeonOverride
        else
            self.db.dungeonOverride = nil
        end
    end

    if not dungeonIdx then
        -- Auto-detect from zone
        if not legacy.zoneIdToDungeonIdx then return false end
        local zoneId = C_Map.GetBestMapForUnit("player")
        dungeonIdx = zoneId and legacy.zoneIdToDungeonIdx[zoneId]
    end

    if HasRun() and not dungeonIdx then return false end
    if not dungeonIdx then return end

    if db.currentDungeonIdx ~= dungeonIdx then
        db.currentDungeonIdx = dungeonIdx
        if legacy.UpdateToDungeon then
            pcall(legacy.UpdateToDungeon, legacy, dungeonIdx)
        end
    end
    if forceRefresh and self.SelectBundledRoute then
        self:SelectBundledRoute(dungeonIdx)
    end
    return true
end

------------------------------------------------------------------------
-- Dungeon list & manual override
------------------------------------------------------------------------
function H:GetDungeonList()
    local legacy = GetLegacyMDT()
    if not legacy then
        local api = self:GetMDTAPI()
        local db = self:GetMDTDB()
        if not api or not api.GetDungeonName or not db then return {} end
        local list = {}
        for _, idx in ipairs(ModernDungeonIndices(api)) do
            local ok, name = pcall(api.GetDungeonName, api, idx)
            if ok and type(name) == "string" and name ~= "" and name ~= "-" then
                local clean = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                list[#list + 1] = { idx = idx, name = clean }
            end
        end
        table.sort(list, function(a, b) return a.name < b.name end)
        return list
    end

    if not legacy.dungeonList then return {} end

    -- Use current season's dungeon indices if available
    local allowedIdx
    if legacy.dungeonSelectionToIndex and #legacy.dungeonSelectionToIndex > 0 then
        allowedIdx = {}
        -- First entry is the current season for retail
        local db = legacy.GetDB and legacy:GetDB()
        local selectedList = db and db.selectedDungeonList or 1
        local seasonDungeons = legacy.dungeonSelectionToIndex[selectedList]
        if seasonDungeons then
            for _, idx in ipairs(seasonDungeons) do
                allowedIdx[idx] = true
            end
        end
    end

    local list = {}
    for idx, name in pairs(legacy.dungeonList) do
        if type(idx) == "number" and type(name) == "string" and name ~= "" then
            if not allowedIdx or allowedIdx[idx] then
                local clean = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                if clean ~= "" and legacy.dungeonEnemies and legacy.dungeonEnemies[idx] then
                    list[#list + 1] = { idx = idx, name = clean }
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function H:GetCurrentDungeonName()
    local api = self:GetMDTAPI()
    local db = self:GetMDTDB()
    local idx = self.dungeonIdx or (db and db.currentDungeonIdx)
    if not idx then return nil end
    local legacy = GetLegacyMDT()
    if legacy and legacy.dungeonList and legacy.dungeonList[idx] then
        local name = legacy.dungeonList[idx]
        return name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    if api and api.GetDungeonName then
        local ok, name = pcall(api.GetDungeonName, api, idx)
        if ok and type(name) == "string" then
            return name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
    end
    return nil
end

function H:SetDungeonOverride(idx)
    if self.db.dungeonOverride == idx and #self.pulls > 0 then return end
    self.db.dungeonOverride = idx
    if self:SyncMDTDungeon(true) ~= false then
        self:BuildRoute()
    else
        wipe(self.pulls)
        self.dungeonIdx = nil
        self._loadedPreset = nil
        self.currentPullIdx, self.pullForcesAccum = 1, 0
        if self.UpdateUI then self:UpdateUI() end
    end
end

------------------------------------------------------------------------
-- Instance detection
------------------------------------------------------------------------
local MYTHIC_DUNGEON, MYTHIC_PLUS = 23, 8
local roleOption = { TANK = "showAsTank", HEALER = "showAsHealer", DAMAGER = "showAsDPS" }

local function PlayerRoleOption()
    if AllRolesEnabled() then return end
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    if not IsSecret(role) and roleOption[role] then return roleOption[role] end

    -- Solo players and newly formed groups may have no assigned role yet.
    local api = C_SpecializationInfo
    local getSpec = api and api.GetSpecialization or GetSpecialization
    local spec = getSpec and getSpec()
    if IsSecret(spec) or type(spec) ~= "number" or spec < 1 then return end
    local getRole = api and api.GetSpecializationRole or GetSpecializationRole
    if getRole then
        role = getRole(spec)
    else
        local getInfo = api and api.GetSpecializationInfo or GetSpecializationInfo
        if getInfo then role = select(5, getInfo(spec)) end
    end
    if not IsSecret(role) then return roleOption[role] end
end

-- Return the run's instance, whether a keystone is active and any blocking
-- filter. Only a role filter can temporarily hide an otherwise eligible run.
local function DungeonContext(startingKey)
    -- Garrisons can report "party" while IsInInstance() is false.
    if not IsInInstance() then return end
    local _, kind, difficulty, _, _, _, _, id = GetInstanceInfo()
    if IsSecret(kind) or kind ~= "party" or IsSecret(id) or not id then return end
    local key = startingKey or (C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive
        and C_ChallengeMode.IsChallengeModeActive())
    if IsSecret(key) then key = false end
    local mythic = not IsSecret(difficulty) and (difficulty == MYTHIC_DUNGEON or difficulty == MYTHIC_PLUS)
    if not (key or mythic or H.db.includeNonMythic) then return nil, false, "includeNonMythic" end
    local role = PlayerRoleOption()
    if role and not H.db[role] then return id, key, role end
    return id, key
end

-- Only re-read an existing route when the player changed it while hidden.
local function EnsureRunRoute(newInstance, paused)
    if newInstance or #H.pulls == 0 then
        if H:SyncMDTDungeon(newInstance) == false then return end
    elseif not (paused and paused.refreshRoute) then
        return
    end
    if paused then paused.refreshRoute = nil end
    H:BuildRoute()
end

-- World/zone entry does the full sync. Preference and role notifications
-- only act on changes, so an unrelated update cannot close a manual preview.
function H:CheckInstance(trigger)
    local instanceID, inKey, filter = DungeonContext(trigger == "CHALLENGE_MODE_START")
    -- Roster notifications can arrive during zoning before the new
    -- difficulty is available. Only a zone or difficulty change ends a run.
    if roleEvents[trigger] and not instanceID then return end
    local same = instanceID ~= nil and self._lastInstanceID == instanceID
    local allowed = instanceID ~= nil and not filter
    if trigger and self.activeDungeon == allowed and (same or not HasRun()) then return end

    if allowed then
        local newInstance = not same
        local resuming = same and pausedRun
        if newInstance then
            self:CancelModernMDTLoad()
            if self._lastInstanceID then self.db.dungeonOverride = nil end
            ResetRun(true)
            self.db.mapPopout = self.db.enabled
        elseif resuming then
            self.db.mapPopout = self.db.mapPopout or resuming.mapOpen
        end
        pausedRun = nil
        self._lastInstanceID = instanceID
        self.activeDungeon = true
        EnsureRunRoute(newInstance, resuming)
        -- Both /reload and a role change can miss earlier scenario updates.
        if (newInstance or resuming) and inKey then
            UpdateScenario()
            if InCombatLockdown and InCombatLockdown() then
                self.inCombat, self.combatForcesSnapshot = true, self.totalForcesGained
            end
        end
    elseif same then
        if pausedRun then return end
        pausedRun = { mapOpen = self.db.mapPopout, refreshRoute = self._modernMDTLoading }
        if self._modernMDTLoading then self:CancelModernMDTLoad(self._modernExpectedDungeonIdx) end
        self.activeDungeon, self.db.mapPopout = false, false
        self.inCombat, self.livePullPercent, self.livePullValue = false, 0, 0
    else
        pausedRun = nil
        self:CancelModernMDTLoad()
        self._lastInstanceID = nil
        self.activeDungeon = false
        self.db.mapPopout = false
        self.db.dungeonOverride = nil
        ResetRun(true)
    end
    if self.RefreshForcesOverlays then self:RefreshForcesOverlays() end
    if self.UpdateUI then self:UpdateUI() end
end

------------------------------------------------------------------------
-- Build route from MDT
------------------------------------------------------------------------
local function RefreshPulls(self, preset, preserve)
    -- MDT keeps each pull table when reordering a route. Follow that table
    -- instead of transferring completion to whatever now occupies its index.
    local previous, current = {}, self.pulls[self.currentPullIdx]
    if preserve then
        for i, pull in ipairs(self.pulls) do previous[pull._source or i] = pull end
    end
    if self:RebuildPullData() == false then return end
    self._loadedPreset = preset
    if self.keyCompleted then return self:OnKeyCompleted() end

    if preserve then
        local found = false
        for i, pull in ipairs(self.pulls) do
            local old = previous[pull._source or i]
            if old then
                pull.completed, pull.incomplete, pull.bossDefeated = old.completed, old.incomplete, old.bossDefeated
                if old == current then self.currentPullIdx, found = i, true end
            end
        end
        if current and not found then self.pullForcesAccum = 0 end
        self.currentPullIdx = math.max(1, math.min(self.currentPullIdx, #self.pulls))
    elseif current then
        -- A newly selected route starts at pull one. The dungeon's actual
        -- forces and the baseline used for the next criteria event stay live.
        wipe(self.npcKills)
        self.currentPullIdx, self.pullForcesAccum = 1, 0
    end
    if #self.pulls > 0 then
        self:AdvanceSatisfiedPulls()
        for _ = 1, self._pendingBossKills or 0 do self:CheckBossAdvance() end
        self._pendingBossKills = nil
    end
    if self.UpdateUI then self:UpdateUI() end
end

function H:BuildRoute()
    if self._modernMDTLoading then return end
    -- Imports can temporarily select a dungeon. Outside a run, the current
    -- planner selection is always authoritative once loading has finished.
    if not HasRun() then self._modernExpectedDungeonIdx = nil end
    local preset = self:GetCurrentMDTPreset()
    if HasRun() and self._modernExpectedDungeonIdx and preset and type(preset.value) == "table"
        and preset.value.currentDungeonIdx ~= self._modernExpectedDungeonIdx then
        -- Allow browsing another dungeon in MDT without switching the guide
        -- or forcing the player's planner back to the active dungeon.
        return
    end
    RefreshPulls(self, preset, preset ~= nil and preset == self._loadedPreset)
end

-- The map's surrounding and selected blips describe the same clone. Share
-- one immutable record so both views use its actual forces, including zero.
local function RecordClone(self, lookup, enemyIdx, cloneIdx, enemy, clone)
    if not clone.x or not clone.y then return end
    local sl = clone.sublevel or 1
    local position = {
        x = clone.x, y = clone.y, sublevel = sl,
        npcId = enemy.id, name = LocalName(enemy.name),
        forces = clone.count or enemy.count or 0, isBoss = enemy.isBoss or false,
        displayId = enemy.displayId, enemyScale = enemy.scale or 1, cloneScale = clone.scale or 1,
        enemyIdx = enemyIdx, cloneIdx = cloneIdx,
    }
    lookup[enemyIdx] = lookup[enemyIdx] or {}
    lookup[enemyIdx][cloneIdx] = position
    self.allClonePositions[sl] = self.allClonePositions[sl] or {}
    table.insert(self.allClonePositions[sl], position)
end

-- A single enemy can have clones worth different amounts. MDT's sidebar
-- groups them separately, so a displayed count times its value is accurate.
local function CountClones(grouped, enemyIdx, enemy, cloneIdx, quantity)
    local clone = enemy.clones and enemy.clones[cloneIdx]
    if enemy.clones and not clone then return end
    local forces = clone and clone.count or enemy.count or 0
    local key = enemyIdx .. ":" .. forces
    local info = grouped[key]
    if not info then
        info = {
            npcId = enemy.id or enemy.npcId, name = LocalName(enemy.name),
            forces = forces, numClones = 0, isBoss = enemy.isBoss or false,
            -- MDT also marks minibosses such as Defier Draghar as bosses.
            -- Their kills grant forces without a scenario encounter credit.
            isMiniBoss = enemy.isBoss and enemy.instanceID and not enemy.encounterID and (enemy.count or forces) > 0,
            displayId = enemy.displayId,
        }
        grouped[key] = info
    end
    info.numClones = info.numClones + (quantity or 1)
end

-- Stored MDT pulls use RRGGBB. Rendered controls supply RGB tables.
local function PullColor(color)
    if type(color) == "string" and color:match("^%x%x%x%x%x%x$") then
        return { tonumber(color:sub(1, 2), 16) / 255, tonumber(color:sub(3, 4), 16) / 255,
            tonumber(color:sub(5, 6), 16) / 255 }
    elseif type(color) == "table" then
        local r, g, b = color.r or color[1], color.g or color[2], color.b or color[3]
        if type(r) == "number" and type(g) == "number" and type(b) == "number"
            and r >= 0 and g >= 0 and b >= 0 and r <= 255 and g <= 255 and b <= 255 then
            if r > 1 or g > 1 or b > 1 then return { r/255, g/255, b/255 } end
            return { r, g, b }
        end
    end
end

local function IsMapEnemy(button)
    local data, clone = button.data, button.clone
    return type(data) == "table" and data.id and type(clone) == "table" and clone.x and clone.y
        and button.enemyIdx and button.cloneIdx and (not button.IsShown or button:IsShown())
end

-- MDT can finish the sidebar several frames before its map buttons. Keep the
-- guide usable immediately. Retry missing positions briefly, or check once
-- for unplanned enemies in Full Route. Newer builds invalidate older reads.
local function CheckLateMapEnemies(panel, preset, known, missing)
    local snapshot, floor = H.allClonePositions, preset.value.currentSublevel or 1
    local delay = missing and 0.1 or 0.5
    local function Check()
        local frame = rawget(_G, "MDTFrame")
        if H.allClonePositions ~= snapshot or not ShouldRefreshPlanner()
            or not frame or frame.mapPanelFrame ~= panel or H:GetCurrentMDTPreset() ~= preset
            or type(preset.value) ~= "table" or (preset.value.currentSublevel or 1) ~= floor then return end
        for _, child in ipairs({ panel:GetChildren() }) do
            local clones = known[child.enemyIdx]
            if (not clones or not clones[child.cloneIdx]) and IsMapEnemy(child)
                and (child.clone.sublevel or 1) == floor then
                PlannerChanged()
                return
            end
        end
        -- Off-floor and retired clones may never produce a button.
        delay = delay * 2
        if missing and delay <= 0.8 then C_Timer.After(delay, Check) end
    end
    C_Timer.After(delay, Check)
end

-- Rebuilds the pull/enemy composition from MDT's current preset WITHOUT resetting
-- live-run state (currentPullIdx, kills, forces gained). Safe to call mid-run, e.g.
-- after the user edits the current pull on the map popout.
function H:RebuildModernPullData()
    if not ModernRouteFrameReady(self._modernExpectedDungeonIdx) then
        self:EnsureModernMDTReady(false, self._modernExpectedDungeonIdx)
        return false
    end

    local api = self:GetMDTAPI()
    local db = self:GetMDTDB()
    local preset = self:GetCurrentMDTPreset()
    local frame = rawget(_G, "MDTFrame")
    if not api or not db or not preset or not frame then return false end

    local rawPulls = preset.value and preset.value.pulls
    local pullItems = GetModernPullItems()
    local pullButtons = frame.sidePanel and frame.sidePanel.newPullButtons
    if not rawPulls or (not pullItems and not pullButtons) then return false end

    wipe(self.pulls)
    wipe(self.npcIdToEnemyInfo)
    self.totalForcesRequired = self._scenarioTotal or 0
    self.dungeonIdx = db.currentDungeonIdx
    self.allClonePositions = {}
    self.mdtEnemies = {}

    -- The current map's enemy buttons retain the private MDT enemy/clone data
    -- that was used to render them. Capture it without reaching into MDT's
    -- deliberately private addon namespace.
    local cloneLookup = {}
    local missing = false
    local mapPanel = frame.mapPanelFrame
    if mapPanel and mapPanel.GetChildren then
        local children = { mapPanel:GetChildren() }
        for _, child in ipairs(children) do
            local enemyData, cloneData = child.data, child.clone
            local enemyIdx, cloneIdx = child.enemyIdx, child.cloneIdx
            if IsMapEnemy(child) then
                self.mdtEnemies[enemyIdx] = enemyData
                RecordClone(self, cloneLookup, enemyIdx, cloneIdx, enemyData, cloneData)
            end
        end
    end

    -- MDT 6.3.10+ pull list portraits name enemies on other floors that have
    -- no map button. They are capped per pull, so prefer the map's full data.
    local portraitEnemies = {}
    if pullItems then
        for _, item in ipairs(pullItems) do
            if item.kind == "pull" and type(item.portraits) == "table" then
                for _, portrait in ipairs(item.portraits) do
                    if portrait.enemyIdx and portrait.npcId and not portraitEnemies[portrait.enemyIdx] then
                        portraitEnemies[portrait.enemyIdx] = portrait
                    end
                end
            end
        end
    end

    local function AddEnemy(pullData, info)
        pullData.totalForces = pullData.totalForces + info.forces * info.numClones
        pullData.enemies[#pullData.enemies + 1] = info
        self.npcIdToEnemyInfo[info.npcId] = { name = info.name, forces = info.forces }

        if self.totalForcesRequired == 0 and api.GetEnemyForces then
            local ok, _, total = pcall(api.GetEnemyForces, api, info.npcId)
            if ok and type(total) == "number" then self.totalForcesRequired = total end
        end
    end

    for pullIdx, rawPull in ipairs(rawPulls) do
        local item = pullItems and pullItems[pullIdx]
        local button = pullButtons and pullButtons[pullIdx]
        local pullData = { _source = rawPull, enemies = {}, clonePositions = {}, totalForces = 0, completed = false }
        pullData.color = PullColor(item and item.color) or PullColor(button and button.color) or PullColor(rawPull.color)

        if pullItems then
            local grouped, counted = {}, {}
            -- When the map is on another floor, prefer this pull's own
            -- portraits over an estimate from the first pull with that mob.
            for _, portrait in ipairs(item.portraits or {}) do
                local idx = portrait.enemyIdx
                if idx and rawPull[idx] and not self.mdtEnemies[idx] and portrait.npcId and portrait.quantity then
                    CountClones(grouped, idx, portrait, nil, portrait.quantity)
                    counted[idx] = true
                end
            end
            for enemyIdx, clones in pairs(rawPull) do
                local enemyData = not counted[enemyIdx] and type(clones) == "table"
                    and (self.mdtEnemies[enemyIdx] or portraitEnemies[enemyIdx])
                if enemyData then
                    for _, cloneIdx in pairs(clones) do
                        CountClones(grouped, enemyIdx, enemyData, cloneIdx)
                    end
                end
            end
            for _, info in pairs(grouped) do AddEnemy(pullData, info) end
        elseif button and button.enemyPortraits then
            for _, portrait in pairs(button.enemyPortraits) do
                local data = portrait.enemyData
                if data and data.npcId and (not portrait.IsShown or portrait:IsShown()) then
                    AddEnemy(pullData, {
                        npcId = data.npcId,
                        name = LocalName(data.name),
                        forces = data.count or 0,
                        numClones = data.quantity or 0,
                        isBoss = data.isBoss or false,
                        displayId = data.displayId,
                    })
                end
            end
        end

        for enemyIdx, clones in pairs(rawPull) do
            local positions = cloneLookup[enemyIdx]
            if type(enemyIdx) == "number" and type(clones) == "table" then
                for _, cloneIdx in pairs(clones) do
                    if positions and positions[cloneIdx] then
                        table.insert(pullData.clonePositions, positions[cloneIdx])
                    elseif type(cloneIdx) == "number" then
                        missing = true
                    end
                end
            end
        end

        local hasBoss = false
        for _, info in ipairs(pullData.enemies) do
            if info.isBoss then hasBoss = true; break end
        end
        -- The kit caps portraits per pull, and only the active floor has map
        -- buttons. Its totals include enemies omitted from both sources.
        if item and type(item.forces) == "number" then pullData.totalForces = item.forces end
        pullData.hasBoss = hasBoss or (item and item.isBoss == true) or false
        table.sort(pullData.enemies, function(a, b) return a.name < b.name end)
        self.pulls[#self.pulls + 1] = pullData
    end

    if mapPanel and mapPanel.GetChildren and (missing or self.db.mapFullRoute) then
        CheckLateMapEnemies(mapPanel, preset, cloneLookup, missing)
    end
    if self.totalForcesRequired <= 0 then
        for _, pull in ipairs(self.pulls) do
            self.totalForcesRequired = self.totalForcesRequired + pull.totalForces
        end
    end
    if self.UpdateUI then self:UpdateUI() end
    return true
end

function H:RebuildPullData()
    if self:IsModernMDT() then
        return self:RebuildModernPullData()
    end

    wipe(self.pulls)
    wipe(self.npcIdToEnemyInfo)
    self.totalForcesRequired = self._scenarioTotal or 0

    local legacy = GetLegacyMDT()
    if not legacy or not legacy.GetCurrentPreset then return end

    local preset = legacy:GetCurrentPreset()
    if not preset or type(preset.value) ~= "table" or type(preset.value.pulls) ~= "table" then return false end

    local db = legacy:GetDB()
    if not db or not db.currentDungeonIdx then return end

    local dungeonIdx = db.currentDungeonIdx
    self.dungeonIdx = dungeonIdx
    local enemies = legacy.dungeonEnemies and legacy.dungeonEnemies[dungeonIdx]
    if not enemies then return false end

    if not self._scenarioTotal and legacy.dungeonTotalCount and legacy.dungeonTotalCount[dungeonIdx] then
        self.totalForcesRequired = legacy.dungeonTotalCount[dungeonIdx].normal or 0
    end

    local cloneLookup = {}
    self.allClonePositions = {}
    for enemyIdx, enemyData in pairs(enemies) do
        if enemyData.id then
            self.npcIdToEnemyInfo[enemyData.id] = {
                name = LocalName(enemyData.name),
                forces = enemyData.count or 0,
            }
            for cloneIdx, cloneData in pairs(enemyData.clones or {}) do
                RecordClone(self, cloneLookup, enemyIdx, cloneIdx, enemyData, cloneData)
            end
        end
    end

    for _, pull in ipairs(preset.value.pulls) do
        local pullData = { _source = pull, enemies = {}, clonePositions = {}, totalForces = 0, completed = false }

        pullData.color = PullColor(pull.color)

        local npcCounts = {}
        for enemyIdx, clones in pairs(pull) do
            if enemyIdx ~= "color" and type(clones) == "table" then
                local enemyData = enemies[enemyIdx]
                if enemyData and enemyData.id then
                    local positions = cloneLookup[enemyIdx]
                    for _, cloneIdx in pairs(clones) do
                        CountClones(npcCounts, enemyIdx, enemyData, cloneIdx)
                        if positions and positions[cloneIdx] then
                            table.insert(pullData.clonePositions, positions[cloneIdx])
                        end
                    end
                end
            end
        end

        local hasBoss = false
        for _, info in pairs(npcCounts) do
            pullData.totalForces = pullData.totalForces + (info.forces * info.numClones)
            pullData.enemies[#pullData.enemies + 1] = info
            if info.isBoss then hasBoss = true end
        end
        pullData.hasBoss = hasBoss
        table.sort(pullData.enemies, function(a, b) return a.name < b.name end)
        self.pulls[#self.pulls + 1] = pullData
    end

    if self.UpdateUI then self:UpdateUI() end
end

------------------------------------------------------------------------
-- Live pull editing (click mobs on the map popout to add/remove them)
------------------------------------------------------------------------

-- Returns the list of clones that should be toggled together with the clicked
-- one. Mobs that pull together via social aggro share a numeric "g" group on
-- their clone data (scoped per sublevel), so we include every clone matching
-- that group — mirroring MDT's own linked-mob handling.
function H:GetLinkedClones(enemyIdx, cloneIdx)
    local result = { { enemyIdx = enemyIdx, cloneIdx = cloneIdx } }
    if not self.dungeonIdx then return result end
    local legacy = GetLegacyMDT()
    local enemies = legacy and legacy.dungeonEnemies and legacy.dungeonEnemies[self.dungeonIdx] or self.mdtEnemies
    if not enemies then return result end

    local srcEnemy = enemies[enemyIdx]
    local srcClone = srcEnemy and srcEnemy.clones and srcEnemy.clones[cloneIdx]
    if not srcClone or not srcClone.g then return result end

    local g = srcClone.g
    local sublevel = srcClone.sublevel or 1
    for eIdx, enemyData in pairs(enemies) do
        if enemyData.clones then
            for cIdx, cloneData in pairs(enemyData.clones) do
                if not (eIdx == enemyIdx and cIdx == cloneIdx)
                    and cloneData.g == g
                    and (cloneData.sublevel or 1) == sublevel then
                    result[#result + 1] = { enemyIdx = eIdx, cloneIdx = cIdx }
                end
            end
        end
    end
    return result
end

-- Removing invalid enemies in MDT can leave holes in a clone list. Both
-- ipairs and # can then miss a mob that MDT still counts with pairs. Keep
-- unaffected lists untouched and compact the ones we actually edit.
local function UpdateCloneList(pull, enemyIdx, cloneIdx, include)
    local list = pull[enemyIdx]
    if not list then
        if not include then return false end
        pull[enemyIdx] = { cloneIdx }
        return true
    end
    if type(list) ~= "table" then return false end

    local matches = 0
    for _, id in pairs(list) do
        if id == cloneIdx then matches = matches + 1 end
    end
    if matches == (include and 1 or 0) then return false end

    local indices = {}
    for i, id in pairs(list) do
        if id == cloneIdx then list[i] = nil else indices[#indices + 1] = i end
    end
    table.sort(indices)
    for i, old in ipairs(indices) do
        if i ~= old then list[i], list[old] = list[old], nil end
    end
    if include then list[#indices + 1] = cloneIdx end
    return true
end

-- A clone may only belong to one pull. Adding it moves it from any other
-- pull in the same preset, matching MDT.
local function SetCloneInPull(pulls, pullIdx, enemyIdx, cloneIdx, add)
    local changed = UpdateCloneList(pulls[pullIdx], enemyIdx, cloneIdx, add)
    if add then
        for other, pull in ipairs(pulls) do
            if other ~= pullIdx and UpdateCloneList(pull, enemyIdx, cloneIdx, false) then changed = true end
        end
    end
    return changed
end

-- Add (add=true) or remove (add=false) a mob — plus any social-aggro linked
-- mobs — from the current pull, writing through to MDT's preset and refreshing.
function H:TogglePullMob(enemyIdx, cloneIdx, add)
    if self._modernMDTLoading or not enemyIdx or not cloneIdx or self.db.mapEditPulls == false then return end
    local preset = self:GetCurrentMDTPreset()
    if not preset or type(preset.value) ~= "table" or type(preset.value.pulls) ~= "table" then return end
    -- The planner can change selection before its deferred refresh reaches us.
    if self._loadedPreset and self._loadedPreset ~= preset then return end

    local pulls = preset.value.pulls
    local pullIdx = self.currentPullIdx or 1
    if not pulls[pullIdx] then return end
    local selected = self.pulls[pullIdx]
    if selected and selected._source and selected._source ~= pulls[pullIdx] then return end

    local changed = false
    for _, c in ipairs(self:GetLinkedClones(enemyIdx, cloneIdx)) do
        if SetCloneInPull(pulls, pullIdx, c.enemyIdx, c.cloneIdx, add) then
            changed = true
        end
    end
    if not changed then return end

    -- Tell the map's deferred refresh to re-render in place (no camera jump).
    self._editingPull = true

    -- Keep MDT's own window in sync if the user happens to have it open.
    local legacy = GetLegacyMDT()
    if legacy and legacy.main_frame and legacy.main_frame.IsShown and legacy.main_frame:IsShown() then
        pcall(function()
            if legacy.ReloadPullButtons then legacy:ReloadPullButtons() end
            if legacy.UpdateProgressbar then legacy:UpdateProgressbar() end
            if legacy.SetSelectionToPull and legacy.GetCurrentPull then
                legacy:SetSelectionToPull(legacy:GetCurrentPull())
            end
        end)
    end

    local instanceID = self._lastInstanceID
    local function RebuildEditedPulls()
        if H._lastInstanceID ~= instanceID or H._modernMDTLoading or H:GetCurrentMDTPreset() ~= preset then return end
        H._editingPull = true
        RefreshPulls(H, preset, true)
        if H.RefreshMapPopout then H:RefreshMapPopout(true) end
    end

    if self:IsModernMDT() then
        local db = self:GetMDTDB()
        -- Modern pull data comes from MDT's rendered pull list. Redraw MDT first
        -- or the helper would immediately read the old enemy quantities.
        if db and db.currentPreset and self:SelectModernPreset(db.currentPreset[db.currentDungeonIdx]) then
            C_Timer.After(0.2, RebuildEditedPulls)
            return
        end
    end
    RebuildEditedPulls()
end

------------------------------------------------------------------------
-- Auto-advance based on forces gained
------------------------------------------------------------------------
H.pullForcesAccum = 0

local function NeedsBossKill(pull)
    if not pull.hasBoss then return false end
    -- Keep the boss gate when the sidebar exposes only an aggregate flag.
    local miniBoss = false
    for _, enemy in ipairs(pull.enemies or {}) do
        if enemy.isBoss then
            if not enemy.isMiniBoss then return true end
            miniBoss = true
        end
    end
    return not miniBoss
end

function H:CheckAutoAdvance(oldForces, newForces)
    if not self.db.autoAdvance then return end
    local delta = newForces - oldForces
    if delta <= 0 then return end

    self.pullForcesAccum = self.pullForcesAccum + delta
    self:AdvanceSatisfiedPulls()
end

function H:AdvanceSatisfiedPulls()
    if not self.db.autoAdvance then return end
    local threshold = self.db.pullThreshold or 1
    while true do
        local pull = self.pulls[self.currentPullIdx]
        if not pull then return end
        if not pull.completed then
            -- Boss/trash combinations require both conditions, in either order.
            local boss = NeedsBossKill(pull)
            if boss and not pull.bossDefeated then return end
            -- Empty pulls left by moving mobs are safe to skip. Zero-forces
            -- enemies still need manual navigation because forces cannot track them.
            local empty = pull.enemies and #pull.enemies == 0
            if pull.totalForces <= 0 and not boss and not empty then return end
            if self.pullForcesAccum < pull.totalForces * threshold then return end
            pull.completed = true
            pull.incomplete = nil
            self.pullForcesAccum = math.max(0, self.pullForcesAccum - pull.totalForces)
        end
        -- Previously completed pulls must not consume forces a second time.
        if self.currentPullIdx >= #self.pulls then return end
        self.currentPullIdx = self.currentPullIdx + 1
    end
end

------------------------------------------------------------------------
-- Auto-advance boss pulls
------------------------------------------------------------------------
function H:CheckBossAdvance()
    if not self.db.autoAdvance then return end
    local pull = self.pulls[self.currentPullIdx]
    if not pull then
        self._pendingBossKills = (self._pendingBossKills or 0) + 1
        return
    end
    if NeedsBossKill(pull) and not pull.completed then
        pull.bossDefeated = true
        self:AdvanceSatisfiedPulls()
    end
end

function H:SetAutoAdvance(enabled)
    if self.db.autoAdvance == enabled then return end
    self.db.autoAdvance = enabled
    -- Resuming follows the selected pull from this point onward.
    self.pullForcesAccum = 0
    self._pendingBossKills = nil
    local pull = self.pulls[self.currentPullIdx]
    if pull then pull.incomplete = nil end
    if self.UpdateUI then self:UpdateUI() end
end

------------------------------------------------------------------------
-- Share route
------------------------------------------------------------------------
-- A different dungeon can stay open in MDT while the guide follows a run.
-- Never send that unrelated route just because the planner has focus.
local function PresetForAction()
    if H._modernMDTLoading then return nil end
    local expected = HasRun() and (H._modernExpectedDungeonIdx or H.dungeonIdx)
    local current = H:GetCurrentMDTPreset()
    if current and type(current.value) == "table"
        and (not expected or current.value.currentDungeonIdx == expected) then return current end
    local loaded = H._loadedPreset
    if expected and loaded and type(loaded.value) == "table" and loaded.value.currentDungeonIdx == expected then
        local db = H:GetMDTDB()
        local presets = db and db.presets and db.presets[expected]
        for _, preset in pairs(presets or {}) do
            if preset == loaded then return loaded end
        end
    end
end

function H:RunWithCurrentMDTPreset(actionName, callback)
    local preset = PresetForAction()
    if preset then return callback(preset) end

    if not self:IsModernMDT() then
        print(L["|cff00ccffMDTHelper|r: No active MDT preset"])
        return false
    end

    self._pendingPresetActions = self._pendingPresetActions or {}
    if self._pendingPresetActions[actionName] then return false end
    self._pendingPresetActions[actionName] = true
    local instanceID = self._lastInstanceID
    self:EnsureModernMDTReady(false, self._modernExpectedDungeonIdx)

    local attempts = 0
    local function PollPreset()
        attempts = attempts + 1
        if H._lastInstanceID ~= instanceID then
            H._pendingPresetActions[actionName] = nil
            return
        end
        local current = PresetForAction()
        if current then
            H._pendingPresetActions[actionName] = nil
            callback(current)
        elseif attempts < 100 then
            C_Timer.After(0.1, PollPreset)
        else
            H._pendingPresetActions[actionName] = nil
            print(L["|cff00ccffMDTHelper|r: MDT route data did not finish loading"])
        end
    end
    C_Timer.After(0, PollPreset)
    return false
end

local function GetGroupDistribution()
    return (UnitInRaid("player") and "RAID") or (IsInGroup() and "PARTY")
end

-- Sharing needs a payload and a clickable group message. A load or a bulk
-- transfer can outlast the window in which WoW allows sending the link.
local function ChatRestricted()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        print("|cff00ccffMDTHelper|r: " .. L["WoW is restricting chat. Try sharing again later."])
        return true
    end
end

-- Add the selected key level to the wire copy only. An export should not
-- silently change the original route's stored difficulty.
local function WithDifficulty(preset, db)
    if not db or not db.currentDifficulty then return preset end
    local data = {}
    for key, value in pairs(preset) do data[key] = value end
    data.difficulty = db.currentDifficulty
    return data
end

function H:ShareRoute()
    local distribution = GetGroupDistribution()
    if not distribution then
        print(L["|cff00ccffMDTHelper|r: You must be in a group to share"])
        return
    end
    if ChatRestricted() then return end

    self:RunWithCurrentMDTPreset("share", function(preset)
        -- Group membership may have changed while the load-on-demand UI loaded.
        if ChatRestricted() then return end
        distribution = GetGroupDistribution()
        if not distribution then
            print(L["|cff00ccffMDTHelper|r: You must be in a group to share"])
            return
        end
        local legacy = GetLegacyMDT()
        if legacy and legacy.SendToGroup then
            local ok = pcall(legacy.SendToGroup, legacy, distribution, false, preset)
            if not ok then
                print(L["|cff00ccffMDTHelper|r: Failed to share the MDT route"])
                return
            end
            print(L["|cff00ccffMDTHelper|r: Route shared to "] .. strlower(distribution))
            return
        end

        local api = self:GetMDTAPI()
        if not api or not api.SendCommMessage or not C_ChatInfo or not C_ChatInfo.SendChatMessage then
            print(L["|cff00ccffMDTHelper|r: MDT communication API is unavailable"])
            return
        end

        self:EnsureMDTPresetUID(preset)
        local export = self:EncodeMDTPreset(WithDifficulty(preset, self:GetMDTDB()), false)
        if not export then
            print(L["|cff00ccffMDTHelper|r: Failed to encode the MDT route"])
            return
        end

        -- Announce only after AceComm has finished sending the payload, with
        -- the same extra delivery delay as current MDT's own sender.
        -- MDT's receiver caches links under the English dungeon name, even on
        -- localized clients. A localized name here produces an unopenable link.
        local dungeonName
        if api.GetDungeonName then
            local ok, name = pcall(api.GetDungeonName, api, preset.value.currentDungeonIdx, true)
            if ok and not IsSecret(name) and type(name) == "string" then dungeonName = name end
        end
        local presetName = preset.text or L["Unknown"]
        local name, realm = UnitFullName("player")
        if IsSecret(name) or IsSecret(realm) or not name or not dungeonName or dungeonName == "" or dungeonName == "-" then
            print(L["|cff00ccffMDTHelper|r: Failed to share the MDT route"])
            return
        end
        if not realm or realm == "" then realm = GetRealmName():gsub("%s+", "") end
        local resolved = UnitFullName(name) -- preserve unusual character-name casing
        if not IsSecret(resolved) and resolved then name = resolved end
        local chatName = name .. "+" .. realm
        local msg = "[MDT_v2: " .. chatName .. " - " .. dungeonName .. ": " .. presetName .. "]"
        local announced = false
        local function OnProgress(_, bytesSent, bytesTotal, didSend)
            if announced or bytesSent ~= bytesTotal or didSend == false then return end
            announced = true
            C_Timer.After(0.5, function()
                if GetGroupDistribution() ~= distribution or ChatRestricted() then return end
                local ok, sent = pcall(C_ChatInfo.SendChatMessage, msg, distribution)
                if not ok or sent == false then
                    print("|cff00ccffMDTHelper|r: " .. L["The route link could not be posted to group chat."])
                    return
                end
                print(L["|cff00ccffMDTHelper|r: Route shared to "] .. strlower(distribution))
            end)
        end
        local ok = pcall(api.SendCommMessage, api, "MDTPreset", export, distribution, nil, "BULK", OnProgress)
        if not ok then
            print(L["|cff00ccffMDTHelper|r: Failed to send the MDT route"])
        end
    end)
end

-- Modern MDT knows how to include authorship, version and colorblind data.
-- Its API exports by UID, so fall back to the exact selected table if the
-- user's library contains more than one route with the same UID.
local function OfficialExport(api, db, preset)
    if not api or not api.ExportRoutes or not db or not db.presets or type(preset.uid) ~= "string" then return end
    for _, presets in pairs(db.presets) do
        for _, other in pairs(presets) do
            if type(other) == "table" and other ~= preset and other.uid == preset.uid then return end
        end
    end
    local ok, text = pcall(api.ExportRoutes, api, preset.uid)
    if ok and type(text) == "string" and text ~= "" then return text end
end

function H:CopyRouteString()
    self:RunWithCurrentMDTPreset("copy", function(preset)
        self:EnsureMDTPresetUID(preset)
        local db = self:GetMDTDB()
        local export
        if self:IsModernMDT() then
            export = OfficialExport(self:GetMDTAPI(), db, preset) or self:EncodeMDTPreset(WithDifficulty(preset, db), true)
        else
            -- Legacy serializers expect the original preset by identity.
            export = self:EncodeMDTPreset(preset, true)
        end
        if not export then
            print(L["|cff00ccffMDTHelper|r: Failed to encode the MDT route"])
            return
        end
        self:ShowRouteExport(export)
    end)
end

function H:ShowRouteExport(export)
    if not H.exportFrame then
        local UI = H.UI
        local ef = CreateFrame("Frame", "MDTHelperExport", UIParent, "BackdropTemplate")
        ef:SetSize(340, 100)
        ef:SetPoint("CENTER")
        ef:SetFrameStrata("DIALOG")
        ef:SetMovable(true)
        ef:EnableMouse(true)
        ef:SetClampedToScreen(true)
        ef:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        ef:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
        ef:SetScript("OnMouseDown", function(self, btn)
            if btn == "LeftButton" then self:StartMoving() end
        end)
        ef:SetScript("OnMouseUp", function(self) self:StopMovingOrSizing() end)

        local title = ef:CreateFontString(nil, "OVERLAY")
        UI.Font(title, 12)
        title:SetPoint("TOPLEFT", 10, -10)
        title:SetText(L["MDTHelper - Copy Route String"])
        UI.OnTheme(function()
            title:SetTextColor(unpack(UI.accent))
            ef:SetBackdropColor(unpack(UI.panel))
        end)
        local close = UI.Button(ef, "close", L["Close"], function() ef:Hide() end)
        close:SetPoint("TOPRIGHT", -5, -5)

        local editBox = CreateFrame("EditBox", nil, ef, "BackdropTemplate")
        editBox:SetSize(320, 24)
        editBox:SetPoint("TOPLEFT", 10, -34)
        UI.Font(editBox, 11)
        editBox:SetAutoFocus(true)
        editBox:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        editBox:SetBackdropColor(0.02, 0.02, 0.02, 1)
        editBox:SetBackdropBorderColor(0.2, 0.2, 0.2, 1)
        editBox:SetTextInsets(4, 4, 0, 0)
        editBox:SetScript("OnEscapePressed", function() ef:Hide() end)

        local hint = ef:CreateFontString(nil, "OVERLAY")
        UI.Font(hint, 11)
        hint:SetPoint("TOPLEFT", 10, -64)
        hint:SetTextColor(0.78, 0.8, 0.86)
        hint:SetText(L["Ctrl+C to copy, Esc to close"])

        if UISpecialFrames then table.insert(UISpecialFrames, "MDTHelperExport") end
        ef.editBox = editBox
        H.exportFrame = ef
    end

    H.exportFrame.editBox:SetText(export)
    H.exportFrame:Show()
    H.exportFrame.editBox:SetFocus()
    H.exportFrame.editBox:HighlightText()
end

------------------------------------------------------------------------
-- Auto-import: check if sender is party leader (not ourselves)
------------------------------------------------------------------------
function H:IsSenderPartyLeader(sender)
    if IsSecret(sender) or type(sender) ~= "string" or not IsInGroup() then return false end
    local localRealm = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName():gsub("%s+", "")
    local function NormalizeName(name, realm)
        if IsSecret(name) or IsSecret(realm) or not name then return nil end
        return (name .. "-" .. (realm and realm ~= "" and realm or localRealm)):gsub("%s+", ""):lower()
    end
    local senderName, senderRealm = sender:match("^([^-]+)%-(.+)$")
    local fullSender = NormalizeName(senderName or sender, senderRealm)
    if not fullSender or fullSender == NormalizeName(UnitFullName("player")) then return false end

    local inRaid = IsInRaid()
    local count = GetNumGroupMembers() - (inRaid and 0 or 1)
    for i = 1, count do
        local unit = (inRaid and "raid" or "party") .. i
        if UnitIsGroupLeader(unit) and fullSender == NormalizeName(UnitFullName(unit)) then
            return true
        end
    end
    return false
end

------------------------------------------------------------------------
-- Auto-import: hook MDT comm to receive leader routes
------------------------------------------------------------------------
local function IsIndex(value)
    return type(value) == "number" and value >= 1 and value < math.huge and value % 1 == 0
end

function H:IsValidRoute(preset)
    if type(preset) ~= "table" or type(preset.text) ~= "string" or preset.text == ""
        or type(preset.value) ~= "table" or type(preset.value.pulls) ~= "table" then return false end
    if preset.objects ~= nil and type(preset.objects) ~= "table" then return false end
    if preset.colorPaletteInfo ~= nil and type(preset.colorPaletteInfo) ~= "table" then return false end
    local value, count = preset.value, 0
    if not IsIndex(value.currentDungeonIdx) or not IsIndex(value.currentPull)
        or not IsIndex(value.currentSublevel) then return false end
    for pullIdx, pull in pairs(value.pulls) do
        if not IsIndex(pullIdx) or type(pull) ~= "table" then return false end
        count = count + 1
        for enemyIdx, clones in pairs(pull) do
            if enemyIdx == "color" then
                -- MDT stores RRGGBB strings. Some older presets use RGB tables.
                if not PullColor(clones) then return false end
            else
                if not IsIndex(enemyIdx) or type(clones) ~= "table" then return false end
                -- MDT itself leaves holes when a clone disappears in a patch.
                for k, cloneIdx in pairs(clones) do
                    if not IsIndex(k) or not IsIndex(cloneIdx) then return false end
                end
            end
        end
    end
    if value.currentPull > count then return false end
    for i = 1, count do if not value.pulls[i] then return false end end
    return true
end

local function MatchesRun(preset)
    if not HasRun() then return true end
    local idx = H.db.dungeonOverride or H._modernExpectedDungeonIdx or H.dungeonIdx
    return idx ~= nil and idx == preset.value.currentDungeonIdx
end

function H:ImportModernPreset(preset)
    if self._modernMDTLoading or not self:IsValidRoute(preset) or not MatchesRun(preset) then return false end
    local db = self:GetMDTDB()
    local dungeonIdx = preset.value.currentDungeonIdx
    local presets = db and db.presets and db.presets[dungeonIdx]
    if type(presets) ~= "table" or not db.currentPreset or not self:CanSelectModernPreset() then
        return false
    end
    if not SelectModernDungeon(dungeonIdx) then return false end

    -- Match the old auto-import behavior: create a copy, never overwrite one
    -- of the player's routes (including a route with the same incoming UID).
    -- Modern MDT treats every table in a pull as a clone list, and its
    -- HexToRGB reader requires a string. Convert validated legacy colors.
    for _, pull in ipairs(preset.value.pulls) do
        if type(pull.color) == "table" then
            local c = PullColor(pull.color)
            pull.color = string.format("%02x%02x%02x", math.floor(c[1]*255+0.5),
                math.floor(c[2]*255+0.5), math.floor(c[3]*255+0.5))
        end
    end
    preset.uid, preset.mdtHelperSeedID = nil, nil
    self:EnsureMDTPresetUID(preset)
    local names = {}
    for _, existing in pairs(presets) do
        if type(existing) == "table" then names[existing.text or ""] = true end
    end
    local originalName = preset.text
    local suffix = 2
    while names[preset.text] do
        preset.text = originalName .. " " .. suffix
        suffix = suffix + 1
    end

    local presetIdx = #presets + 1
    if type(presets[#presets]) == "table" and presets[#presets].value == 0 then
        presetIdx = #presets
    end
    table.insert(presets, presetIdx, preset)
    db.currentPreset[dungeonIdx] = presetIdx
    self._modernExpectedDungeonIdx = HasRun() and dungeonIdx or nil

    -- Refresh through the same exposed route list callback used by a player.
    -- It invokes MDT's own map/pull normalization and rendering.
    self:RefreshModernPresetList()
    self:SelectModernPreset(presetIdx)
    local instanceID = self._lastInstanceID
    C_Timer.After(0.2, function()
        if instanceID == H._lastInstanceID and H:GetCurrentMDTPreset() == preset and H._loadedPreset ~= preset then
            H:BuildRoute()
        end
    end)
    return true
end

function H:QueueModernPresetImport(preset, sender)
    if not self:IsValidRoute(preset) or not MatchesRun(preset) then return false end
    local api = self:GetMDTAPI()
    if not api or not api.GetDungeonName then return false end
    local ok, dungeonName = pcall(api.GetDungeonName, api, preset.value.currentDungeonIdx, true)
    if not ok or type(dungeonName) ~= "string" or dungeonName == "" or dungeonName == "-" then
        return false
    end
    self._pendingModernImport = { preset = preset, sender = sender, instance = self._lastInstanceID }
    self:EnsureModernMDTReady(false, preset.value.currentDungeonIdx)
    if self._modernImportPolling then return end
    self._modernImportPolling = true

    local attempts = 0
    local function PollImport()
        attempts = attempts + 1
        local pending = H._pendingModernImport
        if not pending or not H.db.autoImport or pending.instance ~= H._lastInstanceID
            or not MatchesRun(pending.preset) or not H:IsSenderPartyLeader(pending.sender) then
            H._pendingModernImport = nil
            H._modernImportPolling = nil
            return
        end
        if H:ImportModernPreset(pending.preset) then
            H._pendingModernImport = nil
            H._modernImportPolling = nil
            print(L["|cff00ccffMDTHelper|r: Auto-imported route from party leader"])
        elseif attempts < 100 then
            C_Timer.After(0.1, PollImport)
        else
            H._pendingModernImport = nil
            H._modernImportPolling = nil
            print(L["|cff00ccffMDTHelper|r: Could not auto-import the leader's route"])
        end
    end
    C_Timer.After(0, PollImport)
end

function H:OnMDTPresetReceived(prefix, message, distribution, sender)
    if prefix ~= "MDTPreset" or not self.db.autoImport then return end
    if distribution ~= "PARTY" and distribution ~= "RAID" and distribution ~= "INSTANCE_CHAT" then return end
    if not self:IsSenderPartyLeader(sender) or IsSecret(message) then return end
    local preset = self:DecodeMDTPreset(message)
    if not preset then return end

    local legacy = GetLegacyMDT()
    if legacy then
        if not legacy.ValidateImportPreset or not legacy.ImportPreset
            or not legacy:ValidateImportPreset(preset) or not MatchesRun(preset) then return end
        preset.uid, preset.mdtHelperSeedID = nil, nil
        legacy:ImportPreset(preset)
        self:BuildRoute()
        print(L["|cff00ccffMDTHelper|r: Auto-imported route from party leader"])
    else
        self:QueueModernPresetImport(preset, sender)
    end
end

local function OnModernPresetChanged()
    C_Timer.After(0.1, function()
        local preset = H:GetCurrentMDTPreset()
        if preset ~= H._observedMDTPreset then
            H._observedMDTPreset = preset
            PlannerChanged()
        end
    end)
end

function H:HookModernPresetChanges()
    if not self:IsModernMDT() then return false end
    if self._modernPresetChangesHooked then return true end

    -- MDT 6.3.10+ announces route switches, imports and deletes publicly.
    local api = self:GetMDTAPI()
    if api.RegisterRouteChangedCallback then
        self._modernPresetChangesHooked = true
        self._observedMDTPreset = self:GetCurrentMDTPreset()
        api:RegisterRouteChangedCallback(OnModernPresetChanged)
        return true
    end

    local dropdown = GetModernPresetDropdown()
    if not dropdown or not dropdown.SetValue then return false end

    self._modernPresetChangesHooked = true
    self._observedMDTPreset = self:GetCurrentMDTPreset()
    hooksecurefunc(dropdown, "SetValue", OnModernPresetChanged)
    return true
end

function H:HookMDTComm()
    if not self.commHooked then
        local aceComm = LibStub and LibStub("AceComm-3.0", true)
        if aceComm then
            -- A separate AceComm subscriber receives reassembled messages
            -- without replacing MDT's private receiver or missing long routes.
            local listener = {}
            aceComm:Embed(listener)
            listener:RegisterComm("MDTPreset", function(prefix, message, distribution, sender)
                H:OnMDTPresetReceived(prefix, message, distribution, sender)
            end)
            self.mdtCommListener = listener
            self.commHooked = true
        end
    end

    local legacy = GetLegacyMDT()
    if legacy and legacy.UpdatePresetDropDown and not self._legacyPresetHooked then
        self._legacyPresetHooked = true
        hooksecurefunc(legacy, "UpdatePresetDropDown", PlannerChanged)
    end

    self:HookModernPresetChanges()
    local api = self:GetMDTAPI()
    if self:IsModernMDT() and api.RegisterUIInitializer and not self._presetUIInitializerRegistered then
        self._presetUIInitializerRegistered = true
        api:RegisterUIInitializer(function()
            local attempts = 0
            local function PollDropdown()
                attempts = attempts + 1
                if not H:HookModernPresetChanges() and attempts < 100 then
                    C_Timer.After(0.1, PollDropdown)
                end
            end
            C_Timer.After(0, PollDropdown)
        end)
    end
end

------------------------------------------------------------------------
-- Navigation
------------------------------------------------------------------------
function H:AdvancePull()
    if self.currentPullIdx < #self.pulls then
        local pull = self.pulls[self.currentPullIdx]
        if pull then
            pull.completed = true; pull.incomplete = nil
        end
        self.currentPullIdx = self.currentPullIdx + 1
        self.pullForcesAccum = 0
        if self.UpdateUI then self:UpdateUI() end
    end
end

function H:RetreatPull()
    if self.currentPullIdx > 1 then
        self.currentPullIdx = self.currentPullIdx - 1
        self.pullForcesAccum = 0
        local pull = self.pulls[self.currentPullIdx]
        if pull then
            pull.completed = false
            pull.incomplete = nil
            pull.bossDefeated = nil
        end
        if self.UpdateUI then self:UpdateUI() end
    end
end

-- Compare the whole preset with the dungeon target. Earned forces already
-- include off-route kills, so never add them to the complete plan.
function H:GetRouteShortfall()
    local needed = self.totalForcesRequired
    if not needed or needed <= 0 or self.keyCompleted or self.totalForcesGained >= needed then return end
    local planned = 0
    for _, pull in ipairs(self.pulls) do planned = planned + pull.totalForces end
    if planned > 0 and planned < needed then return needed - planned, planned end
end

function H:GetPullCount() return #self.pulls end

function H:GetCompletedCount()
    local c = 0
    for _, p in ipairs(self.pulls) do if p.completed then c = c + 1 end end
    return c
end

------------------------------------------------------------------------
-- Guide and map preferences
------------------------------------------------------------------------
function H:SetOverlayEnabled(enabled)
    self.db.enabled = enabled
    if enabled and self.activeDungeon and self.db.mapOnly then self.db.mapPopout = true end
    if self.RefreshForcesOverlays then self:RefreshForcesOverlays() end
    if self.UpdateUI then self:UpdateUI() end
end

function H:ResetGuidePosition()
    self.db.framePoint, self.db.frameHeight, self.db.uiScale = nil, nil, 1
    self._positionRestored = nil
    if self.UpdateUI then self:UpdateUI() end
    print(L["|cff00ccffMDTHelper|r: Position and size reset to default"])
end

function H:PrepareMapRoute()
    if HasRun() then
        -- From here on a manual open or close takes precedence over the
        -- map visibility we saved when the role was first filtered.
        if pausedRun then pausedRun.mapOpen = false end
        EnsureRunRoute(false, pausedRun)
        return
    end
    -- A closed out-of-dungeon preview doesn't follow edits or route switches.
    -- Read MDT's current planner selection, without selecting a dungeon for it.
    if self._loadedPreset ~= self:GetCurrentMDTPreset() then ResetRun(true) end
    if not self:IsModernMDT() or self:EnsureModernMDTReady(false, nil) then self:BuildRoute() end
end

function H:SetMapOnly(enabled)
    self.db.mapOnly = enabled
    if enabled then
        self.db.mapPopout = true
        self:PrepareMapRoute()
    end
    if self.UpdateUI then self:UpdateUI() end
end

SLASH_MDTHELPER1 = "/mdthelper"
SLASH_MDTHELPER2 = "/mdth"
SlashCmdList["MDTHELPER"] = function(msg)
    local cmd = strlower(strtrim(msg))
    if cmd == "toggle" or cmd == "" then
        H:SetOverlayEnabled(not H.db.enabled)
        print("|cff00ccffMDTHelper|r: " .. (H.db.enabled and L["Enabled"] or L["Disabled"]))
    elseif cmd == "lock" then
        H.db.locked = not H.db.locked
        if H.UpdateUI then H:UpdateUI() end
        print(L["|cff00ccffMDTHelper|r: Frame "] .. (H.db.locked and L["locked"] or L["unlocked"]))
    elseif cmd == "min" then
        H.db.minimized = not H.db.minimized
        if H.UpdateUI then H:UpdateUI() end
        print("|cff00ccffMDTHelper|r: " .. (H.db.minimized and L["Minimized"] or L["Expanded"]))
    elseif cmd == "compact" then
        H.db.compactMode = not H.db.compactMode
        if H.UpdateUI then H:UpdateUI() end
        print("|cff00ccffMDTHelper|r: " .. (H.db.compactMode and L["Compact mode enabled"] or L["Compact mode disabled"]))
    elseif cmd == "next" then
        H:AdvancePull()
    elseif cmd == "prev" then
        H:RetreatPull()
    elseif cmd == "reset" then
        wipe(H.npcKills)
        H.currentPullIdx = 1
        H.pullForcesAccum = 0
        for _, pull in ipairs(H.pulls) do
            pull.completed = false
            pull.incomplete = nil
            pull.bossDefeated = nil
        end
        if H.UpdateUI then H:UpdateUI() end
        print(L["|cff00ccffMDTHelper|r: Reset pull progress"])
    elseif cmd == "pos" then
        H:ResetGuidePosition()
    elseif cmd == "settings" or cmd == "config" then
        H:ToggleSettings(true)
    elseif cmd == "eui" then
        H:ToggleSettings()
    elseif cmd == "minimap" then
        if H:SetMinimapShown(not H:IsMinimapShown()) then
            print("|cff00ccffMDTHelper|r: " .. L["Minimap Button"] .. " " .. (H:IsMinimapShown() and L["shown"] or L["hidden"]))
        else
            print("|cff00ccffMDTHelper|r: " .. L["The minimap button requires LibDataBroker and LibDBIcon."])
        end
    elseif cmd == "share" then
        H:ShareRoute()
    elseif cmd == "copy" then
        H:CopyRouteString()
    elseif cmd == "map" then
        if H.ToggleMapPopout then H:ToggleMapPopout() end
    elseif cmd == "maponly" then
        H:SetMapOnly(not H.db.mapOnly)
        print("|cff00ccffMDTHelper|r: " .. (H.db.mapOnly and L["Map only enabled"] or L["Map only disabled"]))
    elseif cmd == "autoimport" then
        H.db.autoImport = not H.db.autoImport
        print(L["|cff00ccffMDTHelper|r: Auto-import leader route "] .. (H.db.autoImport and L["enabled"] or L["disabled"]))
    elseif cmd == "status" then
        print("|cff00ccffMDTHelper|r: " .. (H.db.enabled and L["Enabled"] or L["Disabled"]))
        print(L["  Active: "] .. tostring(H.activeDungeon))
        if H.db.enabled and not H.activeDungeon then
            local _, _, filter = DungeonContext()
            if filter == "includeNonMythic" then
                print(L["This difficulty is hidden. Open /mdth settings and choose Filters to include non-Mythic dungeons."])
            elseif filter then
                print(L["Your role is hidden. Open /mdth settings and choose Filters to enable it."])
            end
        end
        print(L["  Pulls: "] .. H:GetCompletedCount() .. "/" .. H:GetPullCount())
        print(L["  Current: "] .. H.currentPullIdx)
        local missing = H:GetRouteShortfall()
        if missing then print(string.format(L["Route short by %d forces"], missing)) end
    else
        print("|cff00ccffMDTHelper|r: /mdth [toggle|lock|min|compact|next|prev|reset|pos|settings|eui|minimap|share|copy|map|maponly|autoimport|status]")
    end
    if H.RefreshSettings then H:RefreshSettings() end
end

MDTHelper = H
