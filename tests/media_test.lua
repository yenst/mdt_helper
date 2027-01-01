-- Run from the repository root or the extracted addon ZIP.
local S = dofile("tests/ui_mock.lua")("zhCN")
local function read(path)
    local f = assert(io.open("MDTHelper/" .. path, "rb"))
    local result = f:read("*a")
    f:close()
    return result
end
local keys, locales = {}, read("Locales.lua")
local modules = {}
for path in read("MDTHelper.toc"):gmatch("[^\r\n]+") do
    local name = path:match("^(%w+)%.lua$")
    if name then
        S:load(name)
        modules[#modules + 1] = name
        if name ~= "Locales" then
            local source = read(path)
            for key in source:gmatch('L%["(.-)"%]') do keys[key] = true end
        end
    end
end
assert(S.H == MDTHelper and S.H.UI and S.H.ToggleSettings and S.H.ToggleMapPopout and S.H.SeedBundledRoutes)
assert(type(MDTHelper_OnAddonCompartmentClick) == "function" and type(MDTHelper_OnAddonCompartmentEnter) == "function"
    and type(MDTHelper_OnAddonCompartmentLeave) == "function")
print("PASS TOC load order, standalone settings and launcher callbacks")

local count = 0
for key in pairs(keys) do
    assert(locales:find('L["' .. key .. '"] = "', 1, true), "Missing Simplified Chinese string: " .. key)
    count = count + 1
end
print("PASS all " .. count .. " literal UI keys have a zhCN translation")

local function tokens(s)
    local result = {}
    for spec in s:gmatch("%%[%.%d]*[%%sdf]") do result[#result + 1] = spec end
    for color in s:gmatch("|[cC]%x%x%x%x%x%x%x%x") do result[#result + 1] = color end
    for stop in s:gmatch("|r") do result[#result + 1] = stop end
    return table.concat(result, ",")
end
local seen = {}
for key in locales:gmatch('L%["(.-)"%] = "') do
    assert(not seen[key], "Duplicate translation: " .. key)
    seen[key] = true
    assert(tokens(key) == tokens(S.H.L[key]), "Format or color mismatch: " .. key)
end
print("PASS unique translations preserve format specifiers and color escapes")

local textures = {}
local function verify(path)
    if type(path) ~= "string" then return end
    local relative = path:match("^Interface\\AddOns\\MDTHelper\\(.+)")
    if relative and not textures[path] then
        textures[path] = true
        assert(#read(relative:gsub("\\", "/")) > 18)
    end
end
for _, obj in ipairs(S.objects) do verify(obj.texture) end
verify(S.H.IconTexture)
-- Exercise strings used only for state changes and lazy rows.
for _, key in ipairs({ "pause", "expand", "hidden", "check", "boss" }) do
    verify(S.H.UI.Glyph(UIParent, key, 15).texture)
end
print("PASS case-sensitive local texture paths")
