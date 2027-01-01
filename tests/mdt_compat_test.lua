-- Run from the repository root: lua tests/mdt_compat_test.lua
-- WoW APIs are mocked; in-game sending/receiving still needs a two-client check.
local realPrint = print
local passed = 0

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function preset(name)
    return {
        text = name or "Route",
        value = { currentDungeonIdx = 1, currentPull = 1, currentSublevel = 1, pulls = { { [1] = { 1 } } } },
    }
end

local function newFrame()
    return setmetatable({ scripts = {}, shown = false }, {
        __index = function(_, key)
            if key == "SetScript" then return function(self, event, callback) self.scripts[event] = callback end end
            if key == "GetScript" then return function(self, event) return self.scripts[event] end end
            if key == "CreateFontString" or key == "CreateTexture" or key == "GetHighlightTexture" then return newFrame end
            if key == "SetText" then return function(self, text) self.text = text end end
            if key == "Show" then return function(self) self.shown = true end end
            if key == "Hide" then return function(self) self.shown = false end end
            if key == "IsShown" then return function(self) return self.shown end end
            return function() end
        end,
    })
end

local function setup()
    local state = { timers = {}, messages = {}, sends = {}, registrations = {}, units = {}, rebuilds = 0 }
    state.grouped = true
    state.units.player = { "Tester", "HomeRealm" }
    state.units.party1 = { "Leader", "OtherRealm", leader = true }
    state.db = { currentDungeonIdx = 1, currentDifficulty = 12, currentPreset = { [1] = 1 },
        presets = { [1] = { preset(), { text = "<New Preset>", value = 0 } } } }

    _G.MDT = nil
    _G.MDTcommsObject = nil
    _G.MDTFrame = nil
    _G.MDTHelperDB = nil
    _G.UnitGroupRolesAssigned = function() return state.role end
    _G.SlashCmdList = {}
    _G.CreateFrame = newFrame
    _G.print = function(message) state.messages[#state.messages + 1] = message end
    _G.strlower = string.lower
    _G.strtrim = function(value) return value:match("^%s*(.-)%s*$") end
    _G.wipe = function(tbl) for key in pairs(tbl) do tbl[key] = nil end end
    _G.GetRealmName = function() return "Home Realm" end
    _G.GetNormalizedRealmName = function() return "HomeRealm" end
    _G.UnitFullName = function(unit)
        local info = state.units[unit]
        if info then return info[1], info[2] end
        if unit == "Tester" then return "Tester", "HomeRealm" end
    end
    _G.UnitName = UnitFullName
    _G.UnitIsGroupLeader = function(unit) return state.units[unit] and state.units[unit].leader or false end
    _G.IsInRaid = function() return state.raid or false end
    _G.UnitInRaid = IsInRaid
    _G.IsInGroup = function() return state.grouped end
    _G.GetNumGroupMembers = function() return state.grouped and (state.groupSize or 2) or 0 end
    _G.C_Timer = { After = function(_, callback) state.timers[#state.timers + 1] = callback end }
    _G.C_ChatInfo = { SendChatMessage = function(message, distribution)
        state.chat = { message, distribution }
    end }
    _G.hooksecurefunc = function(object, method, hook)
        local original = object[method]
        object[method] = function(...)
            local result = original(...)
            hook(...)
            return result
        end
    end
    local aceComm = {}
    function aceComm:Embed(object)
        object.RegisterComm = function(_, prefix, callback)
            state.registrations[#state.registrations + 1] = { prefix, callback }
        end
    end
    _G.LibStub = function(name) if name == "AceComm-3.0" then return aceComm end end

    local serialized = {}
    _G.Enum = { CompressionMethod = { Deflate = 0 } }
    _G.C_EncodingUtil = {
        SerializeCBOR = function(value)
            local token = tostring(#serialized + 1)
            serialized[#serialized + 1] = copy(value)
            return token
        end,
        CompressString = function(value, method) assert(method == 0); return "deflate:" .. value end,
        EncodeBase64 = function(value) return "base64:" .. value end,
        DecodeBase64 = function(value) return value:match("^base64:(.*)$") end,
        DecompressString = function(value, method) assert(method == 0); return value:match("^deflate:(.*)$") end,
        DeserializeCBOR = function(value) return copy(serialized[tonumber(value)]) end,
    }
    _G.MythicDungeonToolsAPI = {
        GetDB = function() return state.db end,
        GetDungeonName = function(_, idx, forceEnglish)
            if idx == 1 then return forceEnglish and "Dungeon" or "Localized Dungeon" end
        end,
        SendCommMessage = function(_, prefix, message, distribution, target, priority, callback)
            state.sends[#state.sends + 1] = { prefix, message, distribution, target, priority }
            state.progress = callback
        end,
        RegisterUIInitializer = function(_, callback) state.initializer = callback end,
    }

    local H = {}
    _G.GetLocale = function() return "enUS" end
    assert(loadfile("MDTHelper/Locales.lua"))("MDTHelper", H)
    assert(loadfile("MDTHelper/Core.lua"))("MDTHelper", H)
    assert(loadfile("MDTHelper/Widgets.lua"))("MDTHelper", H)
    H.BuildRoute = function() state.rebuilds = state.rebuilds + 1 end
    H.EnsureModernMDTReady = function() state.loadRequests = (state.loadRequests or 0) + 1 end
    state.H = H
    function state:flush()
        local count = 0
        while #self.timers > 0 do
            count = count + 1
            assert(count < 1000, "timer loop did not settle")
            local callback = table.remove(self.timers, 1)
            callback()
        end
    end
    function state:dropdown()
        local dropdown = {
            SetList = function(_, labels) self.labels = labels end,
            SetValue = function(_, value) self.selection = value end,
            Fire = function(_, event, value) self.fired = { event, value } end,
        }
        _G.MDTFrame = { sidePanel = { WidgetGroup = { PresetDropDown = dropdown } } }
        return dropdown
    end
    -- MDT 6.3.10+ side panel: kit controls nested under the panel, found by id.
    function state:kit(pullItems, blips)
        local function control(props)
            return {
                kitProps = props,
                Emit = function(control, name, ...) return control.kitProps[name](...) end,
                GetChildren = function() end,
            }
        end
        local routes = control({ id = "routes", onActivate = function(item)
            self.db.currentPreset[self.db.currentDungeonIdx] = item.idx
            self.activated = item.idx
        end })
        local search = control({ id = "routeSearch", value = "", onChange = function(text)
            self.routeRefreshes = (self.routeRefreshes or 0) + 1
            self.routeQuery = text
        end })
        search.GetValue = function(control) return control.kitProps.value end
        local pulls = control({ id = "pulls", items = pullItems or {} })
        local stack = { GetChildren = function() return search, routes, pulls end }
        _G.MDTFrame = {
            sidePanel = { GetChildren = function() return stack end },
            mapPanelFrame = { GetChildren = function() return unpack(blips or {}) end },
        }
        return routes, pulls
    end
    return state, H
end

local function test(name, run)
    local ok, err = pcall(run)
    if not ok then error(name .. ": " .. tostring(err), 0) end
    passed = passed + 1
    realPrint("PASS " .. name)
end

local function setInstance(inInstance, instanceType, instanceID, difficulty)
    _G.IsInInstance = function() return inInstance, instanceType end
    _G.GetInstanceInfo = function()
        return "Localized Dungeon", instanceType, difficulty, "", 5, 0, false, instanceID
    end
end

test("garrison party type never activates a dungeon or loads a route", function()
    local s, H = setup()
    H.activeDungeon = true
    H.db.mapPopout = true
    H.pulls = { { totalForces = 100 } }
    H._modernMDTLoading = true
    setInstance(false, "party", 1159, 23)
    H:CheckInstance()
    assert(not H.activeDungeon and not H.db.mapPopout and #H.pulls == 0)
    assert(not H._modernMDTLoading and not s.loadRequests and s.rebuilds == 0)
    H.db.enabled = false
    H:CheckInstance() -- another notification while leaving the garrison
    setInstance(false, "none", 1116)
    H:CheckInstance()
    assert(not H.db.enabled and not H.db.mapPopout and not H.activeDungeon)
    assert(not s.loadRequests and s.rebuilds == 0)
end)

test("dungeon entry opens the map once and repeated events preserve progress", function()
    local s, H = setup()
    setInstance(true, "party", 1234, 23)
    H:CheckInstance()
    assert(H.activeDungeon and H.db.mapPopout and s.rebuilds == 1)
    H.pulls = { { totalForces = 100, completed = true }, { totalForces = 100 } }
    H.currentPullIdx, H.totalForcesGained, H.pullForcesAccum = 2, 120, 20
    H.db.mapPopout = false
    H:CheckInstance()
    assert(not H.db.mapPopout and s.rebuilds == 1)
    assert(H.currentPullIdx == 2 and H.totalForcesGained == 120 and H.pullForcesAccum == 20)
    setInstance(true, "party", 5678, 8)
    H:CheckInstance()
    assert(H.db.mapPopout and s.rebuilds == 2)
    setInstance(false, "none", 1116)
    H:CheckInstance()
    assert(not H.activeDungeon and not H.db.mapPopout and #H.pulls == 0)
end)

test("disabled addon stays disabled on dungeon entry", function()
    local s, H = setup()
    H.db.enabled, H.db.mapPopout = false, false
    setInstance(true, "party", 1234, 23)
    H:CheckInstance()
    assert(not H.db.enabled and not H.db.mapPopout)
end)

test("raid and scenario instances do not activate the dungeon guide", function()
    for _, instanceType in ipairs({ "raid", "scenario" }) do
        local s, H = setup()
        H.db.includeNonMythic = true
        setInstance(true, instanceType, 1234, 16)
        H:CheckInstance()
        assert(not H.activeDungeon and not H.db.mapPopout and s.rebuilds == 0)
    end
end)

test("status explains active filters without loading a route or changing settings", function()
    local s, H = setup()
    local function status()
        s.messages = {}
        SlashCmdList.MDTHELPER("status")
        return table.concat(s.messages, "\n")
    end
    setInstance(true, "party", 1234, 1)
    H:CheckInstance()
    assert(status():find("This difficulty is hidden", 1, true))
    s.role, H.db.showAsTank = "TANK", false
    setInstance(true, "party", 1234, 23)
    H:CheckInstance()
    assert(status():find("Your role is hidden", 1, true))
    H.db.enabled = false
    assert(not status():find("Filters"))
    H.db.enabled = true
    setInstance(false, "none", 1116)
    assert(not status():find("Filters") and not H.db.showAsTank and not H.db.includeNonMythic)
    assert(not s.loadRequests and s.rebuilds == 0)
end)

test("legacy dungeon selection waits for an allowed difficulty and role", function()
    local s, H = setup()
    local switches = 0
    _G.MDT = {
        GetDB = function() return s.db end,
        zoneIdToDungeonIdx = { [123] = 2 },
        UpdateToDungeon = function(_, idx) assert(idx == 2); switches = switches + 1 end,
    }
    _G.C_Map = { GetBestMapForUnit = function(unit) assert(unit == "player"); return 123 end }
    setInstance(true, "party", 1234, 2)
    H:CheckInstance()
    assert(switches == 0 and s.db.currentDungeonIdx == 1)
    H.db.includeNonMythic, H.db.showAsHealer, s.role = true, false, "HEALER"
    H:CheckInstance("settings")
    assert(switches == 0 and s.rebuilds == 0)
    s.role = "TANK"
    H:CheckInstance("PLAYER_ROLES_ASSIGNED")
    assert(switches == 1 and s.db.currentDungeonIdx == 2 and H.activeDungeon and s.rebuilds == 1)
end)

test("modern share works without the removed MDT global", function()
    local s, H = setup()
    H:ShareRoute()
    assert(#s.sends == 1 and s.sends[1][1] == "MDTPreset")
    assert(s.sends[1][2]:sub(1, 7) == "!~MDT2~")
    assert(s.sends[1][3] == "PARTY" and s.sends[1][5] == "BULK")
    assert(not s.chat)
    s.progress(nil, 1, 100, true)
    s:flush()
    assert(not s.chat, "partial sends must not announce")
    s.progress(nil, 100, 100, false)
    s:flush()
    assert(not s.chat, "failed sends must not announce")
    s.progress(nil, 100, 100, true)
    s.progress(nil, 100, 100, true)
    s:flush()
    assert(s.chat[1] == "[MDT_v2: Tester+HomeRealm - Dungeon: Route]")
    local decoded = H:DecodeMDTPreset(s.sends[1][2])
    assert(decoded.difficulty == 12 and #decoded.uid == 11)
end)

test("restricted chat prevents bulk sharing without blocking a local copy", function()
    local s, H = setup()
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    H:ShareRoute()
    assert(#s.sends == 0 and not s.chat and s.messages[#s.messages]:find("restricting chat"))
    H:CopyRouteString()
    assert(H.exportFrame.shown)
end)

test("chat restrictions or failures during bulk transfer cannot announce success", function()
    for _, mode in ipairs({ "lockdown", "error", "declined" }) do
        local s, H = setup()
        H:ShareRoute()
        s.progress(nil, 100, 100, true)
        if mode == "lockdown" then
            C_ChatInfo.InChatMessagingLockdown = function() return true end
        else
            C_ChatInfo.SendChatMessage = function()
                if mode == "error" then error("chat unavailable") end
                return false
            end
        end
        s:flush()
        assert(not s.chat and not s.messages[#s.messages]:find("Route shared"))
    end
end)

test("unavailable name or dungeon cannot produce an unusable MDT link", function()
    local s, H = setup()
    MythicDungeonToolsAPI.GetDungeonName = function() return "-" end
    H:ShareRoute()
    assert(#s.sends == 0)
    MythicDungeonToolsAPI.GetDungeonName = function() return "Dungeon" end
    local hidden = {}
    _G.issecretvalue = function(value) return value == hidden end
    _G.UnitFullName = function() return hidden, hidden end
    H:ShareRoute()
    _G.issecretvalue = nil
    assert(#s.sends == 0 and not s.chat)
end)

test("modern copy uses the current export format and existing dialog", function()
    local s, H = setup()
    H:CopyRouteString()
    assert(H.exportFrame.shown)
    local decoded = H:DecodeMDTPreset(H.exportFrame.editBox.text)
    assert(decoded.text == "Route" and decoded.difficulty == 12)
    assert(#s.sends == 0)
end)

test("malformed exports and unavailable encoding fail safely", function()
    local s, H = setup()
    assert(H:DecodeMDTPreset("!~MDT2~broken") == nil)
    assert(H:DecodeMDTPreset(nil) == nil)
    C_EncodingUtil.SerializeCBOR = nil
    H:ShareRoute()
    assert(#s.sends == 0 and not s.chat)
    assert(s.messages[#s.messages]:find("Failed to encode", 1, true))
end)

test("sharing waits for lazy-loaded data and rechecks group membership", function()
    local s, H = setup()
    local saved = s.db.presets
    s.db.presets = nil
    H:ShareRoute()
    H:ShareRoute()
    assert(s.loadRequests == 1 and #s.sends == 0)
    s.db.presets = saved
    s.grouped = false
    s:flush()
    assert(#s.sends == 0)
    assert(s.messages[#s.messages]:find("must be in a group", 1, true))
end)

test("lazy-loaded copy times out without misreporting MDT as absent", function()
    local s, H = setup()
    s.db.presets = nil
    H:CopyRouteString()
    s:flush()
    assert(not H.exportFrame)
    assert(s.messages[#s.messages]:find("did not finish loading", 1, true))
    assert(not H._pendingPresetActions.copy)
end)

test("legacy sharing and printable export remain supported", function()
    local s, H = setup()
    local route = s.db.presets[1][1]
    _G.MDT = {
        GetDB = function() return s.db end,
        GetCurrentPreset = function() return route end,
        SendToGroup = function(_, distribution, silent, selected)
            assert(distribution == "PARTY" and silent == false and selected == route)
            s.legacyShared = true
        end,
        SetUniqueID = function(_, selected) selected.uid = "legacyuid" end,
        TableToString = function(_, selected, printable, level)
            assert(selected == route and printable == true and level == 5)
            return "legacy-printable-export"
        end,
    }
    H:ShareRoute()
    H:CopyRouteString()
    assert(s.legacyShared and #s.sends == 0)
    assert(H.exportFrame.editBox.text == "legacy-printable-export")
end)

test("leader matching includes realm and the last raid member", function()
    local s, H = setup()
    assert(H:IsSenderPartyLeader("Leader-OtherRealm"))
    assert(not H:IsSenderPartyLeader("Leader-HomeRealm"))
    assert(not H:IsSenderPartyLeader("Tester-HomeRealm"))
    s.raid = true
    s.groupSize = 3
    s.units.raid3 = { "RaidLeader", "OtherRealm", leader = true }
    assert(H:IsSenderPartyLeader("RaidLeader-OtherRealm"))
end)

test("AceComm subscription is independent and registered only once", function()
    local s, H = setup()
    H:HookMDTComm()
    H:HookMDTComm()
    assert(#s.registrations == 1 and s.registrations[1][1] == "MDTPreset")
    local seen
    H.OnMDTPresetReceived = function(_, ...) seen = { ... } end
    s.registrations[1][2]("MDTPreset", "assembled-message", "PARTY", "Leader-OtherRealm")
    assert(seen[2] == "assembled-message" and seen[4] == "Leader-OtherRealm")
end)

test("modern auto-import inserts a copy and preserves existing routes", function()
    local s, H = setup()
    s:dropdown()
    local existing = s.db.presets[1][1]
    existing.uid = "sameuid"
    local incoming = preset("Route")
    incoming.uid = "sameuid"
    H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset(incoming), "PARTY", "Leader-OtherRealm")
    s:flush()
    local presets = s.db.presets[1]
    assert(#presets == 3 and presets[1] == existing)
    assert(presets[2].text == "Route 2" and presets[2].uid ~= existing.uid)
    assert(presets[3].value == 0 and s.db.currentPreset[1] == 2)
    assert(s.fired[1] == "OnValueChanged" and s.fired[2] == 2)
    assert(s.rebuilds == 1)
end)

test("auto-import ignores disabled, non-leader and malformed messages", function()
    local s, H = setup()
    s:dropdown()
    local encoded = H:EncodeMDTPreset(preset())
    H:OnMDTPresetReceived("MDTPreset", encoded, "PARTY", "Stranger-OtherRealm")
    H.db.autoImport = false
    H:OnMDTPresetReceived("MDTPreset", encoded, "PARTY", "Leader-OtherRealm")
    H.db.autoImport = true
    H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset({ text = "bad", value = {} }), "PARTY", "Leader-OtherRealm")
    local malformed = preset()
    malformed.value.pulls[1] = true
    H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset(malformed), "PARTY", "Leader-OtherRealm")
    local unknown = preset()
    unknown.value.currentDungeonIdx = 999
    H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset(unknown), "PARTY", "Leader-OtherRealm")
    s:flush()
    assert(#s.db.presets[1] == 2 and not H._pendingModernImport)
    assert(s.db.currentDungeonIdx == 1 and not s.loadRequests)
end)

test("queued imports are cancelled if the sender is no longer leader", function()
    local s, H = setup()
    s:dropdown()
    H:QueueModernPresetImport(preset("Incoming"), "Leader-OtherRealm")
    s.units.party1.leader = false
    s:flush()
    assert(#s.db.presets[1] == 2 and not H._modernImportPolling)
end)

test("modern preset changes refresh once without resetting unchanged routes", function()
    local s, H = setup()
    local dropdown = s:dropdown()
    H.activeDungeon = true
    assert(H:HookModernPresetChanges())
    dropdown:SetValue(1)
    s:flush()
    assert(s.rebuilds == 0)
    s.db.presets[1][2] = preset("Changed")
    dropdown:SetValue(2) -- the widget changes before its callback updates MDT's DB
    s.db.currentPreset[1] = 2
    s:flush()
    assert(s.rebuilds == 1)
    dropdown:SetValue(2)
    s:flush()
    assert(s.rebuilds == 1)
end)

test("preset hook attaches after the modern UI initializes", function()
    local s, H = setup()
    H:HookMDTComm()
    assert(s.initializer and not H._modernPresetChangesHooked)
    s.initializer()
    s:dropdown()
    s:flush()
    assert(H._modernPresetChangesHooked)
end)

test("MDT 6.3.10 route changes use the public route callback", function()
    local s, H = setup()
    local callbacks = {}
    MythicDungeonToolsAPI.RegisterRouteChangedCallback = function(_, callback) callbacks[#callbacks + 1] = callback end
    H.db.mapPopout = true
    assert(H:HookModernPresetChanges() and H:HookModernPresetChanges())
    assert(#callbacks == 1)
    s.db.presets[1][3] = s.db.presets[1][2]
    s.db.presets[1][2] = preset("Other")
    s.db.currentPreset[1] = 2
    callbacks[1](1, 2)
    s:flush()
    assert(s.rebuilds == 1)
    callbacks[1](1, 2)
    s:flush()
    assert(s.rebuilds == 1)
end)

test("MDT 6.3.10 auto-import selects through the route list", function()
    local s, H = setup()
    s:kit()
    H.db = { autoImport = true }
    assert(H:ImportModernPreset(preset("Leader Route")))
    assert(#s.db.presets[1] == 3 and s.db.presets[1][2].text == "Leader Route")
    assert(s.db.presets[1][3].value == 0)
    assert(s.activated == 2 and s.db.currentPreset[1] == 2)
    assert(s.routeRefreshes == 1 and s.routeQuery == "")
end)

test("MDT 6.3.10 mob edits redraw through the route list", function()
    local s, H = setup()
    s:kit()
    H.pulls = { { completed = true, incomplete = false } }
    H.RebuildPullData = function()
        assert(s.activated == 1)
        H.pulls = { { completed = false } }
        s.editedRebuild = true
    end
    H:TogglePullMob(1, 2, true)
    assert(not s.editedRebuild, "modern pull data must redraw first")
    s:flush()
    assert(s.editedRebuild and H.pulls[1].completed == true)
end)

test("MDT 6.3.10 pull data comes from the kit pull list and map", function()
    local s, H = setup()
    local route = preset()
    route.value.pulls = {
        { [1] = { 1, 2 }, [2] = { 1 }, color = "ff0000" },
        { [3] = { 1 } },
    }
    s.db.presets[1][1] = route
    local skitter = { id = 101, name = "Skitter", count = 4, displayId = 11, scale = 1,
        clones = { { x = 1, y = 2, sublevel = 1 }, { x = 3, y = 4, sublevel = 1, count = 6 } } }
    local brute = { id = 102, name = "Brute", count = 10, isBoss = false, scale = 1,
        clones = { { x = 5, y = 6, sublevel = 1 } } }
    local function blip(enemyIdx, cloneIdx, data)
        return { enemyIdx = enemyIdx, cloneIdx = cloneIdx, data = data, clone = data.clones[cloneIdx],
            IsShown = function() return true end }
    end
    s:kit({
        { kind = "pull", index = 1, color = { 1, 0, 0 },
            portraits = { { enemyIdx = 2, npcId = 102, name = "Brute", count = 10, quantity = 1 } } },
        -- Enemy 3 is on another floor: only its pull portrait knows it.
        { kind = "pull", index = 2, color = { 0, 1, 0 },
            portraits = { { enemyIdx = 3, npcId = 103, name = "Boss", count = 0, quantity = 1, isBoss = true } } },
        { kind = "newPull", key = "new" },
    }, { blip(1, 1, skitter), blip(1, 2, skitter), blip(2, 1, brute) })
    MythicDungeonToolsAPI.GetEnemyForces = function(_, npcId) return 4, 200 end

    assert(H:RebuildModernPullData())
    assert(#H.pulls == 2)
    local first = H.pulls[1]
    assert(first.totalForces == 4 + 6 + 10, first.totalForces)
    assert(#first.enemies == 3 and #first.clonePositions == 3)
    assert(first.color[1] == 1 and first.color[2] == 0)
    assert(H.pulls[2].hasBoss and H.pulls[2].enemies[1].npcId == 103)
    assert(H.totalForcesRequired == 200)
    assert(H.npcIdToEnemyInfo[102].forces == 10)
end)

test("modern mob edits redraw MDT before rebuilding and preserve progress", function()
    local s, H = setup()
    s:dropdown()
    H.pulls = { { completed = true, incomplete = false } }
    H.RebuildPullData = function()
        assert(s.fired and s.fired[1] == "OnValueChanged")
        H.pulls = { { completed = false } }
        s.editedRebuild = true
    end
    H:TogglePullMob(1, 2, true)
    assert(not s.editedRebuild, "modern portrait data must redraw first")
    assert(#s.db.presets[1][1].value.pulls[1][1] == 2)
    s:flush()
    assert(s.editedRebuild and H.pulls[1].completed == true)
end)

test("mob edits immediately recheck forces after the deferred redraw", function()
    local s, H = setup()
    s:dropdown()
    H.pulls = { { totalForces = 100 }, { totalForces = 100 } }
    H.pullForcesAccum = 80
    H.RebuildPullData = function()
        H.pulls = { { totalForces = 60 }, { totalForces = 140 } }
    end
    H:TogglePullMob(1, 2, true)
    assert(H.currentPullIdx == 1)
    s:flush()
    assert(H.currentPullIdx == 2 and H.pulls[1].completed and H.pullForcesAccum == 20)
end)

test("mob edits keep manual tracking manual", function()
    local s, H = setup()
    s:dropdown()
    H.db.autoAdvance = false
    H.pulls = { { totalForces = 100 } }
    H.RebuildPullData = function()
        H.pulls = { { totalForces = 0, enemies = {} }, { totalForces = 100 } }
    end
    H:TogglePullMob(1, 2, true)
    s:flush()
    assert(H.currentPullIdx == 1 and not H.pulls[1].completed)
end)

-- The native codec is mocked as above, but use the actual bundled record list
-- so every shipped route participates in import/readiness/duplicate checks.
local function setupBundles()
    local s, H = setup()
    local file = assert(io.open("MDTHelper/BundledRoutes.lua", "r"))
    local source = file:read("*a")
    file:close()
    local decoded = {}
    s.bundleIndices = {}
    for idxText, encoded in source:gmatch("dungeonIdx = (%d+),%s+encoded = %[%[(.-)%]%]") do
        local idx = tonumber(idxText)
        local route = preset("Starter " .. idx)
        route.value.currentDungeonIdx = idx
        route.uid = "bundled" .. idx
        decoded[encoded:sub(8)] = route
        s.bundleIndices[#s.bundleIndices + 1] = idx
        s.db.presets[idx] = { preset("My route"), { text = "<New Preset>", value = 0 } }
        s.db.presets[idx][1].value.currentDungeonIdx = idx
        s.db.currentPreset[idx] = 1
    end
    assert(#s.bundleIndices == 8)
    s.db.currentDungeonIdx = s.bundleIndices[1]
    C_EncodingUtil.DecodeBase64 = function(value) return value end
    C_EncodingUtil.DecompressString = function(value) return value end
    C_EncodingUtil.DeserializeCBOR = function(value) return copy(decoded[value]) end
    assert(loadfile("MDTHelper/BundledRoutes.lua"))("MDTHelper", H)
    s:dropdown()
    return s, H
end

test("automatic seeds appear alongside existing routes without changing selection", function()
    local s, H = setupBundles()
    local idx = s.db.currentDungeonIdx
    local selected = s.db.presets[idx][1]
    H:HookModernPresetChanges()
    local ready, added = H:SeedBundledRoutes()
    s:flush()
    assert(ready and added == 8 and #s.db.presets[idx] == 3)
    assert(s.labels[2] == "Starter " .. idx)
    assert(s.db.presets[idx][s.db.currentPreset[idx]] == selected)
    assert(not s.fired and s.rebuilds == 0)
    H:SelectBundledRoute(idx)
    assert(s.db.currentPreset[idx] == 1, "nonempty user routes must remain selected")
end)

test("manual import restores deleted seeds and remains idempotent", function()
    local s, H = setupBundles()
    H:SeedBundledRoutes()
    local idx = s.db.currentDungeonIdx
    table.remove(s.db.presets[idx], 2)
    H:SeedBundledRoutes()
    assert(#s.db.presets[idx] == 2, "automatic seeding must honor deliberate deletion")
    H:ImportBundledRoutes()
    assert(#s.db.presets[idx] == 3)
    assert(s.messages[#s.messages]:find("1 imported, 7 already present, 0 unavailable", 1, true))
    s.labels = nil
    H:ImportBundledRoutes()
    assert(#s.db.presets[idx] == 3 and s.db.currentPreset[idx] == 1)
    assert(s.labels[2] == "Starter " .. idx, "even an idempotent import refreshes the list")
    assert(s.messages[#s.messages]:find("0 imported, 8 already present", 1, true))
end)

test("manual import selects a real preset after an MDT reset with only a placeholder", function()
    local s, H = setupBundles()
    H:SeedBundledRoutes()
    for _, idx in ipairs(s.bundleIndices) do
        s.db.presets[idx] = { { text = "<New Preset>", value = 0 } }
        s.db.currentPreset[idx] = 1
    end
    H:ImportBundledRoutes()
    for _, idx in ipairs(s.bundleIndices) do
        assert(#s.db.presets[idx] == 2 and s.db.currentPreset[idx] == 1)
        assert(s.db.presets[idx][2].value == 0)
    end
    assert(s.selection == 1 and not s.fired)
    assert(s.messages[#s.messages]:find("8 imported, 0 already present", 1, true))
end)

test("same-name user presets do not block seeds or become the bundled fallback", function()
    local s, H = setupBundles()
    local idx = s.db.currentDungeonIdx
    local userRoute = s.db.presets[idx][1]
    userRoute.text = "Starter " .. idx
    userRoute.value.pulls = {}
    H:ImportBundledRoutes()
    assert(s.db.presets[idx][1] == userRoute and not userRoute.mdtHelperSeedID)
    assert(s.db.presets[idx][2].text == "Starter " .. idx .. " 2")
    assert(s.db.currentPreset[idx] == 1)
    H:SelectBundledRoute(idx)
    assert(s.db.currentPreset[idx] == 2)
    s.db.presets[idx][2].text = "Renamed bundled route"
    H:ImportBundledRoutes()
    assert(#s.db.presets[idx] == 3 and s.db.currentPreset[idx] == 2)
end)

test("manual import loads modern MDT once and waits for data", function()
    local s, H = setupBundles()
    local saved = s.db.presets
    s.db.presets = nil
    MythicDungeonToolsAPI.ShowInterface = function()
        s.shows = (s.shows or 0) + 1
        C_Timer.After(0, function()
            s.db.presets = saved
            s.initializer()
        end)
    end
    H:ImportBundledRoutes()
    H:ImportBundledRoutes()
    assert(s.shows == 1 and H._bundledImportPending)
    s:flush()
    assert(not H._bundledImportPending)
    assert(s.messages[#s.messages]:find("8 imported, 0 already present", 1, true))
end)

test("partial readiness waits and reports accurate import totals", function()
    local s, H = setupBundles()
    local idx = s.bundleIndices[2]
    local saved = s.db.presets[idx]
    s.db.presets[idx] = nil
    H:ImportBundledRoutes()
    assert(H._bundledImportPending)
    s.db.presets[idx] = saved
    s:flush()
    assert(s.messages[#s.messages]:find("8 imported, 0 already present, 0 unavailable", 1, true))
end)

test("unavailable dungeons are reported and can be imported after retry", function()
    local s, H = setupBundles()
    local idx = s.bundleIndices[2]
    local saved = s.db.presets[idx]
    s.db.presets[idx] = nil
    H:ImportBundledRoutes()
    s:flush()
    assert(not H._bundledImportPending)
    assert(s.messages[#s.messages - 1]:find("7 imported, 0 already present, 1 unavailable", 1, true))
    s.db.presets[idx] = saved
    H:ImportBundledRoutes()
    assert(s.messages[#s.messages]:find("1 imported, 7 already present, 0 unavailable", 1, true))
end)

test("unavailable MDT data times out with a retryable error", function()
    local s, H = setupBundles()
    s.db.presets = nil
    H:ImportBundledRoutes()
    s:flush()
    assert(not H._bundledImportPending)
    assert(s.messages[#s.messages]:find("Could not load MDT routes", 1, true))
end)

test("legacy manual import refreshes the dropdown without firing selection", function()
    local s, H = setupBundles()
    _G.MDT = { GetDB = function() return s.db end, main_frame = MDTFrame }
    _G.MythicDungeonToolsAPI = nil
    _G.MDTFrame = nil
    H:ImportBundledRoutes()
    assert(s.labels[2] and s.selection == 1 and not s.fired)
    assert(s.messages[#s.messages]:find("8 imported, 0 already present", 1, true))
end)

test("official single-route copy keeps the original difficulty and falls back on duplicate UIDs", function()
    local s, H = setup()
    local route = s.db.presets[1][1]
    route.difficulty = 7
    local calls = 0
    MythicDungeonToolsAPI.ExportRoutes = function(_, uid)
        calls = calls + 1
        assert(uid and uid == route.uid)
        return "official-export"
    end
    H:CopyRouteString()
    assert(H.exportFrame.editBox.text == "official-export" and calls == 1 and route.difficulty == 7)
    s.db.presets[2] = { { text = "Other", uid = route.uid } }
    H:CopyRouteString()
    assert(calls == 1 and H:DecodeMDTPreset(H.exportFrame.editBox.text).text == "Route")
    s.db.presets[2] = nil
    MythicDungeonToolsAPI.ExportRoutes = function() error("unavailable") end
    H:CopyRouteString()
    local decoded = H:DecodeMDTPreset(H.exportFrame.editBox.text)
    assert(decoded.difficulty == 12 and route.difficulty == 7)
    H:ShareRoute()
    assert(H:DecodeMDTPreset(s.sends[1][2]).difficulty == 12 and route.difficulty == 7)
end)

test("no delayed chat announcement after the party dissolves", function()
    local s, H = setup()
    H:ShareRoute()
    s.progress(nil, 100, 100, true)
    s.grouped = false
    s:flush()
    assert(not s.chat)
end)

test("auto-import accepts real hex colors and RGB tables but drops seed identity", function()
    local expected = { "ff3eff", "EE33AA", "ff0000", "1aff00", "10da02" }
    for i, color in ipairs({ "ff3eff", "EE33AA", { 1, 0, 0 }, { r = 0.1, g = 1, b = 0 }, { 16,218,2 } }) do
        local s, H = setup()
        s:dropdown()
        local route = preset("A valid share")
        route.mdtHelperSeedID = "do-not-inherit"
        route.value.pulls[1].color = color
        H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset(route), "PARTY", "Leader-OtherRealm")
        s:flush()
        local received = s.db.presets[1][2]
        assert(received.text == route.text and received.value.pulls[1].color == expected[i] and not received.mdtHelperSeedID)
    end
end)

test("ignore malformed colors, missing pulls, invalid clones and non-group traffic", function()
    local s, H = setup()
    s:dropdown()
    local function send(incoming, channel)
        H:OnMDTPresetReceived("MDTPreset", H:EncodeMDTPreset(incoming), channel or "PARTY", "Leader-OtherRealm")
    end
    send(preset(), "WHISPER")
    send(preset(), "GUILD")
    for _, change in ipairs({
        function(v) v.pulls[1].color = "broken" end,
        function(v) v.pulls[1].color = { r=0, g=1 } end,
        function(v) v.pulls[1].color = { -0.5, 0, 1 } end,
        function(v) v.pulls[1].color = { 256, 0, 0 } end,
        function(v) v.pulls[1][2] = { [0]=1 } end,
        function(v) v.pulls = {} end,
        function(v) v.pulls[3] = {} end,
        function(v) v.currentPull = 2 end,
        function(v) v.currentSublevel = 0 end,
    }) do
        local route = preset()
        change(route.value)
        send(route)
    end
    s:flush()
    assert(not s.loadRequests and #s.db.presets[1] == 2)
end)

test("a leader's other dungeon never changes the active run or a subsequent instance", function()
    local s, H = setup()
    s:dropdown()
    H.activeDungeon, H._lastInstanceID, H._modernExpectedDungeonIdx = true, 314, 2
    H:QueueModernPresetImport(preset("Wrong dungeon"), "Leader-OtherRealm")
    assert(not s.loadRequests)
    H._modernExpectedDungeonIdx = 1
    H:QueueModernPresetImport(preset("Right dungeon"), "Leader-OtherRealm")
    H._lastInstanceID = 315
    s:flush()
    assert(s.loadRequests == 1 and #s.db.presets[1] == 2 and not H._pendingModernImport)
end)

test("a delayed copy waits for the intended dungeon and cancels across zones", function()
    local s, H = setup()
    H._modernMDTLoading, H._modernExpectedDungeonIdx, H._lastInstanceID = true, 1, 1234
    function H:EnsureModernMDTReady(_, idx) assert(idx == 1) end
    H:CopyRouteString()
    assert(not H.exportFrame)
    H._modernMDTLoading = nil
    s:flush()
    assert(H.exportFrame.shown)
    H._modernMDTLoading = true
    H:ShareRoute()
    H._lastInstanceID, H._modernMDTLoading = 5678, nil
    s:flush()
    assert(#s.sends == 0)
end)

test("map edits do not mutate a loading route or ignore the edit switch", function()
    local s, H = setup()
    local route = s.db.presets[1][1]
    H._loadedPreset = route
    H._modernMDTLoading = true
    H:TogglePullMob(1,1,false)
    assert(route.value.pulls[1][1][1] == 1)
    H._modernMDTLoading, H.db.mapEditPulls = nil, false
    H:TogglePullMob(1,1,false)
    assert(route.value.pulls[1][1][1] == 1)
end)

test("map edits move linked enemies once even across holes left by MDT normalization", function()
    local s, H = setup()
    local route = s.db.presets[1][1]
    local pulls = route.value.pulls
    H._loadedPreset, H.dungeonIdx, H.currentPullIdx = route, 1, 1
    H.mdtEnemies = {
        { clones = { [5] = { g = 7, sublevel = 1 } } },
        { clones = { { g = 7, sublevel = 1 }, { g = 7, sublevel = 2 } } },
    }
    pulls[1] = { { [8] = 5 }, { [3] = 8, [5] = 9 } }
    pulls[2] = { { [1] = 3, [9] = 5, [10] = 5 }, { [8] = 1, [12] = 2 } }
    H:TogglePullMob(1, 5, true)
    assert(pulls[1][1][8] == 5 and not pulls[1][1][1], "the existing clone must not be added twice")
    assert(table.concat(pulls[1][2], ",") == "8,9,1")
    assert(table.concat(pulls[2][1], ",") == "3" and not pulls[2][1][9] and not pulls[2][1][10])
    assert(table.concat(pulls[2][2], ",") == "2", "same group on a different floor must not move")
    H:TogglePullMob(1, 5, false)
    assert(not next(pulls[1][1]) and table.concat(pulls[1][2], ",") == "8,9")
end)

test("missing bundle data never re-decodes available routes on each poll", function()
    local s, H = setupBundles()
    local calls, actual = 0, C_EncodingUtil.DeserializeCBOR
    C_EncodingUtil.DeserializeCBOR = function(encoded) calls = calls + 1; return actual(encoded) end
    s.db.presets[s.bundleIndices[2]] = nil
    H:ImportBundledRoutes()
    s:flush()
    assert(calls == 7, "unexpected CBOR decode count " .. calls)
end)

test("selected New Preset cannot trigger a destructive MDT normalization after insertion", function()
    local s, H = setupBundles()
    local index = s.db.currentDungeonIdx
    local original = s.db.presets[index][1]
    s.db.currentPreset[index] = 2
    H:ImportBundledRoutes()
    local list = s.db.presets[index]
    assert(H:GetCurrentMDTPreset() == original and #list == 3 and list[3].value == 0)
    s.db.currentPreset[index] = 3
    H:ImportBundledRoutes()
    assert(H:GetCurrentMDTPreset() == original and s.selection == 1)
end)

test("manual restoration leaves copies with an inherited seed tag independent", function()
    local s, H = setupBundles()
    local index = s.db.currentDungeonIdx
    H:SeedBundledRoutes()
    local customized = copy(s.db.presets[index][2])
    customized.text, customized.uid = "My copy", nil
    s.db.presets[index][2] = customized
    H:ImportBundledRoutes()
    local list = s.db.presets[index]
    assert(list[2] == customized and #list == 4 and list[3].uid == "bundled" .. index)
    list[1].value.pulls = {}
    H:SelectBundledRoute(index)
    assert(H:GetCurrentMDTPreset() == list[3])
end)

test("browsing another dungeon cannot redirect guide sharing, copy or its tooltip", function()
    local s, H = setup()
    local active = preset("Active route")
    active.value.currentDungeonIdx = 2
    s.db.presets[2], s.db.currentPreset[2] = {active}, 1
    H.activeDungeon, H._modernExpectedDungeonIdx, H.dungeonIdx, H._loadedPreset = true, 2, 2, active
    MythicDungeonToolsAPI.GetDungeonName = function(_, idx) return "Dungeon " .. idx end
    H:ShareRoute()
    H:CopyRouteString()
    assert(H:DecodeMDTPreset(s.sends[1][2]).value.currentDungeonIdx == 2)
    assert(H:DecodeMDTPreset(H.exportFrame.editBox.text).text == "Active route")
    assert(H:GetCurrentDungeonName() == "Dungeon 2" and s.db.currentDungeonIdx == 1)
end)

test("a temporarily hidden run still protects the guide dungeon for sharing and leader imports", function()
    local s, H = setup()
    local active = preset("Filtered route")
    active.value.currentDungeonIdx = 2
    s.db.presets[2], s.db.currentPreset[2] = {active}, 1
    H.activeDungeon, H._lastInstanceID = true, 314
    H._modernExpectedDungeonIdx, H.dungeonIdx, H._loadedPreset = 2, 2, active
    s.role, H.db.showAsHealer = "HEALER", false
    setInstance(true, "party", 314, 8)
    H:CheckInstance("settings")
    assert(not H.activeDungeon and not H.db.mapPopout)
    H:QueueModernPresetImport(preset("Wrong dungeon"), "Leader-OtherRealm")
    assert(not s.loadRequests and not H._pendingModernImport)
    H:CopyRouteString()
    assert(H:DecodeMDTPreset(H.exportFrame.editBox.text).text == "Filtered route")
    assert(s.db.currentDungeonIdx == 1)
end)

realPrint(string.format("%d compatibility tests passed", passed))
