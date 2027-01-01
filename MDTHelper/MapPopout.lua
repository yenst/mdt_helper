local H = MDTHelper
local L, UI = H.L, H.UI

------------------------------------------------------------------------
-- Constants — match MDT exactly: sizex=840, sizey=555
------------------------------------------------------------------------
local MDT_W = 840
local MDT_H = 555
local DEFAULT_W = 300
local DEFAULT_H = 300
local MIN_SIZE = 150
local MAX_SIZE = 800
local BLIP_SIZE = 13
local BLIP_BOSS_SIZE = 25
local OFF_ROUTE_ALPHA = 0.4
local TITLE_H = 26
local ZOOM_BORDER = 50
local ROUTE_PAD = 18 -- Screen units, including the 25px boss portrait and its ring.
local ROUTE_SPAN = 200 -- MDT units across a compact window.
local BTN_SZ, BTN_GAP, CONTROL_RIGHT = 22, 2, 18
local CONTROL_W = 3 * BTN_SZ + 2 * BTN_GAP
local SURROUND_RADIUS = 20 -- only show surrounding mobs within this distance of the pull bbox

------------------------------------------------------------------------
-- State
------------------------------------------------------------------------
local currentDungeonIdx = nil
local currentSublevel = 1
local userZoomOffset = 0 -- manual zoom adjustment: negative = zoom out, positive = zoom in
local userPanOffsetX = 0 -- manual pan offset in panel-space pixels
local userPanOffsetY = 0 -- manual pan offset in panel-space pixels
local lastPullIdx, lastFullRoute, lastPreset, lastSource, manualFloor
local fitWholeRoute = false
local function ResetView()
    fitWholeRoute = false
    userZoomOffset, userPanOffsetX, userPanOffsetY = 0, 0, 0
end

------------------------------------------------------------------------
-- Main frame (outer chrome: title bar, backdrop, resize)
------------------------------------------------------------------------
local mf = CreateFrame("Frame", "MDTHelperMapPopout", UIParent, "BackdropTemplate")
mf:SetSize(DEFAULT_W, DEFAULT_H)
UI.Place(mf, "mapPopoutPoint")
mf:SetFrameStrata("MEDIUM")
mf:EnableMouse(true)
mf:Hide()

mf:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
mf:SetBackdropColor(0.04, 0.04, 0.04, 0.95)
mf:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

------------------------------------------------------------------------
-- Title bar
------------------------------------------------------------------------
local titleBar = CreateFrame("Frame", nil, mf)
titleBar:SetHeight(TITLE_H)
titleBar:SetPoint("TOPLEFT", 0, 0)
titleBar:SetPoint("TOPRIGHT", 0, 0)
titleBar:EnableMouse(true)

local titleBg = titleBar:CreateTexture(nil, "BACKGROUND")
titleBg:SetAllPoints()
titleBg:SetColorTexture(0.08, 0.08, 0.08, 1)

local titleText = titleBar:CreateFontString(nil, "OVERLAY")
UI.Font(titleText, 11)
titleText:SetText(L["Map"])
titleText:SetJustifyH("CENTER")
titleText:SetWordWrap(false)

local warning = UI.RouteWarning(mf)
local mapTop = TITLE_H
local UpdateMapPopout
local prevPullBtn = UI.Button(titleBar, "prev", L["Previous Pull"], function() H:RetreatPull() end)
prevPullBtn:SetPoint("LEFT", 2, 0)
local nextPullBtn = UI.Button(titleBar, "next", L["Next Pull"], function() H:AdvancePull() end)
nextPullBtn:SetPoint("LEFT", prevPullBtn, "RIGHT")

local closeBtn = UI.Button(titleBar, "close", L["Close"], function() H:ToggleMapPopout() end)
closeBtn:SetPoint("RIGHT", -2, 0)
local surroundBtn = UI.Button(titleBar, "nearby", function(tip)
    if H.db.mapFullRoute then
        tip:SetText(L["Surrounding Mobs"])
        tip:AddLine(L["Not available in full route view"], 0.8, 0.8, 0.8)
    else
        local state = H.db.mapShowSurround ~= false and L["shown"] or L["hidden"]
        tip:SetText(L["Surrounding Mobs: "] .. state, 1, 1, 1)
    end
end, function()
    H.db.mapShowSurround = H.db.mapShowSurround == false
    UpdateMapPopout(true)
    if H.RefreshSettings then H:RefreshSettings() end
end)
surroundBtn:SetPoint("RIGHT", closeBtn, "LEFT")

local fullRouteBtn = UI.Button(titleBar, "route", function(tip)
    tip:SetText(L["Full route: "] .. (H.db.mapFullRoute and L["all pulls"] or L["current pull only"]), 1, 1, 1)
    tip:AddLine(L["Toggle between current pull and full route view"], 0.8, 0.8, 0.8)
end, function()
    H.db.mapFullRoute = not H.db.mapFullRoute
    UpdateMapPopout()
    if H.RefreshSettings then H:RefreshSettings() end
end)
fullRouteBtn:SetPoint("RIGHT", surroundBtn, "LEFT")

-- Reserve the buttons' hit areas even at the 150 px minimum.
titleText:SetPoint("LEFT", nextPullBtn, "RIGHT", 1, 0)
titleText:SetPoint("RIGHT", fullRouteBtn, "LEFT", -1, 0)
local function UpdateTitle()
    local cur, n = H.currentPullIdx, #H.pulls
    if mf:GetWidth() < 196 or n > 99 then
        titleText:SetText(cur .. "/" .. n)
    else
        local fmt = H.db.mapFullRoute and mf:GetWidth() >= 248 and L["Route - Pull %d / %d"] or L["Pull %d / %d"]
        titleText:SetText(string.format(fmt, cur, n))
    end
    UI.SetButton(prevPullBtn, nil, false, cur <= 1)
    UI.SetButton(nextPullBtn, nil, false, cur >= n)
    local nearby = H.db.mapShowSurround ~= false
    UI.SetButton(surroundBtn, nearby and "nearby" or "hidden", nearby, H.db.mapFullRoute)
    UI.SetButton(fullRouteBtn, nil, H.db.mapFullRoute)
end

UI.Draggable(titleBar, mf, "mapPopoutPoint")
titleBar:SetScript("OnMouseUp", function(_, mouse)
    if mouse == "RightButton" then H:ToggleSettings() end
end)
titleBar:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(H:GetCurrentDungeonName() or L["Map"], unpack(UI.accent))
    GameTooltip:AddLine(L["Right-click: Open settings"], 0.85, 0.85, 0.85)
    GameTooltip:Show()
end)
titleBar:SetScript("OnLeave", GameTooltip_Hide)

------------------------------------------------------------------------
-- ScrollFrame — same pattern as MDT: ScrollFrame > mapPanel (scroll child)
-- ScrollFrame clips, mapPanel holds tiles+blips, SetScale on mapPanel for zoom,
-- SetHorizontalScroll / SetVerticalScroll for panning.
------------------------------------------------------------------------
local scrollFrame = CreateFrame("ScrollFrame", "MDTHelperMapScrollFrame", mf)
scrollFrame:SetPoint("TOPLEFT", 0, -TITLE_H)
scrollFrame:SetPoint("BOTTOMRIGHT", 0, 0)

------------------------------------------------------------------------
-- Map panel (scroll child) — base size = scrollFrame size (like MDT)
-- Tiles + blips are children of this frame.
------------------------------------------------------------------------
scrollFrame:EnableMouseWheel(true)
scrollFrame:EnableMouse(true)
scrollFrame:SetScript("OnMouseWheel", function(_, delta)
    userZoomOffset = userZoomOffset + delta * 0.3
    if UpdateMapPopout then UpdateMapPopout() end
end)

local mapPanel = CreateFrame("Frame", "MDTHelperMapPanel", nil)
mapPanel:SetSize(MDT_W, MDT_H)
scrollFrame:SetScrollChild(mapPanel)

-- Scrolling changes only the viewport. Never rebuild all outlines, portraits
-- and pull labels while dragging the map.
local function ClampScroll(value, content, viewport, zoom)
    local limit = math.max(0, content - viewport / zoom)
    return math.max(0, math.min(value, limit))
end

local panStartX, panStartY
local function Pan(self)
    local x, y = GetCursorPosition()
    local scale = self:GetEffectiveScale()
    local zoom = mapPanel:GetScale()
    local prevX, prevY = self:GetHorizontalScroll(), self:GetVerticalScroll()
    local newX = ClampScroll(prevX - (x - panStartX) / scale / zoom, mapPanel:GetWidth(), self:GetWidth(), zoom)
    local newY = ClampScroll(prevY + (y - panStartY) / scale / zoom, mapPanel:GetHeight(), self:GetHeight(), zoom)
    panStartX, panStartY = x, y
    userPanOffsetX = userPanOffsetX + newX - prevX
    userPanOffsetY = userPanOffsetY + newY - prevY
    self:SetHorizontalScroll(newX)
    self:SetVerticalScroll(newY)
end
scrollFrame:SetScript("OnMouseDown", function(self, mouse)
    if mouse ~= "LeftButton" then return end
    panStartX, panStartY = GetCursorPosition()
    self:SetScript("OnUpdate", Pan)
end)
local function StopPan(self) self:SetScript("OnUpdate", nil) end
scrollFrame:SetScript("OnMouseUp", StopPan)
scrollFrame:SetScript("OnHide", StopPan)

------------------------------------------------------------------------
-- Tiles: 4x3 (Blizzard)
------------------------------------------------------------------------
local tiles4 = {}
for i = 1, 12 do
    tiles4[i] = mapPanel:CreateTexture(nil, "BACKGROUND", nil, 0)
    tiles4[i]:Hide()
end
tiles4[1]:SetPoint("TOPLEFT", mapPanel, "TOPLEFT", 0, 0)
tiles4[2]:SetPoint("TOPLEFT", tiles4[1], "TOPRIGHT")
tiles4[3]:SetPoint("TOPLEFT", tiles4[2], "TOPRIGHT")
tiles4[4]:SetPoint("TOPLEFT", tiles4[3], "TOPRIGHT")
tiles4[5]:SetPoint("TOPLEFT", tiles4[1], "BOTTOMLEFT")
tiles4[6]:SetPoint("TOPLEFT", tiles4[5], "TOPRIGHT")
tiles4[7]:SetPoint("TOPLEFT", tiles4[6], "TOPRIGHT")
tiles4[8]:SetPoint("TOPLEFT", tiles4[7], "TOPRIGHT")
tiles4[9]:SetPoint("TOPLEFT", tiles4[5], "BOTTOMLEFT")
tiles4[10]:SetPoint("TOPLEFT", tiles4[9], "TOPRIGHT")
tiles4[11]:SetPoint("TOPLEFT", tiles4[10], "TOPRIGHT")
tiles4[12]:SetPoint("TOPLEFT", tiles4[11], "TOPRIGHT")

------------------------------------------------------------------------
-- Tiles: 15x10 (custom) — square, size = frame:GetWidth()/15
------------------------------------------------------------------------
local tiles15 = {}
for i = 1, 10 do
    tiles15[i] = {}
    for j = 1, 15 do
        local t = mapPanel:CreateTexture(nil, "BACKGROUND", nil, 5)
        t:Hide()
        tiles15[i][j] = t
        if i == 1 and j == 1 then
            t:SetPoint("TOPLEFT", mapPanel, "TOPLEFT", 0, 0)
        elseif j == 1 then
            t:SetPoint("TOPLEFT", tiles15[i - 1][j], "BOTTOMLEFT", 0, 0)
        else
            t:SetPoint("TOPLEFT", tiles15[i][j - 1], "TOPRIGHT", 0, 0)
        end
    end
end

------------------------------------------------------------------------
-- Match MDT's MainFrame:SetScale. The old 4-column texture grid has
-- five extra units per tile. The custom 15-column grid is exactly 840.
------------------------------------------------------------------------
local tileWidth
local function TileSize(columns, scale)
    return (MDT_W / columns + (columns == 4 and 5 or 0)) * scale
end

local function ResizeTiles(panelW)
    if tileWidth == panelW then return end
    tileWidth = panelW
    local sz4 = TileSize(4, panelW / MDT_W)
    for i = 1, 12 do tiles4[i]:SetSize(sz4, sz4) end
    local sz15 = TileSize(15, panelW / MDT_W)
    for i = 1, 10 do
        for j = 1, 15 do tiles15[i][j]:SetSize(sz15, sz15) end
    end
end

------------------------------------------------------------------------
-- Texture loading — same logic as MDT:UpdateMap
------------------------------------------------------------------------
local function HideAllTiles()
    for i = 1, 12 do tiles4[i]:Hide() end
    for i = 1, 10 do
        for j = 1, 15 do tiles15[i][j]:Hide() end
    end
end

local function LoadMapTextures(dungeonIdx, sublevel)
    HideAllTiles()
    currentDungeonIdx = nil
    local legacy = rawget(_G, "MDT")
    if not legacy or not legacy.dungeonMaps then
        -- MDT 6.2 keeps map metadata private, but its rendered tile textures
        -- are still available on the public UI frame. Mirror those textures.
        local source = rawget(_G, "MDTFrame")
        if not source then return false end
        -- The planner can be browsing a different dungeon during a key.
        -- Its tiles would put this run's enemies on an unrelated map.
        local db = H:GetMDTDB()
        if db and db.currentDungeonIdx ~= dungeonIdx then return false end
        local shown = false
        for i = 1, 12 do
            local src = source["mapPanelTile" .. i]
            local texture = src and src.GetTexture and src:GetTexture()
            if texture and (not src.IsShown or src:IsShown()) then
                tiles4[i]:SetTexture(texture)
                tiles4[i]:Show()
                shown = true
            end
        end
        for i = 1, 10 do
            for j = 1, 15 do
                local src = source["largeMapPanelTile" .. i .. j]
                local texture = src and src.GetTexture and src:GetTexture()
                if texture and (not src.IsShown or src:IsShown()) then
                    tiles15[i][j]:SetTexture(texture)
                    tiles15[i][j]:Show()
                    shown = true
                end
            end
        end
        if shown then
            currentSublevel = sublevel
            currentDungeonIdx = dungeonIdx
        end
        return shown
    end
    local mapData = legacy.dungeonMaps[dungeonIdx]
    if not mapData then return false end

    local textureInfo = mapData[sublevel]
    if not textureInfo then return false end

    if type(textureInfo) == "string" then
        -- Blizzard textures
        local mapName = mapData[0] or ""
        local tileFormat = 4
        if legacy.GetTileFormat then
            tileFormat = legacy:GetTileFormat(dungeonIdx, sublevel)
        end
        local path = "Interface\\WorldMap\\" .. mapName .. "\\"
        if tileFormat == 4 then
            for i = 1, 12 do
                tiles4[i]:SetTexture(path .. textureInfo .. i)
                tiles4[i]:Show()
            end
        else
            for i = 1, 10 do
                for j = 1, 15 do
                    local idx = (i - 1) * 15 + j
                    tiles15[i][j]:SetTexture(path .. textureInfo .. idx)
                    tiles15[i][j]:Show()
                end
            end
        end
    elseif type(textureInfo) == "table" and textureInfo.customTextures then
        -- Custom textures — always 15x10
        for i = 1, 10 do
            for j = 1, 15 do
                local idx = (i - 1) * 15 + j
                local texPath = textureInfo.customTextures .. "\\" .. sublevel .. "_" .. idx .. ".png"
                tiles15[i][j]:SetTexture(texPath)
                tiles15[i][j]:Show()
            end
        end
    else
        return false
    end

    currentSublevel = sublevel
    currentDungeonIdx = dungeonIdx
    return true
end

------------------------------------------------------------------------
-- Pooled portraits on the scroll child.
------------------------------------------------------------------------
local blips = {}
local activeBlipCount = 0

local MDT_RING_TEX = "Interface\\AddOns\\MythicDungeonTools\\Textures\\UI-EncounterJournalTextures"
local MDT_RING_L, MDT_RING_R, MDT_RING_T, MDT_RING_B = 0.85, 0.97, 0.43, 0.4865

local function CreateBlip()
    local bf = CreateFrame("Frame", nil, mapPanel)
    bf:SetSize(16, 16)
    bf:EnableMouse(true)

    -- Portrait texture (BORDER layer — below ring)
    local portrait = bf:CreateTexture(nil, "BORDER")
    portrait:SetAllPoints()
    bf.portrait = portrait

    -- Circular mask
    local mask = bf:CreateMaskTexture()
    mask:SetAllPoints(portrait)
    mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    portrait:AddMaskTexture(mask)

    -- Color overlay (ARTWORK layer — between portrait and ring)
    local overlay = bf:CreateTexture(nil, "ARTWORK")
    overlay:SetAllPoints()
    overlay:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMaskSmall")
    overlay:AddMaskTexture(mask)
    bf.overlay = overlay

    -- Ring (OVERLAY layer — on top)
    local ring = bf:CreateTexture(nil, "OVERLAY")
    ring:SetPoint("CENTER")
    ring:SetTexture(MDT_RING_TEX)
    ring:SetTexCoord(MDT_RING_L, MDT_RING_R, MDT_RING_T, MDT_RING_B)
    bf.ring = ring

    -- Tooltip
    bf:SetScript("OnEnter", function(self)
        if self.offRoute then self:SetAlpha(1) end
        if self.mobName then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            local txt = self.mobName
            if self.mobForces and self.mobForces > 0 then
                local pct = H.totalForcesRequired > 0
                    and string.format("%.1f%%", self.mobForces / H.totalForcesRequired * 100)
                    or "?"
                txt = txt .. "\n|cffffffff" .. pct .. "|r"
            end
            if self.mobIsBoss then txt = txt .. L["\n|cffffff00Boss|r"] end
            if self.isSurrounding then txt = txt .. L["\n|cffff4444Skip|r"] end
            GameTooltip:SetText(txt)
            if H.db.mapEditPulls then
                GameTooltip:AddLine(L["Left-click to add, right-click to remove."], 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end
    end)
    bf:SetScript("OnLeave", function(self)
        if self.offRoute then self:SetAlpha(OFF_ROUTE_ALPHA) end
        GameTooltip:Hide()
    end)

    -- Click-to-edit: add/remove this mob from the current pull. Track the cursor
    -- on mouse-down so a press that turns into a drag doesn't toggle the pull.
    bf:SetScript("OnMouseDown", function(self, button)
        self._downX, self._downY = GetCursorPosition()
        self._downButton = button
    end)
    bf:SetScript("OnHide", function(self) self._downButton = nil end)
    bf:SetScript("OnMouseUp", function(self, button)
        if self._downButton ~= button then return end
        self._downButton = nil
        if not H.db.mapEditPulls or not self.enemyIdx or not self.cloneIdx then return end
        local x, y = GetCursorPosition()
        local dx, dy = x - self._downX, y - self._downY
        if dx*dx + dy*dy > 100 then return end
        if button == "LeftButton" then
            H:TogglePullMob(self.enemyIdx, self.cloneIdx, true)
        elseif button == "RightButton" then
            H:TogglePullMob(self.enemyIdx, self.cloneIdx, false)
        end
    end)

    bf:Hide()
    return bf
end

local function GetBlip(idx)
    if blips[idx] then return blips[idx] end
    blips[idx] = CreateBlip()
    return blips[idx]
end

local function HideAllBlips()
    for i = 1, activeBlipCount do blips[i]:Hide() end
    activeBlipCount = 0
end

------------------------------------------------------------------------
-- Pull number labels pass pointer input through to the enemies below.
------------------------------------------------------------------------
local pullLabels = {}
local activeLabelCount = 0

local function GetPullLabel(idx)
    if pullLabels[idx] then return pullLabels[idx] end
    local lf = CreateFrame("Frame", nil, mapPanel)
    lf:SetSize(24, 18)
    lf:SetFrameLevel(mapPanel:GetFrameLevel() + 20)
    lf:EnableMouse(false) -- pass through mouse to blips below
    lf.text = lf:CreateFontString(nil, "OVERLAY")
    lf.text:SetPoint("CENTER")
    lf:Hide()
    pullLabels[idx] = lf
    return lf
end

local function HideAllLabels()
    for i = 1, activeLabelCount do pullLabels[i]:Hide() end
    activeLabelCount = 0
end

-- Both grids share the same origin and MDT coordinates, even when the
-- visible tiles occupy only part of the scroll child.
local function GetBaseScale()
    return (tileWidth or MDT_W) / MDT_W
end

------------------------------------------------------------------------
-- Pull outline drawing (convex hull, same approach as MDT PullOutlines)
------------------------------------------------------------------------
local OUTLINE_ALPHA = 0.8

-- Monotone chain retains the endpoints of collinear packs and handles
-- multiple spawns sharing a point without a traversal limit.
local function ByPosition(a, b)
    return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2])
end

local function Cross(a, b, c)
    return (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
end

local function Hull(points)
    if #points <= 1 then return points end
    table.sort(points, ByPosition)
    local hull = {}
    local function Add(p, base)
        while #hull > base and Cross(hull[#hull-1], hull[#hull], p) <= 0 do
            hull[#hull] = nil
        end
        hull[#hull+1] = p
    end
    for i = 1, #points do Add(points[i], 1) end
    local base = #hull
    for i = #points-1, 1, -1 do Add(points[i], base) end
    hull[#hull] = nil
    return hull
end

local circle = {}
for i = 1, 20 do
    local angle = math.pi * 2 * i / 20
    circle[i] = { math.cos(angle), math.sin(angle) }
end

local function RoundedHull(positions, scale, radius, bossRadius)
    local vertices = {}
    for _, cp in ipairs(positions) do
        if cp.sublevel == currentSublevel then
            vertices[#vertices+1] = { cp.x * scale, cp.y * scale, cp.isBoss and bossRadius or radius }
        end
    end
    local expanded = {}
    for _, v in ipairs(Hull(vertices)) do
        for _, offset in ipairs(circle) do
            expanded[#expanded+1] = { v[1] + v[3] * offset[1], v[2] + v[3] * offset[2] }
        end
    end
    return Hull(expanded)
end

local outlines, outlineCount = {}, 0
local SQUARE_TEX = "Interface\\AddOns\\MythicDungeonTools\\Textures\\Square_White"
local CIRCLE_TEX = "Interface\\AddOns\\MythicDungeonTools\\Textures\\Circle_White"

local function GetHullTex()
    outlineCount = outlineCount + 1
    local t = outlines[outlineCount]
    if t then
        t:SetRotation(0)
        t:SetTexCoord(0, 1, 0, 1)
        t:ClearAllPoints()
    else
        t = mapPanel:CreateTexture(nil, "ARTWORK", nil, -5)
        outlines[outlineCount] = t
    end
    return t
end

local function ReleaseOutlines()
    for i = 1, outlineCount do outlines[i]:Hide() end
    outlineCount = 0
end

local function DrawOutlineCircle(x, y, sz, r, g, b, a)
    local t = GetHullTex()
    t:SetTexture(CIRCLE_TEX)
    t:SetVertexColor(r, g, b, a)
    t:SetSize(sz * 1.1, sz * 1.1)
    t:SetPoint("CENTER", tiles4[1], "TOPLEFT", x, y)
    t:Show()
end

local function DrawOutlineLine(x1, y1, x2, y2, thickness, r, g, b, a)
    local t = GetHullTex()
    t:SetTexture(SQUARE_TEX)
    t:SetVertexColor(r, g, b, a)
    DrawLine(t, tiles4[1], x1, y1, x2, y2, thickness, 1.1, "TOPLEFT")
    t:Show()
    DrawOutlineCircle(x1, y1, thickness * 0.9, r, g, b, a)
end

local function DrawPull(pull, color, alpha, width)
    if not pull or not pull.clonePositions then return end
    local zoom = mapPanel:GetScale()
    local bossRadius = H.db.mapFullRoute and (BLIP_BOSS_SIZE / 2 + 3) / zoom
    local hull = RoundedHull(pull.clonePositions, GetBaseScale(), (BLIP_SIZE / 2 + 5) / zoom, bossRadius)
    for i, a in ipairs(hull) do
        local b = hull[(i % #hull) + 1]
        DrawOutlineLine(a[1], a[2], b[1], b[2], width / zoom, color[1], color[2], color[3], alpha)
    end
end

local function UpdateOutlines()
    ReleaseOutlines()
    local pull = H.pulls[H.currentPullIdx]
    DrawPull(pull, pull.color or UI.accent, OUTLINE_ALPHA, 2)
end

local WHITE = { 1, 1, 1 }
local function UpdateAllOutlines()
    ReleaseOutlines()
    for i, pull in ipairs(H.pulls) do
        if i ~= H.currentPullIdx then
            DrawPull(pull, WHITE, pull.completed and 0.35 or 0.6, pull.completed and 1.5 or 2)
        end
    end
    DrawPull(H.pulls[H.currentPullIdx], UI.accent, 1, 4)
end

------------------------------------------------------------------------
-- Sublevel detection
------------------------------------------------------------------------
local function GetPullSublevel(pull)
    if not pull or not pull.clonePositions or #pull.clonePositions == 0 then
        return 1
    end
    local counts = {}
    for _, cp in ipairs(pull.clonePositions) do
        local sl = cp.sublevel or 1
        counts[sl] = (counts[sl] or 0) + 1
    end
    local bestSL, bestCount = 1, 0
    for sl, c in pairs(counts) do
        if c > bestCount then bestSL, bestCount = sl, c end
    end
    return bestSL
end

------------------------------------------------------------------------
-- Legacy floor controls use their own row so they cannot cover the title.
------------------------------------------------------------------------
local sublevelButtons = {}

local function UpdateSublevelHighlight()
    for _, btn in ipairs(sublevelButtons) do
        if btn.idx == currentSublevel then
            btn.text:SetTextColor(unpack(UI.accent))
        else
            btn.text:SetTextColor(0.5, 0.5, 0.5)
        end
    end
end

local function UpdateSublevelButtons(dungeonIdx)
    for _, btn in ipairs(sublevelButtons) do btn:Hide() end
    local legacy = rawget(_G, "MDT")
    -- The modern public API can name sublevels but cannot switch MDT's private
    -- map renderer, so only expose floor switching on legacy MDT builds.
    if not legacy or not legacy.dungeonSubLevels then return end
    local sublevels = legacy.dungeonSubLevels[dungeonIdx]
    if not sublevels or #sublevels <= 1 then return end

    for i = 1, #sublevels do
        if not sublevelButtons[i] then
            local btn = CreateFrame("Button", nil, mf)
            btn:SetSize(20, 20)
            btn:SetFrameLevel(mf:GetFrameLevel() + 30)
            btn:EnableMouse(true)
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.15, 0.15, 0.15, 1)
            local txt = btn:CreateFontString(nil, "OVERLAY")
            UI.Font(txt, 11)
            txt:SetPoint("CENTER")
            btn.text = txt
            btn.idx = i
            btn:SetScript("OnClick", function(self)
                if not H.dungeonIdx then return end
                manualFloor = self.idx
                ResetView()
                UpdateMapPopout()
            end)

            btn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                local sl = legacy and legacy.dungeonSubLevels and H.dungeonIdx
                    and legacy.dungeonSubLevels[H.dungeonIdx]
                GameTooltip:SetText(sl and sl[self.idx] or (L["Floor "] .. self.idx), 1, 1, 1)
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            sublevelButtons[i] = btn
        end
        sublevelButtons[i].text:SetText(tostring(i))
        sublevelButtons[i].idx = i
        sublevelButtons[i]:ClearAllPoints()
        local columns = math.max(1, math.floor((mf:GetWidth() - 6) / 22))
        sublevelButtons[i]:SetPoint("TOPLEFT", 3 + ((i - 1) % columns) * 22, -mapTop - 3 - math.floor((i - 1) / columns) * 22)
        sublevelButtons[i]:Show()
    end
    UpdateSublevelHighlight()
end

------------------------------------------------------------------------
-- Camera geometry. MDT uses a negative Y from the top left. Work in
-- positive screen distances here and convert to scroll-child units once.
------------------------------------------------------------------------
local function Bounds(first, last)
    local box
    for i = first, last do
        local positions = H.pulls[i].clonePositions
        if positions then
            for _, cp in ipairs(positions) do
                if cp.sublevel == currentSublevel then
                    local x, y = cp.x, -cp.y
                    if not box then
                        box = { left=x, right=x, top=y, bottom=y }
                    else
                        box.left, box.right = math.min(box.left, x), math.max(box.right, x)
                        box.top, box.bottom = math.min(box.top, y), math.max(box.bottom, y)
                    end
                end
            end
        end
    end
    return box
end

-- Keep both tile grids, the outlines and the portraits in the same space.
local function SetCamera(sw, sh, base, zoom, w, h, left, top, x, y)
    ResizeTiles(MDT_W * base)
    local ox, oy = left / zoom, -top / zoom
    tiles4[1]:SetPoint("TOPLEFT", mapPanel, "TOPLEFT", ox, oy)
    tiles15[1][1]:SetPoint("TOPLEFT", mapPanel, "TOPLEFT", ox, oy)
    w, h = w / zoom, h / zoom
    mapPanel:SetSize(w, h)
    mapPanel:SetScale(zoom)
    x, y = ClampScroll(x / zoom, w, sw, zoom), ClampScroll(y / zoom, h, sh, zoom)
    local scrollX = ClampScroll(x + userPanOffsetX, w, sw, zoom)
    local scrollY = ClampScroll(y + userPanOffsetY, h, sh, zoom)
    userPanOffsetX, userPanOffsetY = scrollX - x, scrollY - y
    scrollFrame:SetHorizontalScroll(scrollX)
    scrollFrame:SetVerticalScroll(scrollY)
end

local function ZoomToPull(sw, sh, pull)
    local base = sw / MDT_W
    local fit, cx, cy = 1, MDT_W / 2, MDT_H / 2
    if pull then
        local w, h = pull.right - pull.left, pull.bottom - pull.top
        fit = math.min(sw / (w + 2 * ZOOM_BORDER), sh / (h + 2 * ZOOM_BORDER)) / base
        cx, cy = (pull.left + pull.right) / 2, (pull.top + pull.bottom) / 2
    end
    local zoom = math.max(math.min(1, fit), math.min(10, fit + userZoomOffset))
    userZoomOffset = zoom - fit
    local scale = base * zoom
    SetCamera(sw, sh, base, zoom, MDT_W * scale, MDT_H * scale, 0, 0,
        cx * scale - sw / 2, cy * scale - sh / 2)
end

-- Frame the selected pack against the natural map edges. The rest of the
-- route extends the pan range, so a distant boss cannot shift this view.
local function FrameAxis(view, size, scale, first, last, routeFirst, routeLast)
    local extent = size * scale
    local low = math.min(0, first * scale - ROUTE_PAD)
    local high = math.max(extent, last * scale + ROUTE_PAD)
    local start = ((first + last) * scale - view) / 2
    if high - low <= view then
        start = (low + high - view) / 2
    else
        start = math.max(low, math.min(start, high - view))
    end
    local origin = math.min(0, start, routeFirst * scale - ROUTE_PAD)
    local finish = math.max(extent, start + view, routeLast * scale + ROUTE_PAD)
    return finish - origin, -origin, start - origin
end

local function FitBounds(box, w, h)
    return math.min((w - 2 * ROUTE_PAD) / math.max(1, box.right - box.left),
                    (h - 2 * ROUTE_PAD) / math.max(1, box.bottom - box.top))
end

-- How far left would the pack have to move to clear the zoom controls?
-- Only count other pulls when the player is fitting the whole floor.
local function ControlOverlap(sw, sh, scale, left, top, whole)
    local x, y = sw - CONTROL_RIGHT - CONTROL_W - left, sh - BTN_SZ - 4 - top
    local overlap = 0
    local first, last = H.currentPullIdx, H.currentPullIdx
    if whole then first, last = 1, #H.pulls end
    for i = first, last do
        local positions = H.pulls[i].clonePositions
        if positions then
            for _, cp in ipairs(positions) do
                local radius = cp.isBoss and ROUTE_PAD or 14
                if cp.sublevel == currentSublevel and -cp.y * scale + radius > y then
                    overlap = math.max(overlap, cp.x * scale + radius - x)
                end
            end
        end
    end
    return overlap
end

local CONTROL_SPACE = BTN_SZ + 8
local function ProjectBounds(sw, sh, scale, route, focus, bottom)
    local w, left, x = FrameAxis(sw, MDT_W, scale, focus.left, focus.right, route.left, route.right)
    local h, top, y = FrameAxis(sh - bottom, MDT_H, scale, focus.top, focus.bottom, route.top, route.bottom)
    return w, h + bottom, left, top, x, y
end

local function FitAroundControls(sw, sh, scale, route, focus, whole, canShrink)
    local w, h, left, top, x, y = ProjectBounds(sw, sh, scale, route, focus, 0)
    local shift = ControlOverlap(sw, sh, scale, left - x, top - y, whole)
    if shift > 0 and x + shift <= math.min(w - sw, left + focus.left * scale - ROUTE_PAD) then
        x = x + shift
    elseif shift > 0 then
        local fit = FitBounds(focus, sw, sh - CONTROL_SPACE)
        if canShrink or scale <= fit then
            scale = math.min(scale, fit)
            w, h, left, top, x, y = ProjectBounds(sw, sh, scale, route, focus, CONTROL_SPACE)
        end
    end
    return scale, w, h, left, top, x, y
end

local mapCenter = { left=MDT_W/2, right=MDT_W/2, top=MDT_H/2, bottom=MDT_H/2 }
local function ZoomToFullRoute(sw, sh, pull)
    local base = math.min(sw / MDT_W, sh / MDT_H)
    local route = Bounds(1, #H.pulls) or mapCenter
    local whole = fitWholeRoute or not pull
    local focus = whole and route or pull
    -- Keep adjacent packs at a stable scale. Fill both axes unless the
    -- selected pack needs more room, or this floor has no planned enemies.
    local cover = math.max(sw / MDT_W, sh / MDT_H)
    local context = math.max(cover, math.min(1, sw / ROUTE_SPAN))
    local target = route == mapCenter and base or math.min(context, FitBounds(focus, sw, sh), base * 10)
    local scale, w, h, left, top, x, y = FitAroundControls(sw, sh, target, route, focus, whole, true)

    -- Wheel steps start from the actual fit, including any space reserved
    -- for controls. Recomputing that fit after a step can reverse the zoom.
    if math.abs(userZoomOffset) < 0.000001 then
        userZoomOffset = 0
    else
        local auto = scale / base
        local minimum = math.min(1, FitBounds(route, sw, sh - CONTROL_SPACE) / base)
        local zoom = math.max(minimum, math.min(10, auto + userZoomOffset))
        userZoomOffset = zoom - auto
        local atMinimum = zoom == minimum
        if atMinimum then
            focus, whole = route, true
            userPanOffsetX, userPanOffsetY = 0, 0
        end
        scale, w, h, left, top, x, y = FitAroundControls(sw, sh, base * zoom, route, focus, whole, atMinimum)
    end
    SetCamera(sw, sh, base, scale / base, w, h, left, top, x, y)
end

local function ZoomToRoute(fullRoute, skipZoom)
    local sw, sh = scrollFrame:GetSize()
    if sw <= 0 or sh <= 0 then return end
    -- An edit may change the pack bounds. Keep a manually positioned view
    -- still until the player resets the camera or changes pulls.
    if skipZoom and (not fullRoute or fitWholeRoute or userZoomOffset ~= 0
        or userPanOffsetX ~= 0 or userPanOffsetY ~= 0) then return end
    local pull = Bounds(H.currentPullIdx, H.currentPullIdx)
    if fullRoute then
        ZoomToFullRoute(sw, sh, pull)
    else
        ZoomToPull(sw, sh, pull)
    end
end

------------------------------------------------------------------------
-- Blip rendering
------------------------------------------------------------------------
local function SetupBlip(blip, cp, baseScale, sz, overlayR, overlayG, overlayB, overlayA)
    blip.offRoute = false
    blip:SetAlpha(1)
    blip:SetSize(sz, sz)
    blip.ring:SetSize(sz * 1.28, sz * 1.28)

    -- Portrait
    if blip.displayId ~= cp.displayId or not cp.displayId then
        blip.displayId = cp.displayId
        if not cp.displayId or not pcall(SetPortraitTextureFromCreatureDisplayID, blip.portrait, cp.displayId) then
            blip.portrait:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        end
    end
    blip.portrait:SetVertexColor(1, 1, 1, 1)

    -- Color overlay
    blip.overlay:SetVertexColor(overlayR, overlayG, overlayB, overlayA)

    -- Ring color matches overlay
    blip.ring:SetVertexColor(overlayR, overlayG, overlayB, 1)

    -- Tooltip data
    blip.mobName = cp.name
    blip.mobForces = cp.forces
    blip.mobIsBoss = cp.isBoss

    -- Identity for click-to-edit (which dungeon enemy/clone this blip represents)
    blip.enemyIdx = cp.enemyIdx
    blip.cloneIdx = cp.cloneIdx
    blip.sublevel = cp.sublevel

    blip:ClearAllPoints()
    blip:SetPoint("CENTER", tiles4[1], "TOPLEFT", cp.x * baseScale, cp.y * baseScale)
    blip:Show()
end

local function UpdateBlips()
    HideAllBlips()
    if not H.pulls or not H.currentPullIdx then return end
    local pull = H.pulls[H.currentPullIdx]
    if not pull or not pull.clonePositions then return end

    local baseScale = GetBaseScale()
    local zoomScale = mapPanel:GetScale() or 1

    -- Build lookup of all clones in pulls up to and including current (already killed or being pulled)
    local pullCloneKeys = {}
    for i = 1, H.currentPullIdx do
        local p = H.pulls[i]
        if p and p.clonePositions then
            for _, cp in ipairs(p.clonePositions) do
                if cp.enemyIdx and cp.cloneIdx then
                    pullCloneKeys[cp.enemyIdx .. "_" .. cp.cloneIdx] = true
                end
            end
        end
    end

    -- Compute pull bounding box for proximity filtering (in original MDT coords)
    local minX, maxX, minY, maxY
    for _, cp in ipairs(pull.clonePositions) do
        if cp.sublevel == currentSublevel then
            if not minX or cp.x < minX then minX = cp.x end
            if not maxX or cp.x > maxX then maxX = cp.x end
            if not minY or cp.y < minY then minY = cp.y end
            if not maxY or cp.y > maxY then maxY = cp.y end
        end
    end

    local idx = 0

    -- 1) Surrounding Mobs: nearby clones on this sublevel NOT in current pull — red overlay
    local showSurround = H.db.mapShowSurround ~= false
    local allClones = H.allClonePositions and H.allClonePositions[currentSublevel]
    if showSurround and allClones and minX then
        local rad = SURROUND_RADIUS
        for _, cp in ipairs(allClones) do
            local key = cp.enemyIdx .. "_" .. cp.cloneIdx
            if not pullCloneKeys[key] then
                if cp.x >= minX - rad and cp.x <= maxX + rad
                    and cp.y >= minY - rad and cp.y <= maxY + rad then
                    idx = idx + 1
                    local blip = GetBlip(idx)
                    local sz = BLIP_SIZE / zoomScale
                    if cp.isBoss then sz = BLIP_BOSS_SIZE / zoomScale end
                    SetupBlip(blip, cp, baseScale, sz, 0.7, 0.1, 0.1, 0.6)
                    blip.isSurrounding = true
                    blip:SetFrameLevel(mapPanel:GetFrameLevel() + 2)
                end
            end
        end
    end

    -- 2) Current pull mobs on top — no color overlay, just portraits
    for _, cp in ipairs(pull.clonePositions) do
        if cp.sublevel == currentSublevel then
            idx = idx + 1
            local blip = GetBlip(idx)
            local sz = BLIP_SIZE / zoomScale
            if cp.isBoss then sz = BLIP_BOSS_SIZE / zoomScale end
            SetupBlip(blip, cp, baseScale, sz, 0, 0, 0, 0)
            blip.isSurrounding = false
            blip:SetFrameLevel(mapPanel:GetFrameLevel() + 5)
        end
    end

    activeBlipCount = idx
end

------------------------------------------------------------------------
-- Full route blip rendering — all pulls at once
------------------------------------------------------------------------
local function UpdateFullRouteBlips()
    HideAllBlips()
    if not H.allClonePositions then return end

    local allClones = H.allClonePositions[currentSublevel]
    if not allClones then return end

    -- Build lookup: clone key -> pullIdx (first pull that contains it)
    local cloneKeyToPull = {}
    for pullIdx, pull in ipairs(H.pulls) do
        if pull.clonePositions then
            for _, cp in ipairs(pull.clonePositions) do
                if cp.enemyIdx and cp.cloneIdx then
                    local key = cp.enemyIdx .. "_" .. cp.cloneIdx
                    if not cloneKeyToPull[key] then
                        cloneKeyToPull[key] = pullIdx
                    end
                end
            end
        end
    end

    local baseScale = GetBaseScale()
    local zoomScale = mapPanel:GetScale() or 1
    local idx = 0

    for _, cp in ipairs(allClones) do
        idx = idx + 1
        local blip = GetBlip(idx)
        local sz = BLIP_SIZE / zoomScale
        if cp.isBoss then sz = BLIP_BOSS_SIZE / zoomScale end

        local key = cp.enemyIdx .. "_" .. cp.cloneIdx
        local pIdx = cloneKeyToPull[key]
        if pIdx then
            -- Part of a pull: full brightness portrait
            SetupBlip(blip, cp, baseScale, sz, 0, 0, 0, 0)
            blip:SetFrameLevel(mapPanel:GetFrameLevel() + (pIdx == H.currentPullIdx and 5 or 3))
        else
            -- Keep unplanned enemies available for edits without obscuring
            -- the numbered route. Hover restores the full portrait.
            SetupBlip(blip, cp, baseScale, sz, 0.3, 0.3, 0.3, 0.6)
            blip.offRoute = true
            blip:SetAlpha(OFF_ROUTE_ALPHA)
            blip:SetFrameLevel(mapPanel:GetFrameLevel() + 1)
        end
        blip.isSurrounding = false
    end

    activeBlipCount = idx
end

------------------------------------------------------------------------
-- Full route pull number labels
------------------------------------------------------------------------
local function UpdateFullRouteLabels()
    HideAllLabels()
    if not H.pulls or #H.pulls == 0 then return end

    local baseScale = GetBaseScale()
    local zoomScale = mapPanel:GetScale() or 1
    local labelIdx = 0

    for pullIdx, pull in ipairs(H.pulls) do
        if pull.clonePositions and #pull.clonePositions > 0 then
            local cx, cy, count = 0, 0, 0
            for _, cp in ipairs(pull.clonePositions) do
                if cp.sublevel == currentSublevel then
                    cx = cx + cp.x
                    cy = cy + cp.y
                    count = count + 1
                end
            end

            if count > 0 then
                cx = cx / count
                cy = cy / count
                labelIdx = labelIdx + 1
                local lf = GetPullLabel(labelIdx)
                local isCurrent = (pullIdx == H.currentPullIdx)
                local isCompleted = pull.completed

                -- Counter-scale the frame so wheel zoom cannot turn a pull
                -- number into a large overlay covering the entire pack.
                local scale = baseScale * zoomScale
                local fontSize = math.max(isCurrent and 18 or 12, math.min(20, 20 * scale))
                lf:SetScale(1 / zoomScale)
                UI.Font(lf.text, fontSize)

                -- Gold text, dimmed for completed
                if isCompleted then
                    lf.text:SetTextColor(0.5, 0.45, 0.2, 0.6)
                elseif isCurrent then
                    lf.text:SetTextColor(1, 0.82, 0, 1)
                else
                    lf.text:SetTextColor(1, 0.82, 0, 0.9)
                end

                lf.text:SetText(tostring(pullIdx))
                lf:SetFrameLevel(mapPanel:GetFrameLevel() + (isCurrent and 21 or 20))
                lf:SetSize(fontSize * 2, fontSize * 1.4)
                lf:ClearAllPoints()
                lf:SetPoint("CENTER", tiles4[1], "TOPLEFT", cx * scale, cy * scale)
                lf:SetAlpha(1)
                lf:Show()
            end
        end
    end

    activeLabelCount = labelIdx
end

------------------------------------------------------------------------
-- Map control buttons (bottom-right overlay on the map area)
------------------------------------------------------------------------
local controlBar = CreateFrame("Frame", nil, mf)
controlBar:SetSize(CONTROL_W, BTN_SZ)
controlBar:SetPoint("BOTTOMRIGHT", -CONTROL_RIGHT, 4)
controlBar:SetFrameLevel(mf:GetFrameLevel() + 30)
local controlBg = controlBar:CreateTexture(nil, "BACKGROUND")
controlBg:SetAllPoints()
controlBg:SetColorTexture(0.035, 0.04, 0.055, 0.88)

local zoomInBtn = UI.Button(controlBar, "plus", L["Zoom in"], function()
    userZoomOffset = userZoomOffset + 0.3
    UpdateMapPopout()
end, BTN_SZ)
zoomInBtn:SetPoint("RIGHT")
local zoomOutBtn = UI.Button(controlBar, "minus", L["Zoom out"], function()
    userZoomOffset = userZoomOffset - 0.3
    UpdateMapPopout()
end, BTN_SZ)
zoomOutBtn:SetPoint("RIGHT", zoomInBtn, "LEFT", -BTN_GAP, 0)
local resetBtn = UI.Button(controlBar, "fit", function(tip)
    tip:SetText(L["Reset view"])
    if H.db.mapFullRoute then
        tip:AddLine(L["Right-click to fit all pulls on this floor."], 0.8, 0.8, 0.8)
    end
end, function(_, mouse)
    ResetView()
    fitWholeRoute = H.db.mapFullRoute and mouse == "RightButton"
    UpdateMapPopout()
end, BTN_SZ)
resetBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
resetBtn:SetPoint("RIGHT", zoomOutBtn, "LEFT", -BTN_GAP, 0)
zoomInBtn.tipAnchor, zoomOutBtn.tipAnchor, resetBtn.tipAnchor = "ANCHOR_TOP", "ANCHOR_TOP", "ANCHOR_TOP"

------------------------------------------------------------------------
-- Resize handle (corner grip — adjusts both width and height)
------------------------------------------------------------------------
local resizeHandle = CreateFrame("Frame", nil, mf)
resizeHandle:SetSize(16, 16)
resizeHandle:SetPoint("BOTTOMRIGHT", 0, 0)
resizeHandle:EnableMouse(true)
resizeHandle:SetFrameLevel(mf:GetFrameLevel() + 30)

local resizeIndicator = UI.Glyph(resizeHandle, "resize", 13)
resizeIndicator:SetVertexColor(0.75, 0.78, 0.85)
resizeHandle:SetScript("OnEnter", function() resizeIndicator:SetVertexColor(unpack(UI.accent)) end)
resizeHandle:SetScript("OnLeave", function() resizeIndicator:SetVertexColor(0.75, 0.78, 0.85) end)

local function Resize(self)
    local x, y = GetCursorPosition()
    local scale = mf:GetEffectiveScale()
    local w = math.max(MIN_SIZE, math.min(self.startW + (x - self.startX) / scale, MAX_SIZE))
    local h = math.max(MIN_SIZE, math.min(self.startH + (self.startY - y) / scale, MAX_SIZE))
    if w == mf:GetWidth() and h == mf:GetHeight() then return end
    mf:SetSize(w, h)
    UpdateMapPopout()
end
resizeHandle:SetScript("OnMouseDown", function(self, mouse)
    if mouse ~= "LeftButton" or H.db.locked then return end
    UI.PinForResize(mf, "mapPopoutPoint")
    self.startX, self.startY = GetCursorPosition()
    self.startW, self.startH = mf:GetSize()
    self:SetScript("OnUpdate", Resize)
end)
resizeHandle:SetScript("OnMouseUp", function(self)
    if not self:GetScript("OnUpdate") then return end
    self:SetScript("OnUpdate", nil)
    H.db.mapPopoutSize = { mf:GetSize() }
    if H.RefreshSettings then H:RefreshSettings() end
end)
resizeHandle:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)

local function ApplyMapOpacity(alpha)
    local p, h = UI.panel, UI.header
    mf:SetBackdropColor(p[1], p[2], p[3], p[4] * alpha)
    titleBg:SetColorTexture(h[1], h[2], h[3], alpha)
end
UI.OnTheme(function()
    titleText:SetTextColor(unpack(UI.accent))
    ApplyMapOpacity(H.db.bgAlpha or 1)
end)

local HOVER_ALPHA = 0.85
mf:SetScript("OnEnter", function()
    local alpha = H.db.bgAlpha or 1
    if alpha < HOVER_ALPHA then ApplyMapOpacity(HOVER_ALPHA) end
end)
mf:SetScript("OnLeave", function()
    ApplyMapOpacity(H.db.bgAlpha or 1)
end)

------------------------------------------------------------------------
-- Main update
------------------------------------------------------------------------
local unavailable = mf:CreateFontString(nil, "OVERLAY")
UI.Font(unavailable, 11)
unavailable:SetPoint("CENTER", 0, -6)
unavailable:SetWidth(134)
unavailable:SetText(L["Map unavailable in MDT"])
unavailable:Hide()

-- A scenario update can change forces many times during a single pull. Only
-- redraw the expensive layers when the actual route, view or styling changed.
-- Rebuilding the route gives every pull a new table, including after edits.
local rendered = {}
mf:HookScript("OnHide", function() rendered.pull = nil end)
UpdateMapPopout = function(skipZoom, fromGuide)
    if not mf:IsShown() then return end
    if not H.dungeonIdx or not H.pulls or #H.pulls == 0 then
        mf:Hide()
        return
    end

    local pull = H.pulls[H.currentPullIdx]
    if not pull then return end

    local isFullRoute = H.db.mapFullRoute

    if currentDungeonIdx ~= H.dungeonIdx or lastFullRoute ~= isFullRoute
        or lastPullIdx ~= H.currentPullIdx or lastPreset ~= H._loadedPreset or lastSource ~= pull._source then
        ResetView()
        manualFloor = nil
        skipZoom, fromGuide = false, false
    end
    lastPullIdx, lastFullRoute = H.currentPullIdx, isFullRoute
    lastPreset, lastSource = H._loadedPreset, pull._source

    -- Modern MDT only exposes the currently rendered floor's tiles.
    local value = H._loadedPreset and H._loadedPreset.value
    local floor = H:IsModernMDT() and type(value) == "table" and value.currentSublevel
    local sublevel = floor or manualFloor or GetPullSublevel(pull)
    UpdateTitle()
    local top = TITLE_H + warning:Refresh(not MDTHelperGuide:IsShown(), TITLE_H + 1)
    if top ~= mapTop then
        mapTop = top
        scrollFrame:SetPoint("TOPLEFT", 0, -mapTop)
        skipZoom = false
    end
    resizeHandle:SetShown(not H.db.locked)
    ApplyMapOpacity(H.db.bgAlpha or 1)
    if currentDungeonIdx ~= H.dungeonIdx or currentSublevel ~= sublevel then
        ResetView()
        local loaded = LoadMapTextures(H.dungeonIdx, sublevel)
        unavailable:SetShown(not loaded)
        controlBar:SetShown(loaded)
        if not loaded then
            HideAllBlips()
            HideAllLabels()
            ReleaseOutlines()
            for _, button in ipairs(sublevelButtons) do button:Hide() end
            return
        end
        skipZoom, fromGuide = false, false
    end
    local w, h = scrollFrame:GetSize()
    local completed = isFullRoute and H:GetCompletedCount() or 0
    if fromGuide and rendered.pull == pull and rendered.floor == currentSublevel
        and rendered.full == isFullRoute and rendered.nearby == H.db.mapShowSurround
        and rendered.completed == completed and rendered.theme == UI.accent
        and rendered.w == w and rendered.h == h and rendered.top == mapTop then return end
    rendered.pull, rendered.floor, rendered.completed = pull, currentSublevel, completed
    rendered.full, rendered.nearby, rendered.theme = isFullRoute, H.db.mapShowSurround, UI.accent
    rendered.w, rendered.h, rendered.top = w, h, mapTop
    UpdateSublevelButtons(H.dungeonIdx)
    ZoomToRoute(isFullRoute, skipZoom)

    if isFullRoute then
        UpdateAllOutlines()
        UpdateFullRouteBlips()
        UpdateFullRouteLabels()
    else
        HideAllLabels()
        UpdateOutlines()
        UpdateBlips()
    end
end

------------------------------------------------------------------------
-- Toggle
------------------------------------------------------------------------
function H:ToggleMapPopout()
    if mf:IsShown() or (self.db.mapPopout and self._modernMDTLoading) then
        self.db.mapPopout = false
        mf:Hide()
    elseif not self.db.enabled then
        print("|cff00ccffMDTHelper|r: " .. L["Enable the overlay in settings or with /mdth first."])
        return
    else
        self:PrepareMapRoute()
        if self._modernMDTLoading then
            -- Retain the player's request until the lazy UI supplies the
            -- route. A second click cancels opening without stopping MDT.
            self.db.mapPopout = true
            print("|cff00ccffMDTHelper|r: " .. L["Loading the MDT route…"])
            return
        end
        if #self.pulls == 0 then
            print(L["|cff00ccffMDTHelper|r: No route loaded in MDT"])
            return
        end
        self.db.mapPopout = true
    end
    self:UpdateUI()
end

------------------------------------------------------------------------
-- Hook into UI update cycle
------------------------------------------------------------------------
hooksecurefunc(H, "_DoUpdateUI", function()
    -- _editingPull is set while the user is adding/removing mobs on the map so
    -- this deferred refresh re-renders in place instead of re-centering the camera.
    local skipZoom = H._editingPull
    H._editingPull = nil
    if H.db.enabled and H.db.mapPopout and H.pulls and #H.pulls > 0 then
        if not mf:IsShown() then mf:Show() end
        UpdateMapPopout(skipZoom, true)
    elseif mf:IsShown() then
        mf:Hide()
    end
end)

------------------------------------------------------------------------
-- Expose update for external callers (e.g. Settings sliders)
------------------------------------------------------------------------
function H:ResetMapView()
    ResetView()
    UpdateMapPopout()
end

function H:RefreshMapPopout(skipZoom)
    if UpdateMapPopout then UpdateMapPopout(skipZoom) end
end

------------------------------------------------------------------------
-- Restore saved position and size
------------------------------------------------------------------------
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
initFrame:SetScript("OnEvent", function(self)
    UI.Place(mf, "mapPopoutPoint")
    if H.db.mapPopoutSize then
        mf:SetSize(H.db.mapPopoutSize[1], H.db.mapPopoutSize[2])
    end
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
end)
