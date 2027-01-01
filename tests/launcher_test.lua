-- Run from the repository root with lua5.1 tests/launcher_test.lua.
local function setup(libraries, saved)
    local H = {
        IconTexture = "full-color-mark",
        L = setmetatable({}, { __index = function(_, key) return "localized " .. key end }),
        mapClicks = 0,
        settingsClicks = 0,
    }
    function H:ToggleMapPopout() self.mapClicks = self.mapClicks + 1 end
    function H:ToggleSettings() self.settingsClicks = self.settingsClicks + 1 end

    local frame = {}
    function frame:RegisterEvent(event) self.event = event end
    function frame:UnregisterEvent(event) assert(self.event == event); self.event = nil end
    function frame:SetScript(name, fn) self[name] = fn end
    _G.CreateFrame = function() return frame end
    _G.LibStub = libraries and function(name, silent)
        assert(silent == true, "launcher libraries must be optional")
        return libraries[name]
    end
    assert(loadfile("MDTHelper/Launcher.lua"))("MDTHelper", H)
    H.db = { enabled = true, minimap = saved }
    assert(frame.event == "PLAYER_LOGIN" and not H:HasMinimapIcon())
    frame:OnEvent("PLAYER_LOGIN")
    assert(not frame.event, "the launcher must register only once")
    return H
end

local function newBroker()
    local broker = {}
    function broker:NewDataObject(name, data)
        assert(name == "MDTHelper")
        if self.launcher then return nil end
        self.launcher = data
        return data
    end
    return broker
end

local icon = {}
function icon:IsRegistered(name) return self.name == name end
function icon:Register(name, data, settings)
    assert(not self.name, "duplicate icon")
    assert(not settings.showInCompartment, "the TOC owns the compartment entry")
    self.name, self.data, self.settings = name, data, settings
    self.visible = not settings.hide
end
function icon:Show(name) assert(name == self.name); self.visible = true end
function icon:Hide(name) assert(name == self.name); self.visible = false end

local tip = {}
function tip:AddLine(text) self[#self + 1] = text end

-- Native compartment actions still work when neither library is installed.
local H = setup(nil)
H:RefreshLauncher()
assert(H:IsMinimapShown() and not H:HasMinimapIcon())
assert(not H:SetMinimapShown(false) and H.db.minimap.hide)
MDTHelper_OnAddonCompartmentClick("MDTHelper", "RightButton")
MDTHelper_OnAddonCompartmentClick("MDTHelper", { buttonName = "LeftButton" })
MDTHelper_OnAddonCompartmentClick("MDTHelper", { buttonName = "RightButton" })
assert(H.mapClicks == 1 and H.settingsClicks == 2)
H.db.enabled = false
MDTHelper_OnAddonCompartmentClick("MDTHelper", "LeftButton")
assert(H.mapClicks == 1 and H.settingsClicks == 3)

local anchor = {}
_G.MenuUtil = {
    ShowTooltip = function(button, populate) assert(button == anchor); populate(tip) end,
    HideTooltip = function(button)
        assert(button == anchor)
        for i = 1, #tip do tip[i] = nil end
    end,
}
MDTHelper_OnAddonCompartmentEnter("MDTHelper", anchor)
assert(#tip == 2 and tip[2] == H.L["Overlay disabled. Click to open settings."])
MDTHelper_OnAddonCompartmentLeave("MDTHelper", anchor)
assert(#tip == 0)

-- An LDB bar works independently of LibDBIcon.
local broker = newBroker()
H = setup({ ["LibDataBroker-1.1"] = broker })
local launcher = broker.launcher
assert(not H:HasMinimapIcon() and launcher.type == "launcher")
assert(launcher.label == "MDTHelper" and launcher.icon == H.IconTexture)
launcher.OnTooltipShow(tip)
assert(tip[1] == "MDTHelper" and tip[2] == H.L["Left-click: Toggle dungeon map"])
assert(tip[3] == H.L["Right-click: Open settings"])
launcher.OnClick({}, "LeftButton")
launcher.OnClick({}, "RightButton")
assert(H.mapClicks == 1 and H.settingsClicks == 1)

-- A data bar receives progress even with the guide hidden in map-only mode.
H.currentPullIdx, H.pulls = 1, { {}, {}, {} }
H:RefreshLauncher()
assert(launcher.text == "MDTHelper", "previewing a route must keep the idle label")
H.activeDungeon, H.db.mapOnly = true, true
H:RefreshLauncher()
assert(launcher.text == "localized Pull 1 / 3" and launcher.label == "MDTHelper")
H.currentPullIdx = 2
H:RefreshLauncher()
assert(launcher.text == "localized Pull 2 / 3")
H.db.enabled = false
H:RefreshLauncher()
assert(launcher.text == "MDTHelper")
H.db.enabled, H.pulls = true, {}
H:RefreshLauncher()
assert(launcher.text == "MDTHelper")

local libs = { ["LibDataBroker-1.1"] = newBroker(), ["LibDBIcon-1.0"] = icon }
local saved = { hide = true, minimapPos = 205, showInCompartment = true }
H = setup(libs, saved)
assert(H:HasMinimapIcon() and not H:IsMinimapShown() and not icon.visible)
assert(icon.data == libs["LibDataBroker-1.1"].launcher and icon.settings == saved)
assert(H:SetMinimapShown(true) and icon.visible and not saved.hide)
assert(H:SetMinimapShown(false) and not icon.visible and saved.hide)
assert(saved.minimapPos == 205, "visibility must preserve the dragged position")

-- Handle both a claimed broker name and a pre-existing icon.
assert(not setup(libs):HasMinimapIcon())
libs["LibDataBroker-1.1"] = newBroker()
assert(not setup(libs):HasMinimapIcon())
assert(not setup({ ["LibDBIcon-1.0"] = icon }):HasMinimapIcon())

-- A fresh install shows both the MDT and MDTHelper buttons at distinct angles.
local freshIcon = { Register = icon.Register, IsRegistered = icon.IsRegistered }
H = setup({ ["LibDataBroker-1.1"] = newBroker(), ["LibDBIcon-1.0"] = freshIcon })
assert(H:IsMinimapShown() and freshIcon.visible)
assert(H.db.minimap.minimapPos and H.db.minimap.minimapPos ~= 225)
print("PASS native compartment, broker progress, minimap state and optional libraries")
