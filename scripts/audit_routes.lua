-- Invoked by scripts/audit_routes.py using Lua 5.1. Use MDT's own sidebar
-- calculations as a reference and give MDTHelper only the rendered data.
local strict = arg[1] == "strict"
local M = {
    AddonName = "MythicDungeonTools", L = setmetatable({}, { __index = function(_, k) return k end }),
    UI = { Color = { ToHex = function() return "" end } }, RegisterDungeonLocation = function() end,
    dungeonList = {}, mapInfo = {}, dungeonMaps = {}, dungeonSubLevels = {},
    dungeonTotalCount = {}, mapPOIs = {}, dungeonEnemies = {},
}
local globals = {
    math = math, string = string, table = table, pairs = pairs, ipairs = ipairs,
    type = type, tonumber = tonumber, tostring = tostring, unpack = unpack,
}
for i = 3, #arg do
    local chunk = assert(loadfile(arg[i]))
    setfenv(chunk, globals)
    chunk(M.AddonName, M)
end

local H, ui = {}
if arg[2] ~= "-" then
    ui = dofile("scripts/audit_ui.lua")(arg[2])
    H = ui.H
else
    function GetLocale() return "enUS" end
    function CreateFrame() return { RegisterEvent = function() end, SetScript = function() end } end
    function wipe(t) for k in pairs(t) do t[k] = nil end end
    SlashCmdList = {}
    assert(loadfile("MDTHelper/Locales.lua"))("MDTHelper", H)
    assert(loadfile("MDTHelper/Core.lua"))("MDTHelper", H)
end

-- A two-number row starts a route and declares its length. Following triples
-- identify one clone by pull, enemy and clone index.
local routes = {}
for line in io.lines() do
    local a, b, c = line:match("^(%d+) (%d+) ?(%d*)$")
    a, b, c = tonumber(a), tonumber(b), tonumber(c)
    assert(a and b, "Invalid route data")
    if not c then
        local pulls = {}
        for i = 1, b do pulls[i] = {} end
        routes[#routes + 1] = { index = a, pulls = pulls }
    else
        local pull = routes[#routes].pulls[a]
        pull[b] = pull[b] or {}
        table.insert(pull[b], c)
    end
end

local total, short, missing, duplicate, mismatch, mapped = 0, 0, 0, 0, 0, 0
for _, route in ipairs(routes) do
    local idx, pulls = route.index, route.pulls
    local enemies = assert(M.dungeonEnemies[idx], "Missing MDT data for dungeon " .. idx)
    local needed = M.dungeonTotalCount[idx].normal
    local items, sum = M.SidebarModel.PullItems(pulls, {
        totalForces = needed, enemies = enemies,
        pullColor = function() return 1, 1, 1 end, healthOf = function() return 0 end,
    })
    total = total + #pulls
    if sum < needed then short = short + 1 end
    print(("%s  %d pulls  %d/%d (%.1f%%)%s"):format(M.mapInfo[idx].englishName,
        #pulls, sum, needed, 100 * sum / needed, sum < needed and "  SHORT by " .. (needed - sum) or ""))
    local seen, valid, mappedCounts, mappedForces = {}, {}, {}, {}
    for i, pull in ipairs(pulls) do
        valid[i], mappedCounts[i], mappedForces[i] = 0, 0, 0
        for e, clones in pairs(pull) do
            for _, c in ipairs(clones) do
                local key = e .. ":" .. c
                local name = enemies[e] and enemies[e].name or "unknown enemy"
                if not (enemies[e] and enemies[e].clones[c]) then
                    missing = missing + 1
                    print(("  Pull %d missing %s (%s)"):format(i, name, key))
                else
                    valid[i] = valid[i] + 1
                    if seen[key] then
                        duplicate = duplicate + 1
                        print(("  Pull %d repeats %s (%s) from pull %d"):format(i, name, key, seen[key]))
                    end
                end
                seen[key] = i
            end
        end
    end

    local preset = { value = { currentDungeonIdx = idx, pulls = pulls } }
    local db = { currentDungeonIdx = idx, currentPreset = { [idx] = 1 }, presets = { [idx] = { preset } } }
    MythicDungeonToolsAPI = {
        GetDB = function() return db end, GetEnemyForces = function() return nil, needed end,
    }
    assert(#M.dungeonSubLevels[idx] > 0, "No floors for dungeon " .. idx)
    for floor in ipairs(M.dungeonSubLevels[idx]) do
        local blips = {}
        for e, enemy in pairs(enemies) do
            for c, clone in pairs(enemy.clones) do
                if (clone.sublevel or 1) == floor then
                    blips[#blips + 1] = { enemyIdx = e, cloneIdx = c, data = enemy, clone = clone }
                end
            end
        end
        MDTFrame = {
            sidePanel = { GetChildren = function() return { kitProps = { id = "pulls", items = items } } end },
            mapPanelFrame = { GetChildren = function() return unpack(blips) end },
        }
        preset.value.currentSublevel, H._loadedPreset = floor, preset
        if ui then
            if type(M.dungeonMaps[idx][floor]) == "table" then
                for row = 1, 10 do
                    for col = 1, 15 do MDTFrame["largeMapPanelTile" .. row .. col] = ui.tile end
                end
            else
                for tile = 1, 12 do MDTFrame["mapPanelTile" .. tile] = ui.tile end
            end
        end
        assert(H:RebuildModernPullData() and #H.pulls == #pulls and H.totalForcesRequired == needed,
            "Could not load matching route data for dungeon " .. idx)
        local deficit, planned = H:GetRouteShortfall()
        assert(deficit == (sum < needed and needed - sum or nil) and (not deficit or planned == sum),
            "Helper warning disagrees with MDT total for dungeon " .. idx)
        if ui then ui:exercise(floor, sum, needed) end
        for i, pull in ipairs(H.pulls) do
            for _, position in ipairs(pull.clonePositions) do
                mappedCounts[i] = mappedCounts[i] + 1
                mappedForces[i] = mappedForces[i] + position.forces
            end
            if pull.totalForces ~= items[i].forces or pull.hasBoss ~= items[i].isBoss then
                mismatch = mismatch + 1
                print(("  Pull %d on floor %d disagrees with MDT forces or boss flag"):format(i, floor))
            end
        end
    end
    -- Check the map independently of the aggregate sidebar totals.
    for i, item in ipairs(items) do
        mapped = mapped + mappedCounts[i]
        if mappedCounts[i] ~= valid[i] or mappedForces[i] ~= item.forces then
            mismatch = mismatch + 1
            print(("  Pull %d mapped %d/%d clones and %d/%d forces"):format(i, mappedCounts[i], valid[i],
                mappedForces[i], item.forces))
        end
    end
end
print(("%d routes, %d pulls, %d short routes, %d mapped clones, %d missing clones, %d duplicates, %d helper mismatches")
    :format(#routes, total, short, mapped, missing, duplicate, mismatch))
if ui then ui:report() end
if mismatch > 0 or (strict and short + missing + duplicate > 0) then os.exit(1) end
