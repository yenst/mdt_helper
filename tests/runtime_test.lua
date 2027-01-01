-- Run from the repository root with lua5.1 tests/runtime_test.lua.
-- Exercise real Core handlers, including the deferred modern planner load.
local passed = 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    passed = passed + 1
    print("PASS " .. name)
end

local function route()
    return { value = { currentDungeonIdx = 1, pulls = { { { 1 } }, { { 2 } }, { { 3 } } } } }
end

local function setup()
    local frames, timers = {}, {}
    local s = { instanceID = 123, name = "Kings' Rest", kind = "party", difficulty = 8,
        criteria = {}, secret = {}, shown = 0, updates = 0 }
    local H = {}
    _G.MDTHelperDB, _G.MDT, _G.MDTFrame = nil, nil, nil
    _G.SlashCmdList = {}
    _G.GetLocale = function() return "enUS" end
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
    _G.issecretvalue = function(value) return value == s.secret end
    _G.CreateFrame = function()
        local frame = { events = {} }
        function frame:RegisterEvent(event) self.events[event] = true end
        function frame:UnregisterEvent(event) self.events[event] = nil end
        function frame:SetScript(_, callback) self.callback = callback end
        frames[#frames + 1] = frame
        return frame
    end
    _G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    function s:flush()
        local limit = 250
        while #timers > 0 do
            limit = limit - 1
            assert(limit > 0, "timer loop did not finish")
            table.remove(timers, 1)()
        end
    end
    function s:emit(event, arg)
        for _, frame in ipairs(frames) do
            if frame.events[event] then frame.callback(frame, event, arg) end
        end
    end
    _G.IsInInstance = function() return s.instanceID ~= nil end
    _G.GetInstanceInfo = function() return s.name, s.kind, s.difficulty, "", 5, 0, false, s.instanceID end
    _G.UnitGroupRolesAssigned = function(unit) assert(unit == "player"); return s.assignedRole end
    _G.C_SpecializationInfo = { GetSpecialization = function() return s.spec end }
    _G.GetSpecialization = nil
    _G.GetSpecializationRole = function(i) assert(i and i ~= s.secret and i > 0); return s.specRole end
    _G.InCombatLockdown = function() return s.combat end
    _G.C_ChallengeMode = {
        IsChallengeModeActive = function() return s.activeKey end,
        GetActiveChallengeMapID = function() return s.challengeID end,
        GetMapUIInfo = function(id) assert(id ~= s.secret); return s.challenge end,
    }
    _G.C_Scenario = { GetStepInfo = function() return nil, nil, #s.criteria end }
    _G.C_ScenarioInfo = { GetCriteriaInfo = function(i) return s.criteria[i] end }
    function s:forces(value, bosses)
        self.criteria = { { isWeightedProgress = true, quantityString = tostring(value), totalQuantity = 1000 } }
        for i = 1, bosses or 0 do self.criteria[i + 1] = { completed = true } end
        self:emit("SCENARIO_CRITERIA_UPDATE")
    end
    s.db = { currentDungeonIdx = 1, currentPreset = { 1 }, presets = { { route(), route() } } }
    s.items = {}
    for i = 1, 3 do
        s.items[i] = { kind = "pull", forces = 100,
            portraits = { { enemyIdx = 1, npcId = 101, name = "Guard", count = 100, quantity = 1 } } }
    end
    local list = { kitProps = { id = "pulls", items = s.items } }
    local planner = { alpha = 0.8, shown = false, sidePanel = { GetChildren = function() return list end } }
    function planner:HookScript(event, callback) self[event] = callback end
    function planner:SetAlpha(alpha) self.alpha = alpha end
    function planner:GetAlpha() return self.alpha end
    function planner:IsShown() return self.shown end
    function planner:Show() self.shown = true; if self.OnShow then self:OnShow() end end
    function planner:Hide() self.shown = false; if self.OnHide then self:OnHide() end end
    s.planner = planner
    _G.MythicDungeonToolsAPI = {
        GetDB = function() return s.db end,
        GetDungeonSublevels = function() return { [1] = { "Main" }, [201] = { "Wing" } } end,
        GetDungeonName = function(_, idx)
            if idx == 1 then return "|cffabcdefKing’s Rest|r" end
            if idx == 201 then return "East Wing" end
            error("Unexpected dungeon probe")
        end,
        GetEnemyForces = function() return 100, 800 end,
        RegisterRouteChangedCallback = function(_, callback) s.routeChanged = callback end,
        ShowInterface = function()
            s.shown = s.shown + 1
            _G.MDTFrame = planner
            planner:Show()
        end,
    }
    assert(loadfile("MDTHelper/Locales.lua"))("MDTHelper", H)
    assert(loadfile("MDTHelper/Core.lua"))("MDTHelper", H)
    H.UpdateUI = function() s.updates = s.updates + 1 end
    H.RefreshForcesOverlays = function() s.overlayActive = H.activeDungeon end
    s:emit("ADDON_LOADED", "MDTHelper")
    return H, s
end

test("the default filters keep leveling dungeons idle, including map-only and delayed difficulty", function()
    for _, difficulty in ipairs({1, 2, 24, 205, 216, 0, false}) do
        local H, s = setup()
        H.db.mapOnly = true
        s.difficulty = difficulty or nil
        s:emit("PLAYER_ENTERING_WORLD")
        s:emit("ZONE_CHANGED_NEW_AREA")
        s:forces(125)
        s:flush()
        assert(not H.activeDungeon and not H.db.mapPopout and not s.overlayActive, tostring(difficulty))
        assert(H.db.enabled and H.db.mapOnly and not H._modernMDTLoading)
        assert(s.shown == 0 and #H.pulls == 0 and H.totalForcesGained == 0)
    end
end)

test("non-Mythic opt-in still requires a real party instance", function()
    for _, kind in ipairs({"none", "scenario", "raid", "arena", "pvp", "party"}) do
        local H, s = setup()
        H.db.includeNonMythic = true
        s.kind, s.activeKey = kind, true
        if kind == "party" then s.instanceID = nil end
        H:CheckInstance()
        s:emit("CHALLENGE_MODE_START")
        s:flush()
        assert(not H.activeDungeon and not H.db.mapPopout and s.shown == 0)
    end
    for _, difficulty in ipairs({1, 2, 24, 205, 216}) do
        local H, s = setup()
        H.db.includeNonMythic, s.difficulty = true, difficulty
        H:CheckInstance()
        s:flush()
        assert(H.activeDungeon and H.db.mapPopout and s.shown == 1 and #H.pulls == 3)
    end
end)

test("difficulty updates and keystone insertion can activate without another zone notification", function()
    for _, event in ipairs({"PLAYER_DIFFICULTY_CHANGED", "CHALLENGE_MODE_START"}) do
        local H, s = setup()
        s.difficulty = 0
        s:emit("PLAYER_ENTERING_WORLD")
        assert(not H.activeDungeon)
        if event == "PLAYER_DIFFICULTY_CHANGED" then s.difficulty = 23 end
        s:emit(event)
        s.difficulty = 8
        s:emit("PLAYER_DIFFICULTY_CHANGED")
        s:flush()
        assert(H.activeDungeon and H.db.mapPopout and s.shown == 1 and #H.pulls == 3)
    end
    local H, s = setup()
    s.difficulty, s.activeKey = nil, true
    s:forces(144)
    H:CheckInstance()
    s:flush()
    assert(H.activeDungeon and H.currentPullIdx == 2 and H.pullForcesAccum == 44)
end)

test("role choices are independent and an assigned role wins over a conflicting specialization", function()
    local choices = { TANK="showAsTank", HEALER="showAsHealer", DAMAGER="showAsDPS" }
    for role, key in pairs(choices) do
        local H, s = setup()
        s.assignedRole, s.spec, s.specRole = role, 2, role == "TANK" and "HEALER" or "TANK"
        H.db[key] = false
        H:CheckInstance()
        assert(not H.activeDungeon and not H.db.mapPopout and s.shown == 0)
        s.assignedRole = s.specRole
        s:emit("PLAYER_ROLES_ASSIGNED")
        s:flush()
        assert(H.activeDungeon and H.db.mapPopout and #H.pulls == 3)
    end
end)

test("unassigned and restricted roles use the player specialization, or stay available if unknown", function()
    local H, s = setup()
    H.db.showAsDPS = false
    s.assignedRole, s.spec, s.specRole = "NONE", 1, "DAMAGER"
    H:CheckInstance()
    assert(not H.activeDungeon)
    s.specRole = "HEALER"
    s:emit("PLAYER_SPECIALIZATION_CHANGED", "party1")
    assert(not H.activeDungeon)
    s:emit("PLAYER_SPECIALIZATION_CHANGED", "player")
    s:flush()
    assert(H.activeDungeon)
    s.assignedRole, s.specRole = s.secret, "DAMAGER"
    s:emit("ROLE_CHANGED_INFORM")
    assert(not H.activeDungeon)
    s.spec = s.secret
    s:emit("PLAYER_SPECIALIZATION_CHANGED", "player")
    assert(H.activeDungeon)

    H, s = setup()
    H.db.showAsHealer = false
    GetSpecialization, C_SpecializationInfo = C_SpecializationInfo.GetSpecialization, nil
    s.spec, s.specRole = 1, "HEALER"
    H:CheckInstance()
    assert(not H.activeDungeon)
    s.specRole = s.secret
    s:emit("PLAYER_SPECIALIZATION_CHANGED", "player")
    assert(H.activeDungeon)
end)

test("roster updates pick up delayed roles and fall back to specialization info", function()
    local H, s = setup()
    H.db.showAsDPS = false
    s.difficulty, s.activeKey = s.secret, s.secret
    H:CheckInstance()
    assert(not H.activeDungeon)
    s.difficulty, s.activeKey = 23, false
    GetSpecializationRole = nil
    C_SpecializationInfo.GetSpecializationInfo = function(index)
        assert(index == 1)
        return 10, "Example", "", 0, "DAMAGER"
    end
    s.assignedRole, s.spec = "NONE", 1
    s:emit("PLAYER_DIFFICULTY_CHANGED")
    assert(not H.activeDungeon and s.shown == 0)
    s.assignedRole = "TANK"
    s:emit("GROUP_ROSTER_UPDATE")
    s:flush()
    assert(H.activeDungeon and #H.pulls == 3)
    s.difficulty = 0
    s:emit("GROUP_ROSTER_UPDATE")
    assert(H.activeDungeon, "a partial roster update must not end the run")
    s.difficulty, s.assignedRole = 23, "NONE"
    s:emit("GROUP_ROSTER_UPDATE")
    assert(not H.activeDungeon and not H.db.mapPopout)
end)

test("role and difficulty notifications never close manual previews or reload unchanged runs", function()
    for _, outside in ipairs({true, false}) do
        local H, s = setup()
        if outside then s.instanceID = nil else s.difficulty = 2 end
        H.db.showAsHealer, s.assignedRole = false, "HEALER"
        H:CheckInstance()
        H:SetMapOnly(true)
        assert(H._modernMDTLoading)
        s:emit("PLAYER_ROLES_ASSIGNED")
        s:flush()
        local updates, first = s.updates, H.pulls[1]
        s:emit("PLAYER_DIFFICULTY_CHANGED")
        s:emit("PLAYER_SPECIALIZATION_CHANGED", "player")
        assert(not H.activeDungeon and H.db.mapPopout and first and H.pulls[1] == first)
        assert(s.shown == 1 and s.updates == updates)
    end
    local H, s = setup()
    s.assignedRole, H.db.showAsHealer = "TANK", false
    H:CheckInstance()
    s:flush()
    H.db.mapPopout = false
    s:forces(135)
    local updates = s.updates
    for _ = 1, 10 do s:emit("PLAYER_ROLES_ASSIGNED"); s:emit("PLAYER_DIFFICULTY_CHANGED") end
    assert(s.updates == updates and s.shown == 1 and not H.db.mapPopout and H.currentPullIdx == 2)
end)

test("a temporary role filter preserves a run, catches up once and respects a closed map", function()
    local H, s = setup()
    H.db.showAsDPS, s.assignedRole, s.activeKey = false, "TANK", true
    H:CheckInstance()
    s:flush()
    s:forces(125)
    local second = H.pulls[2]
    H.db.mapPopout, H.db.dungeonOverride = false, 1
    s.assignedRole = "DAMAGER"
    s:emit("ROLE_CHANGED_INFORM")
    assert(not H.activeDungeon and not s.overlayActive and not H.db.mapPopout)
    s:forces(160)
    s:emit("ZONE_CHANGED_NEW_AREA")
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s:flush()
    assert(H.activeDungeon and s.overlayActive and H.pulls[2] == second and H.currentPullIdx == 2)
    assert(H.db.dungeonOverride == 1 and not H.db.mapPopout and s.shown == 1)
    assert(H.totalForcesGained == 160 and H.pullForcesAccum == 60)
    s.assignedRole = "DAMAGER"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s.instanceID = nil
    s:emit("ZONE_CHANGED_NEW_AREA")
    assert(not H.activeDungeon and not H.db.dungeonOverride and not H._lastInstanceID and #H.pulls == 0)
end)

test("filtering during deferred sync restores the planner and invalidates the old load", function()
    local H, s = setup()
    H.db.showAsHealer, s.assignedRole = false, "TANK"
    s:emit("PLAYER_ENTERING_WORLD")
    assert(H._modernMDTLoading)
    s.assignedRole = "HEALER"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s:flush()
    assert(not H.activeDungeon and not H._modernMDTLoading and not H.db.mapPopout)
    assert(not s.planner.shown and s.planner.alpha == 1 and #H.pulls == 0)
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s:flush()
    assert(H.activeDungeon and H.db.mapPopout and #H.pulls == 3)

    -- An interrupted redraw can also have a complete, older route on screen.
    s:forces(125)
    local last = table.remove(s.items)
    H:BuildRoute()
    assert(H._modernMDTLoading)
    s.assignedRole = "HEALER"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s:flush()
    assert(not H._modernMDTLoading and H._modernExpectedDungeonIdx == 1)
    last.forces, s.items[3] = 220, last
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    s:flush()
    assert(H.pulls[3].totalForces == 220 and H.currentPullIdx == 2 and H.pullForcesAccum == 25)
end)

local function pauseRun()
    local H, s = setup()
    H.db.showAsDPS, s.assignedRole, s.activeKey = false, "TANK", true
    H:CheckInstance()
    s:flush()
    s:forces(125)
    s.assignedRole = "DAMAGER"
    s:emit("PLAYER_ROLES_ASSIGNED")
    assert(not H.activeDungeon and not H.db.mapPopout)
    return H, s
end

test("a filtered run follows planner edits and switches without reopening the planner", function()
    local H, s = pauseRun()
    s.planner:Show()
    s.items[2].forces = 255
    s.planner:Hide()
    s:flush()
    assert(not H.activeDungeon and not H.db.mapPopout)
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    assert(H.pulls[2].totalForces == 255 and H.currentPullIdx == 2 and H.pullForcesAccum == 25)
    s.assignedRole = "DAMAGER"
    s:emit("GROUP_ROSTER_UPDATE")
    s.db.currentPreset[1] = 2
    s.routeChanged(1, 2)
    s:flush()
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    assert(H._loadedPreset == s.db.presets[1][2] and H.currentPullIdx == 1)
    assert(H.totalForcesGained == 125 and H.pullForcesAccum == 0 and s.shown == 1)
end)

test("a key can finish and restart with a manual map open while the guide is filtered", function()
    local H, s = pauseRun()
    H:SetMapOnly(true)
    s:emit("CHALLENGE_MODE_COMPLETED")
    assert(H.keyCompleted and H:GetCompletedCount() == 3 and not H.activeDungeon)
    for _, event in ipairs({"CHALLENGE_MODE_RESET", "CHALLENGE_MODE_START"}) do
        local updates = s.updates
        s:emit(event)
        s:flush()
        assert(s.updates > updates and not H.keyCompleted and H:GetCompletedCount() == 0)
        assert(H.currentPullIdx == 1 and H.totalForcesGained == 0 and not H.activeDungeon)
        assert(H.db.mapPopout and #H.pulls == 3 and s.shown == 1)
    end
    s:forces(36)
    s.assignedRole = "HEALER"
    s:emit("ROLE_CHANGED_INFORM")
    assert(H.activeDungeon and H.db.mapPopout and H.pullForcesAccum == 36)
end)

test("manual previews in a filtered unknown dungeon do not inherit an unrelated planner route", function()
    local H, s = setup()
    s.name, s.assignedRole, H.db.showAsDPS = "Unknown instance", "TANK", false
    H:CheckInstance()
    s.assignedRole = "DAMAGER"
    s:emit("PLAYER_ROLES_ASSIGNED")
    H:SetMapOnly(true)
    s:flush()
    assert(not H.activeDungeon and #H.pulls == 0 and s.shown == 0)
    s.assignedRole = "TANK"
    s:emit("PLAYER_ROLES_ASSIGNED")
    assert(H.activeDungeon and #H.pulls == 0 and s.shown == 0)
end)

test("deferred route receives early gains once and respects scenario totals", function()
    local H, s = setup()
    s:emit("PLAYER_ENTERING_WORLD")
    assert(H._modernMDTLoading and #H.pulls == 0 and s.shown == 1 and s.overlayActive)
    s:forces(150)
    s:flush()
    assert(H.currentPullIdx == 2 and H.pullForcesAccum == 50 and H.pulls[1].completed)
    assert(H.totalForcesGained == 150 and H.totalForcesRequired == 1000)
    assert(not s.planner.shown and not H._modernMDTLoading)
    local updates = s.updates
    s:forces(150)
    assert(s.updates == updates and H.pullForcesAccum == 50)
    s:forces(120)
    s:forces(200)
    assert(H.currentPullIdx == 3 and H.pullForcesAccum == 0)
end)

test("reloading during combat replays forces and all completed bosses once", function()
    local H, s = setup()
    s.activeKey, s.combat = true, true
    s.items[1].isBoss, s.items[2].isBoss = true, true
    s:forces(220, 2)
    s:emit("PLAYER_ENTERING_WORLD")
    s:flush()
    assert(H.currentPullIdx == 3 and H.pullForcesAccum == 20)
    assert(H.inCombat and H.combatForcesSnapshot == 220)
    s:forces(230, 2)
    assert(H.pullForcesAccum == 30 and H.combatForcesSnapshot == 220)
end)

test("restart in the same instance clears key state but respects a closed map", function()
    local H, s = setup()
    H:CheckInstance()
    s:flush()
    H.db.mapPopout = false
    s:forces(105, 1)
    s:emit("PLAYER_REGEN_ENABLED")
    assert(H.pulls[2].incomplete)
    s:emit("CHALLENGE_MODE_COMPLETED")
    assert(H.keyCompleted and H:GetCompletedCount() == 3 and not H.pulls[2].incomplete)
    s:emit("CHALLENGE_MODE_RESET")
    assert(not H.keyCompleted and H.currentPullIdx == 1 and H:GetCompletedCount() == 0)
    assert(not next(H.completedCriteria) and H.totalForcesGained == 0)
    s:forces(20, 1)
    s:emit("CHALLENGE_MODE_START")
    s:forces(50)
    assert(H.pullForcesAccum == 50 and not H.db.mapPopout and not next(H.completedCriteria))
    assert(s.shown == 1)
end)

test("direct party change resets the run and leaving cancels deferred work", function()
    local H, s = setup()
    H:CheckInstance()
    s:flush()
    s:forces(120, 1)
    s:emit("CHALLENGE_MODE_COMPLETED")
    H.db.dungeonOverride, s.instanceID = 1, 222
    H:CheckInstance()
    assert(not H.keyCompleted and not H.db.dungeonOverride and not next(H.completedCriteria))
    assert(H.currentPullIdx == 1 and H.totalForcesGained == 0 and H.totalForcesRequired == 0)
    assert(H._modernMDTLoading and s.planner.alpha == 0)
    s.instanceID = nil
    H:CheckInstance()
    s:flush()
    assert(not H.activeDungeon and not s.overlayActive and not H._modernMDTLoading and #H.pulls == 0)
    assert(not s.planner.shown and s.planner.alpha == 1)
end)

test("completion before planner readiness still marks the final route done", function()
    local H, s = setup()
    H:CheckInstance()
    s:emit("CHALLENGE_MODE_COMPLETED")
    assert(H.currentPullIdx == 1)
    s:flush()
    assert(H.currentPullIdx == 3 and H:GetCompletedCount() == 3 and H.totalForcesGained == 800)
end)

test("closing an already-open planner preserves progress through edits and reordering", function()
    local H, s = setup()
    _G.MDTFrame = s.planner
    s.planner:Show()
    H:CheckInstance()
    s:flush()
    assert(s.planner.shown and s.planner.alpha == 0.8 and s.shown == 0)
    s:forces(125)
    H.pulls[2].bossDefeated = true
    s:emit("PLAYER_REGEN_ENABLED")
    local pulls = s.db.presets[1][1].value.pulls
    pulls[2], pulls[3] = pulls[3], pulls[2]
    H:TogglePullMob(1, 4, true)
    assert(#pulls[2][1] == 1, "stale map changed a different pull")
    s.planner:Hide()
    s:flush()
    assert(H.currentPullIdx == 3 and H.pullForcesAccum == 25 and H.pulls[1].completed)
    assert(H.pulls[3].bossDefeated and H.pulls[3].incomplete and not H.pulls[2].incomplete)
    table.remove(pulls, 3)
    H:BuildRoute()
    assert(H.currentPullIdx == 2 and H.pullForcesAccum == 0 and not H.pulls[2].completed)
end)

test("switching presets resets route progress without crediting old forces", function()
    local H, s = setup()
    H:CheckInstance()
    s:flush()
    s:forces(125)
    s.db.currentPreset[1] = 2
    H:TogglePullMob(1, 4, true)
    assert(#s.db.presets[1][2].value.pulls[1][1] == 1, "stale map changed a different preset")
    s.routeChanged(1, 2)
    s:flush()
    assert(H.currentPullIdx == 1 and H.totalForcesGained == 125 and H.pullForcesAccum == 0)
    assert(H:GetCompletedCount() == 0 and H.totalForcesRequired == 1000)
    s:forces(135)
    assert(H.pullForcesAccum == 10)
end)

-- The sidebar is ready before modern MDT finishes creating enemy buttons.
local function partialMap()
    local H, s = setup()
    MDTFrame = s.planner
    H.db.mapPopout = true
    local preset = s.db.presets[1][1]
    preset.value.currentSublevel = 1
    local enemy = { id=101, name="Guard", count=100, clones={
        { x=50, y=-60 }, { x=500, y=-260 }, { x=380, y=-95 },
    } }
    local children = {}
    for i, clone in ipairs(enemy.clones) do
        children[i] = { enemyIdx=1, cloneIdx=i, data=enemy, clone=clone, shown=i == 1,
            IsShown=function(self) return self.shown end }
    end
    s.reads = 0
    s.planner.mapPanelFrame = { GetChildren=function()
        s.reads = s.reads + 1
        return unpack(children)
    end }
    H:BuildRoute()
    assert(#H.pulls[1].clonePositions == 1 and #H.pulls[2].clonePositions == 0)
    return H, s, children, preset
end

test("late map buttons restore the selected pack without losing progress", function()
    local H, s, children = partialMap()
    H.currentPullIdx, H.pullForcesAccum, H.pulls[1].completed = 2, 45, true
    C_Timer.After(0, function() children[2].shown, children[3].shown = true, true end)
    s:flush()
    assert(#H.allClonePositions[1] == 3 and H.pulls[2].clonePositions[1].x == 500)
    assert(H.currentPullIdx == 2 and H.pulls[1].completed and H.pullForcesAccum == 45)
    assert(s.shown == 0 and not H._modernMDTLoading)
    local reads = s.reads
    H:BuildRoute()
    s:flush()
    assert(s.reads == reads + 1, "A complete map should need only one read")
end)

test("full route picks up late unplanned enemies for map edits after all pulls are visible", function()
    local H, s, children = partialMap()
    H.db.mapFullRoute = true
    children[2].shown, children[3].shown = true, true
    H:BuildRoute()
    assert(#H.allClonePositions[1] == 3)
    H.currentPullIdx = 2
    local extra = { id=102, name="Scout", count=5, clones={{ x=210, y=-125 }} }
    children[4] = { enemyIdx=2, cloneIdx=1, data=extra, clone=extra.clones[1] }
    s:flush()
    assert(#H.allClonePositions[1] == 4 and H.mdtEnemies[2] == extra)
    assert(#H.pulls[2].clonePositions == 1 and H.currentPullIdx == 2 and s.reads <= 5)
end)

test("missing and off-floor map positions stop retrying and never switch the planner", function()
    local H, s, children = partialMap()
    children[2].clone.sublevel, children[2].shown = 2, true
    local pull = H.pulls[1]
    s:flush()
    assert(s.reads > 1 and s.reads <= 5 and s.shown == 0)
    assert(H.pulls[1] == pull and #H.pulls[2].clonePositions == 0)
    for _, action in ipairs({"close", "preset", "floor", "panel", "rebuild"}) do
        local h, state, buttons, preset = partialMap()
        buttons[2].shown, buttons[3].shown = true, true
        if action == "close" then h.db.mapPopout = false
        elseif action == "preset" then state.db.currentPreset[1] = 2
        elseif action == "floor" then preset.value.currentSublevel = 2
        elseif action == "panel" then state.planner.mapPanelFrame = nil
        else h:BuildRoute() end
        local before, reads = h.pulls[1], state.reads
        state:flush()
        assert(h.pulls[1] == before and reads == state.reads and state.shown == 0, action)
    end
end)

test("kit totals and boss flag survive capped off-floor portraits", function()
    local H, s = setup()
    s.items[1].forces, s.items[1].isBoss = 130, true
    H:CheckInstance()
    s:flush()
    assert(H.pulls[1].totalForces == 130 and H.pulls[1].hasBoss)
    s:forces(130)
    assert(H.currentPullIdx == 1)
    s:forces(130, 1)
    assert(H.currentPullIdx == 2 and H.pullForcesAccum == 0)
end)

test("off-floor portraits use per-pull values", function()
    local H, s = setup()
    s.items[2].portraits[1].count, s.items[2].forces = 8, 8
    H:CheckInstance()
    s:flush()
    assert(H.pulls[2].enemies[1].forces == 8)
end)

for _, mode in ipairs({ "modern", "legacy" }) do
    test(mode .. " clones retain zero and custom forces, and minibosses grant forces only", function()
        local H, s = setup()
        local enemy = { id = 101, name = "Guard", count = 4, instanceID = 1202, isBoss = true, clones = {
            { x = 1, y = 2 }, { x = 2, y = 3, count = 6 }, { x = 3, y = 4, count = 0 },
        } }
        local preset = s.db.presets[1][1]
        preset.value.pulls[1][1] = { 1, 2, 3 }
        preset.value.pulls[1].color = "00ff80"
        if mode == "modern" then
            local children = { { data = true } }
            for idx, clone in ipairs(enemy.clones) do
                children[#children + 1] = { enemyIdx = 1, cloneIdx = idx, data = enemy, clone = clone }
            end
            s.items[1].forces, s.items[1].isBoss = 10, true
            s.planner.mapPanelFrame = { GetChildren = function() return unpack(children) end }
            _G.MDTFrame = s.planner
        else
            _G.MDT = {
                GetCurrentPreset = function() return preset end, GetDB = function() return s.db end,
                dungeonEnemies = { { enemy } }, dungeonTotalCount = { { normal = 800 } },
            }
        end
        H:BuildRoute()
        local first = H.pulls[1]
        assert(first.hasBoss and first.totalForces == 10 and #first.enemies == 3)
        assert(first.color[1] == 0 and first.color[2] == 1 and first.color[3] == 128 / 255)
        assert(#first.clonePositions == 3)
        for _, pos in ipairs(first.clonePositions) do
            assert(pos.forces == (enemy.clones[pos.cloneIdx].count or enemy.count))
        end
        H:CheckAutoAdvance(0, 10)
        assert(H.currentPullIdx == 2 and not first.bossDefeated)
        enemy.encounterID = 90
        H:BuildRoute()
        H:CheckAutoAdvance(10, 110)
        assert(H.currentPullIdx == 2, "an encounter must wait for boss credit")
        H:CheckBossAdvance()
        assert(H.currentPullIdx == 3)
    end)
end

test("criteria accept formatted counts, reject unavailable values and choose one total", function()
    local H, s = setup()
    H.activeDungeon = true
    s.criteria = {
        { isWeightedProgress = true, totalQuantity = 2000, quantityString = "1,111 / 2,000" },
        { isWeightedProgress = true, totalQuantity = 100, quantityString = "50" },
    }
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.totalForcesGained == 1111 and H.pullForcesAccum == 1111)
    s.criteria[2] = nil
    s.criteria[1].quantityString = "1.200%"
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.totalForcesGained == 1200)
    s.criteria[1].quantityString = "1280.5%"
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.totalForcesGained == 1280.5)
    s.criteria[1].quantityString, s.criteria[1].quantity = nil, 75
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.totalForcesGained == 1500)
    s.criteria[1].quantityString, s.criteria[1].quantity = s.secret, 90
    s:emit("SCENARIO_CRITERIA_UPDATE")
    s.criteria[1].quantityString, s.criteria[1].quantity = nil, nil
    s:emit("SCENARIO_CRITERIA_UPDATE")
    assert(H.totalForcesGained == 1500 and H.pullForcesAccum == 1500)
end)

test("challenge wing takes priority and unknown instances do not reuse old routes", function()
    local H, s = setup()
    assert(H:GetModernInstanceDungeonIdx() == 1)
    s.challengeID, s.challenge = 22, "East Wing"
    assert(H:GetModernInstanceDungeonIdx() == 201 and #H:GetDungeonList() == 2)
    s.challengeID = s.secret
    assert(H:GetModernInstanceDungeonIdx() == 1)
    s.name = "Unrelated Party Instance"
    H:CheckInstance()
    s:flush()
    assert(#H.pulls == 0 and s.shown == 0)
end)

test("closing an already loaded planner refreshes a visible preview after in-place edits", function()
    local H, s = setup()
    MDTFrame = s.planner
    H.db.mapPopout = true
    H:PrepareMapRoute()
    assert(H.pulls[2].totalForces == 100)
    H.currentPullIdx = 2
    s.planner:Show()
    s.items[2].forces = 222
    s.planner:Hide()
    s:flush()
    assert(H.pulls[2].totalForces == 222 and H.currentPullIdx == 2 and s.shown == 0)
    s.planner:Show()
    s.items[2].forces = 333
    s.planner:Hide()
    H.db.mapPopout = false
    s:flush()
    assert(H.pulls[2].totalForces == 222, "closed preview should not rebuild")
end)

test("a previous out-of-dungeon import never pins the planner to its dungeon", function()
    local H, s = setup()
    MDTFrame = s.planner
    H.db.mapPopout, H._modernExpectedDungeonIdx = true, 201
    H:BuildRoute()
    assert(not H._modernMDTLoading and H.dungeonIdx == 1 and #H.pulls == 3)
end)

print(string.format("%d runtime tests passed", passed))
