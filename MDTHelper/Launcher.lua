local addonName, H = ...
local L = H.L
local launcher, minimapIcon

local function Click(_, button)
    -- TOC callbacks receive a button name. Menu adapters can pass input data.
    if type(button) == "table" then button = button.buttonName end
    if button == "RightButton" or H.db.enabled == false then
        H:ToggleSettings()
    elseif not button or button == "LeftButton" then
        H:ToggleMapPopout()
    end
end

local function AddTooltipLines(tooltip)
    tooltip:AddLine(addonName, 1, 1, 1)
    if H.db.enabled == false then
        tooltip:AddLine(L["Overlay disabled. Click to open settings."], 0.8, 0.8, 0.8)
    else
        tooltip:AddLine(L["Left-click: Toggle dungeon map"], 0.8, 0.8, 0.8)
        tooltip:AddLine(L["Right-click: Open settings"], 0.8, 0.8, 0.8)
    end
end

-- WoW looks up these global callbacks from the TOC, even without LibDBIcon.
MDTHelper_OnAddonCompartmentClick = Click
function MDTHelper_OnAddonCompartmentEnter(_, button)
    if button and MenuUtil and MenuUtil.ShowTooltip then
        MenuUtil.ShowTooltip(button, AddTooltipLines)
    end
end

function MDTHelper_OnAddonCompartmentLeave(_, button)
    if button and MenuUtil and MenuUtil.HideTooltip then
        MenuUtil.HideTooltip(button)
    end
end

local function MinimapSettings()
    if type(H.db.minimap) ~= "table" then
        H.db.minimap = { hide = false }
    end
    return H.db.minimap
end

function H:HasMinimapIcon()
    return minimapIcon ~= nil
end

function H:IsMinimapShown()
    -- A minimap manager can temporarily hide or reparent the button.
    return not MinimapSettings().hide
end

function H:SetMinimapShown(shown)
    MinimapSettings().hide = not shown
    if not minimapIcon then return false end
    if shown then
        minimapIcon:Show(addonName)
    else
        minimapIcon:Hide(addonName)
    end
    return true
end

-- Broker displays such as EllesmereUI DataBars can show the current pull even
-- with the guide hidden in map-only mode. Keep the picker label stable.
function H:RefreshLauncher()
    if not launcher then return end
    local text = addonName
    if self.db.enabled and self.activeDungeon and #self.pulls > 0 then
        text = string.format(L["Pull %d / %d"], self.currentPullIdx, #self.pulls)
    end
    if launcher.text ~= text then launcher.text = text end
end

-- By login the saved variables are ready and MDT has loaded its libraries.
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local broker = LibStub and LibStub("LibDataBroker-1.1", true)
    if not broker then return end
    launcher = broker:NewDataObject(addonName, {
        type = "launcher",
        label = addonName,
        text = addonName,
        icon = H.IconTexture,
        OnClick = Click,
        OnTooltipShow = AddTooltipLines,
    })
    if not launcher then return end
    H:RefreshLauncher()

    -- Data bars can still use the broker when no minimap library is loaded.
    local icon = LibStub("LibDBIcon-1.0", true)
    if not icon or (icon.IsRegistered and icon:IsRegistered(addonName)) then return end
    local settings = MinimapSettings()
    -- MDT uses LibDBIcon's default 225 degrees. Start beside its button.
    if type(settings.minimapPos) ~= "number" then settings.minimapPos = 190 end
    settings.showInCompartment = nil -- The TOC already adds the menu entry.
    icon:Register(addonName, launcher, settings)
    minimapIcon = icon
end)
