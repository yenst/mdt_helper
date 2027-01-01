local name, H = ...
local E = rawget(_G, "EllesmereUI")
if not E then return end
local L, UI = H.L, H.UI

-- EllesmereUI supplies its widget factory on demand. Global search runs this
-- same builder with a recording factory, so creating frames, touching saved
-- settings or opening MDT here would also happen for a search.
local pages, definitions = {}, {}
for i, page in ipairs(H.optionPages) do
    pages[i], definitions[page.name] = page.name, page
end

local function BuildPage(pageName, parent, y)
    local W, spec = E.Widgets, definitions[pageName]
    if not W or not spec then return 0 end
    local _, height = W:SectionHeader(parent, spec.name, y)
    y = y - height
    for _, opt in ipairs(spec.rows) do
        if not opt.available or opt.available() then
            local function Set(value)
                opt.set(value)
                H:RefreshNativeSettings()
            end
            if opt.kind == "toggle" then
                _, height = W:Toggle(parent, opt.label, y, opt.get, Set, opt.tip)
            elseif opt.kind == "slider" then
                local label = opt.label .. (opt.suffix == "%" and " (%)" or " (px)")
                _, height = W:Slider(parent, label, y, opt.low, opt.high, opt.step, opt.get, Set, opt.tip)
            elseif opt.kind == "choice" then
                _, height = W:Dropdown(parent, opt.label, y, opt.values, opt.get, Set, opt.order, opt.tip)
            elseif opt.kind == "button" then
                _, height = W:Button(parent, opt.label, y, function()
                    opt.set()
                    H:RefreshSettings()
                end)
            end
            y = y - height
        end
    end
    return math.abs(y)
end

local moduleKey
if E.RegisterPlugin and E.RegisterPlugin(name, {
    label = name,
    modules = {{
        key = "Route", title = L["Route guide"], description = L["Live route guide for MDT dungeon routes"],
        pages = pages, buildPage = BuildPage,
    }},
}) then
    moduleKey = E.GetPluginModuleKey and E.GetPluginModuleKey(name, "Route")
    function H:OpenEllesmere()
        -- EUI can register modules with its separate options addon disabled.
        if not E.OpenPlugin or (E.EnsureOptionsLoaded and not E.EnsureOptionsLoaded()) then return false end
        local opened = E.OpenPlugin(name, "Route")
        if opened then self:RefreshEllesmere() end
        return opened
    end
    function H:RefreshEllesmere()
        if moduleKey and E.GetActiveModule and E.RefreshPage and E:GetActiveModule() == moduleKey then
            E:RefreshPage()
        end
    end
end

-- The third-party skin switch belongs to EUI. Until it invokes this callback,
-- retain the default typeface and colors, even when the plugin is registered.
if E.RegisterSkin then
    E.RegisterSkin(name, function(skin)
        UI.ApplySkin(skin)
        if skin.OnLooksChanged then
            skin.OnLooksChanged(function() UI.ApplySkin(skin) end)
        end
    end)
end

-- Unlock Mode uses UIParent units. WoW's SetPoint offsets are in the target
-- frame's space, including guide scale. Keep one position for both drag paths.
if not (E.MakeUnlockElement and E.RegisterUnlockElements) then return end
local function Mover(key, label, frame, dbKey, index)
    local function Scale() return frame:GetEffectiveScale() / UIParent:GetEffectiveScale() end
    return E.MakeUnlockElement({
        key = name .. "_" .. key, label = name .. " " .. label, group = name, order = index,
        getFrame = function() return frame end,
        getSize = function()
            local ratio = Scale()
            return frame:GetWidth() * ratio, frame:GetHeight() * ratio
        end,
        savePos = function(_, point, relative, x, y)
            local ratio = Scale()
            H.db[dbKey] = { point, relative, x / ratio, y / ratio }
            UI.Place(frame, dbKey)
        end,
        loadPos = function()
            local p = H.db[dbKey]
            if not p then return nil end
            local ratio = Scale()
            return { point = p[1], relPoint = p[2], x = p[3] * ratio, y = p[4] * ratio }
        end,
        clearPos = function()
            H.db[dbKey] = nil
            UI.Place(frame, dbKey)
        end,
        applyPos = function() UI.Place(frame, dbKey) end,
        elementOptions = moduleKey and { module = moduleKey, page = pages[index] },
        -- MDTHelper restores its own anchors. Route Discard and Reset
        -- through applyPos so a UIParent offset isn't scaled twice.
        ownsPosition = true, noInitHook = true, noSpecLayout = true, noResize = true,
    })
end
E:RegisterUnlockElements({
    Mover("Guide", L["Guide"], MDTHelperGuide, "framePoint", 1),
    Mover("Map", L["Map"], MDTHelperMapPopout, "mapPopoutPoint", 2),
})
