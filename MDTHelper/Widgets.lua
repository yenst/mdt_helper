local _, H = ...
local UI = {}
H.UI = UI
H.IconTexture = "Interface\\AddOns\\MDTHelper\\MDTHelper.tga"

local media = "Interface\\AddOns\\MDTHelper\\Media\\Icons\\"
local listeners, fonts = {}, {}
local font, flags = STANDARD_TEXT_FONT, "OUTLINE"
UI.accent = { 0.26, 0.83, 1 }
UI.panel = { 0.045, 0.05, 0.067, 0.95 }
UI.header = { 0.093, 0.105, 0.143 }

-- Register once when creating chrome. No theme or add-on lookup on each pull.
function UI.OnTheme(fn)
    listeners[#listeners + 1] = fn
    fn()
end

function UI.Font(fs, size)
    fonts[fs] = size
    fs:SetFont(font, size, flags)
    -- The public skin helper also applies EUI's FontObject drop shadow.
    if UI.skin and UI.skin.Font then UI.skin.Font(fs) end
end

function UI.ApplySkin(skin)
    UI.skin = skin
    if skin.GetAccentColor then UI.accent = { skin.GetAccentColor() } end
    if skin.GetPanelColor then
        local r, g, b, a = skin.GetPanelColor()
        UI.panel = { r, g, b, a or 0.95 }
        UI.header = { r + (1-r)*0.055, g + (1-g)*0.055, b + (1-b)*0.055 }
    end
    if skin.GetFont then
        local path, outline = skin.GetFont()
        font, flags = path or STANDARD_TEXT_FONT, outline or "OUTLINE"
    end
    for fs, size in pairs(fonts) do
        if skin.Font then skin.Font(fs) else fs:SetFont(font, size, flags) end
    end
    for _, fn in ipairs(listeners) do fn() end
    if H.UpdateUI then H:UpdateUI() end
end

function UI.Glyph(parent, name, size)
    local tex = parent:CreateTexture(nil, "ARTWORK")
    tex:SetSize(size, size)
    tex:SetPoint("CENTER")
    tex:SetTexture(media .. name .. ".tga")
    return tex
end

-- Only one warning is shown, including when the map is the sole window.
function UI.RouteWarning(parent)
    local line = CreateFrame("Frame", nil, parent)
    line:SetHeight(16)
    local background = line:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.19, 0.1, 0.03, 0.92)
    local icon = UI.Glyph(line, "warning", 12)
    icon:ClearAllPoints()
    icon:SetPoint("LEFT", 5, 0)
    icon:SetVertexColor(1, 0.7, 0.26)
    local label = line:CreateFontString(nil, "OVERLAY")
    UI.Font(label, 10)
    label:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    label:SetPoint("RIGHT", -2, 0)
    label:SetJustifyH("LEFT")
    label:SetTextColor(1, 0.8, 0.45)
    label:SetWordWrap(false)
    line:EnableMouse(true)
    line:SetScript("OnEnter", function(self)
        local missing, planned = H:GetRouteShortfall()
        if not missing then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(string.format(H.L["Route short by %d forces"], missing))
        GameTooltip:AddLine(string.format(H.L["Planned forces %d / %d. Check your route in MDT."], planned, H.totalForcesRequired), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", GameTooltip_Hide)
    function line:Refresh(visible, top)
        local missing = visible and H:GetRouteShortfall()
        self:SetShown(not not missing)
        if not missing then return 0 end
        self:SetPoint("TOPLEFT", 3, -top)
        self:SetPoint("TOPRIGHT", -3, -top)
        label:SetText(string.format(H.L["Route short by %d forces"], missing))
        return 18
    end
    line:Hide()
    return line
end

local function Paint(button)
    local icon = button._icon
    if button.unavailable then
        icon:SetVertexColor(0.42, 0.45, 0.5)
    elseif button.hover then
        icon:SetVertexColor(1, 1, 1)
    elseif button.warning then
        icon:SetVertexColor(1, 0.69, 0.27)
    elseif button.active then
        icon:SetVertexColor(unpack(UI.accent))
    else
        icon:SetVertexColor(0.8, 0.84, 0.9)
    end
    button.indicator:SetShown(not not button.active and not button.unavailable)
end

-- Toggle state is indicated by an underline as well as tint.
function UI.SetButton(button, glyph, active, unavailable, warning)
    if glyph and button.glyph ~= glyph then
        button._icon:SetTexture(media .. glyph .. ".tga")
        button.glyph = glyph
    end
    button.active, button.unavailable, button.warning = active, unavailable, warning
    Paint(button)
end

local function Tooltip(button)
    GameTooltip:SetOwner(button, button.tipAnchor or "ANCHOR_BOTTOM")
    if type(button.hint) == "function" then
        button.hint(GameTooltip)
    else
        GameTooltip:SetText(button.hint, 1, 1, 1)
    end
    GameTooltip:Show()
end

function UI.Button(parent, glyph, hint, action, size)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size or 20, size or 20)
    button.glyph, button.hint = glyph, hint
    button._icon = UI.Glyph(button, glyph, 15)
    button:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    button:GetHighlightTexture():SetAlpha(0.12)
    button.indicator = button:CreateTexture(nil, "OVERLAY")
    button.indicator:SetSize(12, 1)
    button.indicator:SetPoint("BOTTOM", 0, 0)
    UI.OnTheme(function()
        local c = UI.accent
        button.indicator:SetColorTexture(c[1], c[2], c[3], 1)
        Paint(button)
    end)
    button:SetScript("OnEnter", function(self)
        self.hover = true
        Paint(self)
        Tooltip(self)
    end)
    button:SetScript("OnLeave", function(self)
        self.hover = nil
        Paint(self)
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(self, mouse)
        if self.unavailable then return end
        action(self, mouse)
        if self.hover and self:IsVisible() then Tooltip(self) end
    end)
    return button
end

-- Both the built-in drag handles and optional EUI movers store a UIParent
-- anchor. StartMoving can snap to a different edge, so retain both points.
function UI.Place(frame, key)
    local p = H.db[key]
    frame:ClearAllPoints()
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    elseif key == "framePoint" then
        frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -200)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- A CENTER or BOTTOMRIGHT anchor would move the opposite edge when resizing
-- from the grip. Preserve the on-screen top left, in the frame's own units.
function UI.PinForResize(frame, key)
    local x, top = frame:GetLeft(), frame:GetTop()
    if not x or not top then return end
    local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    H.db[key] = { "TOPLEFT", "TOPLEFT", x, top - UIParent:GetHeight() / ratio }
    UI.Place(frame, key)
end

function UI.Draggable(handle, frame, key)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function(self)
        if H.db.locked then return end
        self.dragging = true
        frame:StartMoving()
    end)
    local function Stop(self)
        if not self.dragging then return end
        self.dragging = nil
        frame:StopMovingOrSizing()
        local point, _, relative, x, y = frame:GetPoint()
        H.db[key] = { point, relative, x, y }
        frame:SetUserPlaced(false)
    end
    handle:SetScript("OnDragStop", Stop)
    handle:HookScript("OnHide", Stop)
end
