local H = MDTHelper
local L, UI = H.L, H.UI

------------------------------------------------------------------------
-- Config
------------------------------------------------------------------------
local WIDTH = 240
local HEADER_H, BAR_H = 26, 14
local LIST_TOP, MINI_TOP = HEADER_H + BAR_H + 6, HEADER_H + 2
local ROW_H = 26
local MOB_ROW_H = 28
local EXPANDED_TITLE_H = 4

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
local function Bg(frame, r, g, b, a)
    local t = frame:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(r, g, b, a)
    frame._bg = t
end

-- Track all background textures so we can fade them with the opacity slider
local bgTextures = {} -- { {tex, r, g, b, a}, ... }
local currentOpacity = 1

local function SetBg(frame, r, g, b, a)
    if not frame._bg then return end
    frame._bg:SetColorTexture(r, g, b, a * currentOpacity)
    -- Update tracked base values if registered
    if frame._bgIdx then
        local info = bgTextures[frame._bgIdx]
        info.r, info.g, info.b, info.a = r, g, b, a
    end
end

local function RegisterBg(frame, r, g, b, a)
    if frame._bg then
        bgTextures[#bgTextures + 1] = { tex = frame._bg, r = r, g = g, b = b, a = a }
        frame._bgIdx = #bgTextures
    end
end

local function RegisterTex(tex, r, g, b, a)
    local color = { tex = tex, r = r, g = g, b = b, a = a }
    bgTextures[#bgTextures + 1] = color
    return color
end

local function ApplyOpacity(alpha)
    currentOpacity = alpha
    for _, info in ipairs(bgTextures) do
        info.tex:SetColorTexture(info.r, info.g, info.b, info.a * alpha)
    end
end
function H:ApplyOpacity(alpha) ApplyOpacity(alpha) end

local function Text(parent, size, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    UI.Font(fs, size)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetTextColor(1, 1, 1)
    return fs
end

------------------------------------------------------------------------
-- Format forces as percentage of total
------------------------------------------------------------------------
local function ForcePct(forces)
    local needed = H.totalForcesRequired
    if needed and needed > 0 then
        return string.format("+%.1f%%", (forces / needed) * 100)
    end
    return "+" .. forces
end

------------------------------------------------------------------------
-- Safe portrait setter
------------------------------------------------------------------------
local function SetPortrait(texture, displayId)
    if texture.lastDisplayID and texture.lastDisplayID == displayId then return end
    texture.lastDisplayID = displayId
    if displayId then
        local ok = pcall(SetPortraitTextureFromCreatureDisplayID, texture, displayId)
        if not ok then
            texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        end
    else
        texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    end
end

------------------------------------------------------------------------
-- Main frame
------------------------------------------------------------------------
local f = CreateFrame("Frame", "MDTHelperGuide", UIParent)
f:SetSize(WIDTH, 300)
UI.Place(f, "framePoint")
f:SetFrameStrata("MEDIUM")
f:EnableMouse(true)
UI.Draggable(f, f, "framePoint")
f:Hide()
Bg(f, unpack(UI.panel))
RegisterBg(f, unpack(UI.panel))

------------------------------------------------------------------------
-- Header. Reserve the middle for the pull count at every UI scale.
------------------------------------------------------------------------
local headerBg = CreateFrame("Frame", nil, f)
headerBg:SetSize(WIDTH, HEADER_H)
headerBg:SetPoint("TOPLEFT")
Bg(headerBg, 0, 0, 0, 1)
RegisterBg(headerBg, 0, 0, 0, 1)

local shareBtn = UI.Button(headerBg, "share", function(tip)
    tip:SetText(L["Share Route"], unpack(UI.accent))
    tip:AddLine(L["Left-click: Send to group"], 0.85, 0.85, 0.85)
    tip:AddLine(L["Right-click: Copy export string"], 0.85, 0.85, 0.85)
end, function(_, mouse)
    if mouse == "RightButton" then H:CopyRouteString() else H:ShareRoute() end
end)
shareBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
shareBtn:SetPoint("LEFT", 2, 0)

local mapBtn = UI.Button(headerBg, "map", L["Toggle dungeon map overlay"], function()
    H:ToggleMapPopout()
end)
mapBtn:SetPoint("LEFT", shareBtn, "RIGHT")

local autoBtn = UI.Button(headerBg, "play", function(tip)
    local state = H.db.autoAdvance and L["|cff00ff00ON|r"] or L["|cffff4444OFF|r"]
    tip:SetText(L["Auto-Advance: "] .. state, unpack(UI.accent))
    tip:AddLine(L["Toggle automatic pull tracking. Disable when going off route, then use previous/next to navigate manually."], 0.85, 0.85, 0.85, true)
end, function()
    H:SetAutoAdvance(not H.db.autoAdvance)
    if H.RefreshSettings then H:RefreshSettings() end
end)
autoBtn:SetPoint("LEFT", mapBtn, "RIGHT")

local ShowDungeonDropdown
local dungeonSelBtn = UI.Button(headerBg, "pin", function(tip)
    local name = H:GetCurrentDungeonName() or L["Unknown"]
    local mode = H.db.dungeonOverride and L["|cffff8800Manual|r"] or L["|cff00ff00Auto|r"]
    tip:SetText(L["Dungeon: "] .. name, unpack(UI.accent))
    tip:AddLine(L["Mode: "] .. mode, 0.85, 0.85, 0.85)
    tip:AddLine(L["Click to select dungeon"], 0.85, 0.85, 0.85)
end, function() ShowDungeonDropdown() end)
dungeonSelBtn:SetPoint("LEFT", autoBtn, "RIGHT")

local nextBtn = UI.Button(headerBg, "next", L["Next Pull"], function() H:AdvancePull() end)
nextBtn:SetPoint("RIGHT", -2, 0)
local prevBtn = UI.Button(headerBg, "prev", L["Previous Pull"], function() H:RetreatPull() end)
prevBtn:SetPoint("RIGHT", nextBtn, "LEFT")
local minBtn = UI.Button(headerBg, "collapse", function(tip)
    tip:SetText(H.db.minimized and L["Expand guide"] or L["Minimize guide"], unpack(UI.accent))
    tip:AddLine(H.db.minimized and L["Show all pulls and the forces bar"] or L["Show the current and next pull only"], 0.85, 0.85, 0.85)
end, function()
    H.db.minimized = not H.db.minimized
    H:UpdateUI()
    if H.RefreshSettings then H:RefreshSettings() end
end)
minBtn:SetPoint("RIGHT", prevBtn, "LEFT")
local settingsBtn = UI.Button(headerBg, "settings", L["Settings"], function() H:ToggleSettings() end)
settingsBtn:SetPoint("RIGHT", minBtn, "LEFT")

local headerText = Text(headerBg, 11, "CENTER")
headerText:SetPoint("LEFT", dungeonSelBtn, "RIGHT", 1, 0)
headerText:SetPoint("RIGHT", settingsBtn, "LEFT", -1, 0)
headerText:SetWordWrap(false)

------------------------------------------------------------------------
-- Dungeon dropdown
------------------------------------------------------------------------
local DD_W = WIDTH
local DD_BTN_H = 24
local DD_MAX_VISIBLE = 15

-- Full-screen overlay to close dropdown when clicking outside
local ddOverlay = CreateFrame("Button", nil, UIParent)
ddOverlay:SetFrameStrata("DIALOG")
ddOverlay:SetAllPoints()
ddOverlay:RegisterForClicks("LeftButtonUp")
ddOverlay:SetFrameLevel(1)
ddOverlay:Hide()

local dungeonDD = CreateFrame("Frame", "MDTHelperDungeonDD", UIParent, "BackdropTemplate")
dungeonDD:SetFrameStrata("DIALOG")
dungeonDD:SetFrameLevel(10)
dungeonDD:SetClampedToScreen(true)
dungeonDD:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
dungeonDD:SetBackdropColor(0.06, 0.06, 0.06, 0.95)
dungeonDD:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
dungeonDD:Hide()
tinsert(UISpecialFrames, "MDTHelperDungeonDD")

ddOverlay:SetScript("OnClick", function() dungeonDD:Hide() end)
dungeonDD:SetScript("OnShow", function() ddOverlay:Show() end)
dungeonDD:SetScript("OnHide", function() ddOverlay:Hide() end)
f:HookScript("OnHide", function() dungeonDD:Hide() end)

-- Scrollable content area
local ddClip = CreateFrame("Frame", nil, dungeonDD)
ddClip:SetPoint("TOPLEFT", 2, -2)
ddClip:SetPoint("BOTTOMRIGHT", -2, 2)
ddClip:SetClipsChildren(true)

local ddContent = CreateFrame("Frame", nil, ddClip)
ddContent:SetPoint("TOPLEFT")
ddContent:SetSize(DD_W - 4, 1)

local ddScrollOff = 0
dungeonDD:EnableMouseWheel(true)
dungeonDD:SetScript("OnMouseWheel", function(_, delta)
    local contentH = ddContent:GetHeight()
    local viewH = ddClip:GetHeight()
    local maxOff = math.max(0, contentH - viewH)
    ddScrollOff = math.max(0, math.min(ddScrollOff - delta * DD_BTN_H * 3, maxOff))
    ddContent:SetPoint("TOPLEFT", 0, ddScrollOff)
end)

local ddButtons = {}

local function MakeDDButton()
    local btn = CreateFrame("Button", nil, ddContent)
    btn:SetSize(DD_W - 4, DD_BTN_H)
    btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
    btn:GetHighlightTexture():SetAlpha(0.2)

    btn.check = UI.Glyph(btn, "check", 13)
    btn.check:ClearAllPoints()
    btn.check:SetPoint("LEFT", 4, 0)
    btn.label = Text(btn, 11)
    btn.label:SetPoint("LEFT", 22, 0)

    btn.label:SetPoint("RIGHT", -4, 0)
    btn.label:SetJustifyH("LEFT")
    btn.label:SetWordWrap(false)

    return btn
end

ShowDungeonDropdown = function()
    if dungeonDD:IsShown() then dungeonDD:Hide(); return end
    local list = H:GetDungeonList()
    if #list == 0 then
        print(L["|cff00ccffMDTHelper|r: No dungeon data from MDT"])
        return
    end

    local db = H:GetMDTDB()
    local currentIdx = H.dungeonIdx or (db and db.currentDungeonIdx)
    local isOverride = H.db.dungeonOverride ~= nil
    local totalEntries = #list + 1 -- +1 for "Auto"

    -- Ensure enough buttons exist
    for i = #ddButtons + 1, totalEntries do
        ddButtons[i] = MakeDDButton()
    end

    -- "Auto" option at the top
    local ab = ddButtons[1]
    ab:SetPoint("TOPLEFT", 0, 0)
    ab.label:SetText(L["Auto (detect from zone)"])
    ab.label:SetTextColor(0.5, 0.8, 1)
    ab.check:SetShown(not isOverride)
    ab.check:SetVertexColor(unpack(UI.accent))
    ab:SetScript("OnClick", function()
        H:SetDungeonOverride(nil)
        dungeonDD:Hide()
    end)
    ab:Show()

    -- Dungeon entries
    for i, info in ipairs(list) do
        local btn = ddButtons[i + 1]
        btn:SetPoint("TOPLEFT", 0, -(i * DD_BTN_H))
        btn.label:SetText(info.name)
        btn.label:SetTextColor(1, 1, 1)

        local sel = isOverride and info.idx == H.db.dungeonOverride
        if not isOverride and info.idx == currentIdx then btn.label:SetTextColor(unpack(UI.accent)) end
        btn.check:SetShown(sel)
        btn.check:SetVertexColor(unpack(UI.accent))

        local idx = info.idx
        btn:SetScript("OnClick", function()
            H:SetDungeonOverride(idx)
            dungeonDD:Hide()
        end)
        btn:Show()
    end

    -- Hide extra buttons from previous showing
    for i = totalEntries + 1, #ddButtons do
        ddButtons[i]:Hide()
    end

    -- Size and position
    local contentH = totalEntries * DD_BTN_H
    ddContent:SetHeight(contentH)
    local visH = math.min(contentH + 4, DD_MAX_VISIBLE * DD_BTN_H + 4)
    dungeonDD:SetSize(DD_W, visH)
    dungeonDD:SetScale(f:GetScale())
    dungeonDD:ClearAllPoints()
    dungeonDD:SetPoint("TOPLEFT", dungeonSelBtn, "BOTTOMLEFT", 0, -2)

    ddScrollOff = 0
    ddContent:SetPoint("TOPLEFT", 0, 0)

    dungeonDD:Show()
end

------------------------------------------------------------------------
-- Forces bar
------------------------------------------------------------------------
local barFrame = CreateFrame("Frame", nil, f)
barFrame:SetSize(WIDTH - 8, BAR_H)
barFrame:SetPoint("TOPLEFT", 4, -HEADER_H - 2)
Bg(barFrame, 0.1, 0.11, 0.14, 1)
RegisterBg(barFrame, 0.1, 0.11, 0.14, 1)

local barFill = barFrame:CreateTexture(nil, "ARTWORK", nil, 1)
barFill:SetPoint("TOPLEFT")
barFill:SetSize(1, BAR_H)
local fillColor = RegisterTex(barFill, 0, 0, 0, 1)
local barText = Text(barFrame, 10, "CENTER")
barText:SetPoint("CENTER")
local warning = UI.RouteWarning(f)
local listTop = LIST_TOP

barFrame:EnableMouse(true)
barFrame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Enemy forces"])
    if H.livePullPercent > 0 then
        GameTooltip:AddLine(L["Gold shows forces already earned this combat."], 1, 0.84, 0.4, true)
    elseif H.db.efficiencyTracker then
        GameTooltip:AddLine(L["The difference compares actual forces with completed pulls."], 0.85, 0.85, 0.85, true)
    end
    GameTooltip:Show()
end)
barFrame:SetScript("OnLeave", GameTooltip_Hide)

UI.OnTheme(function()
    local a, b = UI.accent, UI.header
    headerText:SetTextColor(unpack(a))
    SetBg(f, unpack(UI.panel))
    SetBg(headerBg, b[1], b[2], b[3], 1)
    fillColor.r, fillColor.g, fillColor.b = a[1]*0.55, a[2]*0.55, a[3]*0.55
    ApplyOpacity(currentOpacity)
    dungeonDD:SetBackdropColor(unpack(UI.panel))
    dungeonDD:SetBackdropBorderColor(unpack(a))
end)

------------------------------------------------------------------------
-- Pull list content area
------------------------------------------------------------------------
local listSection = CreateFrame("Frame", nil, f)
listSection:SetPoint("TOPLEFT", 0, -LIST_TOP)
listSection:SetSize(WIDTH, 100)
listSection:SetClipsChildren(true)

local listContent = CreateFrame("Frame", nil, listSection)
listContent:SetPoint("TOPLEFT", 4, 0)
listContent:SetSize(WIDTH - 8, 1)

------------------------------------------------------------------------
-- Compact pull rows (reused for non-current pulls)
------------------------------------------------------------------------
local pullRows = {}

local LIST_PORTRAIT_SIZE = 20
local LIST_PORTRAIT_OVERLAP = 24
local MAX_PORTRAITS = 7

local function GetPullRow(i)
    if pullRows[i] then return pullRows[i] end

    local row = CreateFrame("Frame", nil, listContent)
    row:SetSize(WIDTH - 8, ROW_H)
    Bg(row, 0.08, 0.08, 0.08, 0.7)
    RegisterBg(row, 0.08, 0.08, 0.08, 0.7)

    row.num = Text(row, 9, "CENTER")
    row.num:SetPoint("LEFT", 2, 0)
    row.num:SetWidth(18)

    row.bossIcon = UI.Glyph(row, "boss", 15)
    row.bossIcon:ClearAllPoints()
    row.bossIcon:SetPoint("CENTER", row.num, "CENTER")
    row.bossIcon:SetVertexColor(1, 0.82, 0)

    row.bossIcon:Hide()

    -- Stacked portraits with circle border + count badge
    row.portraits = {}
    for j = 1, MAX_PORTRAITS do
        local pf = CreateFrame("Frame", nil, row)
        pf:SetSize(LIST_PORTRAIT_SIZE + 2, LIST_PORTRAIT_SIZE + 2)
        pf:SetPoint("LEFT", 20 + (j - 1) * LIST_PORTRAIT_OVERLAP, 0)
        pf:SetFrameLevel(row:GetFrameLevel() + j)

        -- Circle border
        pf.border = pf:CreateTexture(nil, "BACKGROUND")
        pf.border:SetAllPoints()
        pf.border:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall")
        pf.border:SetVertexColor(0.4, 0.4, 0.4, 1)

        -- Portrait
        pf.tex = pf:CreateTexture(nil, "ARTWORK")
        pf.tex:SetSize(LIST_PORTRAIT_SIZE, LIST_PORTRAIT_SIZE)
        pf.tex:SetPoint("CENTER")

        -- Circular mask
        local mask = pf:CreateMaskTexture()
        mask:SetAllPoints(pf.tex)
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall", "CLAMPTOBLACKADDITIVE",
            "CLAMPTOBLACKADDITIVE")
        pf.tex:AddMaskTexture(mask)

        -- Count badge on a high-level sub-frame so it's never covered
        pf.countFrame = CreateFrame("Frame", nil, pf)
        pf.countFrame:SetAllPoints()
        pf.countFrame:SetFrameLevel(row:GetFrameLevel() + MAX_PORTRAITS + 1)
        pf.count = pf.countFrame:CreateFontString(nil, "OVERLAY")
        UI.Font(pf.count, 10)
        pf.count:SetPoint("BOTTOMRIGHT", pf, "BOTTOMRIGHT", 2, -2)
        pf.count:SetTextColor(1, 1, 1)
        pf.count:Hide()

        -- Tooltip
        pf:EnableMouse(true)
        pf.mobName = ""
        pf.mobForces = ""
        pf:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.mobName, 1, 1, 1)
            if self.mobForces ~= "" then
                GameTooltip:AddLine(self.mobForces, 0.5, 0.7, 1)
            end
            GameTooltip:Show()
        end)
        pf:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        pf:Hide()
        row.portraits[j] = pf
    end

    row.cumPct = Text(row, 10, "RIGHT")
    row.cumPct:SetPoint("RIGHT", -2, 0)
    row.cumPct:SetWidth(42)
    row.cumPct:SetTextColor(0.76, 0.79, 0.84)

    row.check = UI.Glyph(row, "check", 14)
    row.check:ClearAllPoints()
    row.check:SetPoint("CENTER", row.num, "CENTER")
    row.check:SetVertexColor(0.35, 0.95, 0.65)

    row.check:Hide()

    row:Hide()
    pullRows[i] = row
    return row
end

------------------------------------------------------------------------
-- Expanded pull block (for current pull, rendered inline)
------------------------------------------------------------------------
local expandedBlock = CreateFrame("Frame", nil, listContent)
expandedBlock:SetSize(WIDTH - 8, EXPANDED_TITLE_H)
Bg(expandedBlock, 0.12, 0.1, 0.02, 0.9)
RegisterBg(expandedBlock, 0.12, 0.1, 0.02, 0.9)
expandedBlock:Hide()

local expandedCumPct = Text(expandedBlock, 10, "RIGHT")
expandedCumPct:SetPoint("TOPRIGHT", -2, -(EXPANDED_TITLE_H + (MOB_ROW_H - 10) / 2))
expandedCumPct:SetWidth(42)
expandedCumPct:SetTextColor(0.76, 0.79, 0.84)

-- Orange border for incomplete pulls
local incompleteBorder = CreateFrame("Frame", nil, expandedBlock, "BackdropTemplate")
incompleteBorder:SetPoint("TOPLEFT", -1, 1)
incompleteBorder:SetPoint("BOTTOMRIGHT", 1, -1)
incompleteBorder:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
incompleteBorder:SetBackdropBorderColor(1, 0.5, 0.1, 1)
incompleteBorder:SetFrameLevel(expandedBlock:GetFrameLevel() + 10)
incompleteBorder:Hide()

local expandedMobRows = {}

local PORTRAIT_SIZE = 24
local COL_COUNT_W = 20

local function GetExpandedMobRow(i)
    if expandedMobRows[i] then return expandedMobRows[i] end

    local row = CreateFrame("Frame", nil, expandedBlock)
    row:SetSize(WIDTH - 16, MOB_ROW_H)
    row:SetPoint("TOPLEFT", 6, -(EXPANDED_TITLE_H + (i - 1) * (MOB_ROW_H + 1)))
    row:EnableMouse(true)

    -- Column 1: count or boss icon
    row.count = Text(row, 10, "CENTER")
    row.count:SetPoint("LEFT", 0, 0)
    row.count:SetWidth(COL_COUNT_W)
    row.count:SetTextColor(0.7, 0.7, 0.7)

    row.skull = UI.Glyph(row, "boss", 15)
    row.skull:ClearAllPoints()
    row.skull:SetPoint("CENTER", row.count, "CENTER")
    row.skull:SetVertexColor(1, 0.82, 0)

    row.skull:Hide()

    -- Column 2: portrait with circle border
    row.portraitBorder = row:CreateTexture(nil, "BACKGROUND")
    row.portraitBorder:SetSize(PORTRAIT_SIZE + 2, PORTRAIT_SIZE + 2)
    row.portraitBorder:SetPoint("LEFT", COL_COUNT_W + 2, 0)
    row.portraitBorder:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall")
    row.portraitBorder:SetVertexColor(0.4, 0.4, 0.4, 1)

    row.portrait = row:CreateTexture(nil, "ARTWORK")
    row.portrait:SetSize(PORTRAIT_SIZE, PORTRAIT_SIZE)
    row.portrait:SetPoint("CENTER", row.portraitBorder, "CENTER")

    local mask = row:CreateMaskTexture()
    mask:SetAllPoints(row.portrait)
    mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall", "CLAMPTOBLACKADDITIVE",
        "CLAMPTOBLACKADDITIVE")
    row.portrait:AddMaskTexture(mask)

    -- Name text (shown next to portrait, smaller)
    row.name = Text(row, 10)
    row.name:SetPoint("LEFT", row.portrait, "RIGHT", 4, 0)
    -- Keep the first name clear of the cumulative forces column.
    row.name:SetPoint("RIGHT", row, "RIGHT", i == 1 and -46 or -2, 0)
    row.name:SetWordWrap(false)

    -- Tooltip on hover (includes forces)
    row.mobName = ""
    row.mobForces = ""
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.mobName, 1, 1, 1)
        if self.mobForces ~= "" then
            GameTooltip:AddLine(self.mobForces, 0.5, 0.7, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    row:Hide()
    expandedMobRows[i] = row
    return row
end

------------------------------------------------------------------------
-- Scroll
------------------------------------------------------------------------
local scrollOffset = 0
local scrolledPull, scrolledHeight
f:EnableMouseWheel(true)
f:SetScript("OnMouseWheel", function(_, delta)
    local contentH = listContent:GetHeight()
    local viewH = listSection:GetHeight()
    local maxOff = math.max(0, contentH - viewH)
    scrollOffset = math.max(0, math.min(scrollOffset - delta * 38, maxOff))
    listContent:SetPoint("TOPLEFT", 4, scrollOffset)
end)

------------------------------------------------------------------------
-- Resize handle (bottom edge)
------------------------------------------------------------------------
local MAX_FRAME_HEIGHT = 800

local resizeHandle = CreateFrame("Frame", nil, f)
resizeHandle:SetSize(WIDTH, 6)
resizeHandle:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
resizeHandle:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
resizeHandle:EnableMouse(true)
resizeHandle:SetFrameLevel(f:GetFrameLevel() + 10)

local resizeIndicator = resizeHandle:CreateTexture(nil, "OVERLAY")
resizeIndicator:SetSize(30, 2)
resizeIndicator:SetPoint("CENTER", resizeHandle, "CENTER", 0, 0)
resizeIndicator:SetColorTexture(0.5, 0.5, 0.5, 0)

local function UpdateResizeHandleVisibility()
    if H.db.locked or H.db.minimized then
        resizeHandle:EnableMouse(false)
        resizeIndicator:SetColorTexture(0.5, 0.5, 0.5, 0)
    else
        resizeHandle:EnableMouse(true)
        resizeIndicator:SetColorTexture(0.5, 0.5, 0.5, 0.4)
    end
end

resizeHandle:SetScript("OnEnter", function()
    if not H.db.locked then
        resizeIndicator:SetColorTexture(0, 0.8, 1, 0.7)
    end
end)
resizeHandle:SetScript("OnLeave", function()
    if not H.db.locked then
        resizeIndicator:SetColorTexture(0.5, 0.5, 0.5, 0.4)
    end
end)

local function Resize()
    local curY = select(2, GetCursorPosition()) / f:GetEffectiveScale()
    local newH = math.max(listTop + 46, math.min(f.resizeStartH + f.resizeStartY - curY, MAX_FRAME_HEIGHT))
    f:SetHeight(newH)
    listSection:SetHeight(math.max(newH - listTop - 6, 40))
end

resizeHandle:SetScript("OnMouseDown", function(self, btn)
    if btn ~= "LeftButton" or H.db.locked or H.db.minimized then return end
    UI.PinForResize(f, "framePoint")
    f.resizeStartY = select(2, GetCursorPosition()) / f:GetEffectiveScale()
    f.resizeStartH = f:GetHeight()
    self:SetScript("OnUpdate", Resize)
end)
resizeHandle:SetScript("OnMouseUp", function(self)
    if not self:GetScript("OnUpdate") then return end
    self:SetScript("OnUpdate", nil)
    H.db.frameHeight = listSection:GetHeight()
    scrolledPull = nil
    H:UpdateUI()
end)
resizeHandle:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)

------------------------------------------------------------------------
-- Hover: boost opacity when frame is transparent
------------------------------------------------------------------------
local HOVER_ALPHA = 0.85

f:SetScript("OnEnter", function()
    local alpha = H.db.bgAlpha or 1
    if alpha < HOVER_ALPHA then
        ApplyOpacity(HOVER_ALPHA)
    end
end)
f:SetScript("OnLeave", function()
    ApplyOpacity(H.db.bgAlpha or 1)
end)

------------------------------------------------------------------------
-- UI event coalescing
------------------------------------------------------------------------
function H:UpdateUI()
    if self._updatePending then return end
    self._updatePending = true
    C_Timer.After(0, function()
        self._updatePending = false
        local uiOk, uiErr = pcall(function() H:_DoUpdateUI() end)
        if not uiOk then
            print("|cffff0000MDTHelper UI error:|r " .. tostring(uiErr))
        end
    end)
end

function H:_DoUpdateUI()
    if self.RefreshLauncher then self:RefreshLauncher() end
    -- Restore position & scale only once on load
    if not self._positionRestored then
        f:SetScale(self.db and self.db.uiScale or 1)
        UI.Place(f, "framePoint")
        self._positionRestored = true
    end

    if not self.db or not self.db.enabled or self.db.mapOnly or not self.activeDungeon or #self.pulls == 0 then
        f:Hide()
        return
    end
    f:Show()
    f:SetScale(self.db.uiScale or 1)
    ApplyOpacity(self.db.bgAlpha or 1)
    local total = self:GetPullCount()
    local cur = self.currentPullIdx
    local n = #self.pulls
    local minimized = self.db.minimized
    local expandCurrent = not self.db.compactMode
    UI.SetButton(autoBtn, self.db.autoAdvance and "play" or "pause", self.db.autoAdvance, false, not self.db.autoAdvance)
    UI.SetButton(minBtn, minimized and "expand" or "collapse")
    UI.SetButton(prevBtn, nil, false, cur <= 1)
    UI.SetButton(nextBtn, nil, false, cur >= total)
    UI.SetButton(dungeonSelBtn, nil, self.db.dungeonOverride ~= nil, false, self.db.dungeonOverride ~= nil)
    UI.SetButton(mapBtn, nil, self.db.mapPopout)
    headerText:SetText(total > 99 and (cur .. "/" .. total) or string.format(L["Pull %d / %d"], cur, total))

    barFrame:SetShown(not minimized)
    listTop = minimized and MINI_TOP or LIST_TOP
    listTop = listTop + warning:Refresh(true, listTop)
    listSection:SetPoint("TOPLEFT", 0, -listTop)

    -- Pre-compute cumulative forces for each pull
    local cumForces = {}
    local runningForces = 0
    for i = 1, n do
        runningForces = runningForces + self.pulls[i].totalForces
        cumForces[i] = runningForces
    end

    local needed = self.totalForcesRequired > 0 and self.totalForcesRequired or runningForces
    if not minimized then self:UpdatePullForcesDisplay(needed) end

    -- Build the expanded block for the current pull
    local pull = self.pulls[cur]
    local expandedHeight = EXPANDED_TITLE_H
    expandCurrent = expandCurrent and pull and #pull.enemies > 0
    if expandCurrent then
        local numEnemies = #pull.enemies
        for i = 1, math.max(numEnemies, #expandedMobRows) do
            local row = GetExpandedMobRow(i)
            if i <= numEnemies then
                local e = pull.enemies[i]
                if e.isBoss then
                    row.count:Hide()
                    row.skull:Show()
                    row.name:SetTextColor(1, 0.82, 0)
                    row.portraitBorder:SetVertexColor(0.9, 0.75, 0.1, 1)
                else
                    row.skull:Hide()
                    row.count:SetText(tostring(e.numClones))
                    row.count:Show()
                    row.name:SetTextColor(0.95, 0.95, 0.95)
                    row.portraitBorder:SetVertexColor(0.4, 0.4, 0.4, 1)
                end
                -- Portrait
                SetPortrait(row.portrait, e.displayId)
                row.mobName = e.name
                row.name:SetText(e.name)
                if e.forces > 0 then
                    row.mobForces = e.numClones ..
                    "x " .. ForcePct(e.forces) .. " = " .. ForcePct(e.forces * e.numClones)
                else
                    row.mobForces = ""
                end
                row:SetPoint("TOPLEFT", 6, -(EXPANDED_TITLE_H + (i - 1) * (MOB_ROW_H + 1)))
                row:Show()
            else
                row:Hide()
                row.skull:Hide()
                row.count:Hide()
            end
        end

        expandedHeight = EXPANDED_TITLE_H + numEnemies * (MOB_ROW_H + 1) + 4
        expandedBlock:SetHeight(expandedHeight)
        expandedBlock:Show()

        -- Cumulative % on expanded block
        if needed > 0 and cumForces[cur] then
            expandedCumPct:SetText(string.format("%.1f%%", (cumForces[cur] / needed) * 100))
            expandedCumPct:Show()
        else
            expandedCumPct:Hide()
        end

        -- Incomplete pull — orange outline
        if pull.incomplete then
            incompleteBorder:Show()
        else
            incompleteBorder:Hide()
        end

    else
        expandedBlock:Hide()
    end

    -- Reuse compact rows by visible slot. Minimized mode should allocate at
    -- most two rows even when the route has hundreds of pulls.
    local yOff, visibleRows = 0, 0
    local first, last = minimized and cur or 1, minimized and math.min(cur + 1, n) or n
    for i = first, last do
        if i == cur and expandCurrent then
            expandedBlock:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, -yOff)
            yOff = yOff + expandedHeight + 2
        else
            visibleRows = visibleRows + 1
            local row, p = GetPullRow(visibleRows), self.pulls[i]
            row:Show()
            row:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, -yOff)
            yOff = yOff + ROW_H + 1

            row.num:SetText(tostring(i))
            local pr, pg, pb = 0.7, 0.7, 0.7
            if p.color then
                pr = tonumber(p.color[1]) or 0.7
                pg = tonumber(p.color[2]) or 0.7
                pb = tonumber(p.color[3]) or 0.7
                if pr > 1 or pg > 1 or pb > 1 then pr, pg, pb = pr / 255, pg / 255, pb / 255 end
            end

            -- Populate stacked portraits (one per enemy type)
            local ptIdx = 0
            for _, e in ipairs(p.enemies) do
                ptIdx = ptIdx + 1
                if ptIdx > MAX_PORTRAITS then break end
                local pf = row.portraits[ptIdx]
                SetPortrait(pf.tex, e.displayId)
                pf.mobName = e.name
                if e.forces > 0 then
                    pf.mobForces = e.numClones ..
                    "x " .. ForcePct(e.forces) .. " = " .. ForcePct(e.forces * e.numClones)
                else
                    pf.mobForces = ""
                end
                if e.isBoss then
                    pf.border:SetVertexColor(0.9, 0.75, 0.1, 1)
                    pf.count:Hide()
                elseif e.numClones > 1 then
                    pf.border:SetVertexColor(0.4, 0.4, 0.4, 1)
                    pf.count:SetText(tostring(e.numClones))
                    pf.count:Show()
                else
                    pf.border:SetVertexColor(0.4, 0.4, 0.4, 1)
                    pf.count:Hide()
                end
                pf:Show()
            end
            -- Hide unused portraits
            for j = ptIdx + 1, MAX_PORTRAITS do
                row.portraits[j]:Hide()
            end

            -- Cumulative % up to this pull
            if needed > 0 and cumForces[i] then
                row.cumPct:SetText(string.format("%.1f%%", (cumForces[i] / needed) * 100))
                row.cumPct:Show()
            else
                row.cumPct:Hide()
            end

            local dimPortraits = false
            if p.completed then
                SetBg(row, 0.06, 0.06, 0.06, 0.7)
                row.num:Hide()
                row.bossIcon:Hide()
                row.check:Show()
                row.cumPct:SetTextColor(0.56, 0.59, 0.63)
                dimPortraits = true
            else
                if i == cur then
                    SetBg(row, p.incomplete and 0.3 or 0.18, 0.12, 0.02, 0.9)
                    pr, pg, pb = 1, 0.82, 0
                else
                    SetBg(row, 0.08, 0.08, 0.08, 0.7)
                end
                row.check:Hide()
                if p.hasBoss then
                    row.num:Hide()
                    row.bossIcon:Show()
                else
                    row.num:Show()
                    row.bossIcon:Hide()
                end
                row.num:SetTextColor(pr, pg, pb)
                row.cumPct:SetTextColor(0.76, 0.79, 0.84)
            end
            -- Dim portraits for completed pulls
            for j = 1, math.min(ptIdx, MAX_PORTRAITS) do
                row.portraits[j]:SetAlpha(dimPortraits and 0.3 or 1)
            end
        end
    end
    for i = visibleRows + 1, #pullRows do pullRows[i]:Hide() end

    listContent:SetHeight(math.max(yOff, 1))

    -- Size the frame to fit
    local customH = self.db.frameHeight
    local maxListH
    if customH and not minimized then
        maxListH = customH
    else
        maxListH = math.min(yOff, 500)
    end
    local totalHeight = listTop + maxListH + 6
    f:SetHeight(totalHeight)
    listSection:SetHeight(maxListH)
    UpdateResizeHandleVisibility()

    -- Keep manual scroll while forces tick. Follow the active row again
    -- when the player advances or a different route is selected.
    if minimized then
        scrollOffset, scrolledPull = 0, nil
    else
        local activeHeight = expandCurrent and expandedHeight or ROW_H
        if scrolledPull ~= pull or scrolledHeight ~= activeHeight then
            local context = math.max(0, math.min(40, maxListH - activeHeight))
            scrollOffset = math.max(0, (cur - 1) * (ROW_H + 1) - context)
            scrolledPull, scrolledHeight = pull, activeHeight
        end
        scrollOffset = math.min(scrollOffset, math.max(0, yOff - maxListH))
    end
    listContent:SetPoint("TOPLEFT", 4, scrollOffset)
end

function H:UpdatePullForcesDisplay(needed)
    if not f:IsShown() then return end
    local gained = self.totalForcesGained
    needed = needed or self.totalForcesRequired
    if needed <= 0 then
        barFill:SetWidth(1)
        barText:SetText("")
        return
    end
    local pct = math.min(gained / needed, 1)
    barFill:SetWidth(math.max(pct * (WIDTH - 8), 1))
    local text = gained .. "/" .. needed .. "  " .. math.floor(pct * 100) .. "%"
    -- The gold value is a subset of gained, never a forecast. Outside
    -- combat this space shows the difference versus completed pulls.
    if self.livePullPercent > 0 then
        text = text .. string.format("  |cFFFFCC00+%.1f%%|r", self.livePullPercent)
    elseif self.db.efficiencyTracker and not self.keyCompleted and self.currentPullIdx > 1 then
        local planned = 0
        for i = 1, self.currentPullIdx do
            local pull = self.pulls[i]
            if pull and pull.completed then planned = planned + pull.totalForces end
        end
        local diff = (gained - planned) / needed * 100
        if diff >= 0.1 then
            text = text .. string.format("  |cFF00FF00+%.1f%%|r", diff)
        elseif diff <= -0.1 then
            text = text .. string.format("  |cFFFF6666%.1f%%|r", diff)
        end
    end
    barText:SetText(text)
end
