-- Load UI code with observable WoW frames. Geometry and glyph metrics still
-- need checking in the client. Never turn arbitrary missing methods into no-ops.
local log = print
return function(locale)
    local S = { objects = {}, opened = nil, portraits = 0, lines = 0, messages = {} }
    local methods = {}
    local function object(kind, name, parent, template)
        local f = setmetatable({
            kind = kind, frameName = name, parent = parent, template = template,
            shown = true, width = 0, height = 0, scale = 1, alpha = 1,
            points = {}, scripts = {}, events = {}, children = {},
        }, { __index = methods })
        if name then _G[name] = f end
        if parent then parent.children[#parent.children + 1] = f end
        S.objects[#S.objects + 1] = f
        if template == "OptionsSliderTemplate" then
            f.Low, f.High, f.Text = object("Font", nil, f), object("Font", nil, f), object("Font", nil, f)
        end
        return f
    end
    for _, name in ipairs({
        "SetFrameStrata", "SetDrawLayer", "SetTextureSliceMargins", "EnableMouseWheel",
        "SetWordWrap", "SetMaxLines", "SetJustifyV", "SetClampedToScreen",
        "RegisterForClicks", "RegisterForDrag", "SetNormalTexture", "SetPushedTexture", "SetDesaturated",
        "SetBackdrop", "SetRotation", "SetTexCoord", "SetBlendMode", "SetHitRectInsets", "SetTextInsets",
        "SetAutoFocus", "SetFocus", "HighlightText", "AddMaskTexture", "SetMinMaxValues",
        "SetUserPlaced", "SetValueStep", "SetObeyStepOnDrag", "StartMoving", "StopMovingOrSizing",
    }) do methods[name] = function() end end
    function methods:SetScript(event, callback) self.scripts[event] = callback end
    function methods:GetScript(event) return self.scripts[event] end
    function methods:HookScript(event, callback)
        local old = self.scripts[event]
        self.scripts[event] = function(...) if old then old(...) end; callback(...) end
    end
    function methods:RegisterEvent(event) self.events[event] = true end
    function methods:UnregisterEvent(event) self.events[event] = nil end
    function methods:GetName() return self.frameName end
    function methods:GetParent() return self.parent end
    function methods:GetChildren() return unpack(self.children) end
    function methods:SetSize(w, h) self.width, self.height = w, h end
    function methods:GetSize() return self.width, self.height end
    function methods:SetWidth(w) self.width = w end
    function methods:SetClipsChildren(v) self.clipsChildren = v end
    function methods:SetHeight(h) self.height = h end
    function methods:GetWidth() return self.width end
    function methods:GetHeight() return self.height end
    function methods:GetLeft() return self.left end
    function methods:GetTop() return self.top end
    function methods:SetText(text) self.text = text end
    function methods:GetText() return self.text end
    function methods:SetFont(...) self.font = { ... }; return true end
    function methods:SetJustifyH(v) self.align = v end
    function methods:SetTextColor(...) self.textColor = { ... } end
    function methods:SetColorTexture(...) self.color = { ... } end
    function methods:SetVertexColor(...) self.vertex = { ... } end
    function methods:SetTexture(t) self.texture = t end
    function methods:GetTexture() return self.texture end
    function methods:SetAtlas(t) self.atlas = t end
    function methods:SetAlpha(a) self.alpha = a end
    function methods:SetBackdropColor(...) self.backdrop = { ... } end
    function methods:SetBackdropBorderColor(...) self.borderColor = { ... } end
    function methods:SetPoint(key, related, relativePoint, x, y)
        if type(related) == "number" then x, y, related, relativePoint = related, relativePoint end
        self.points[key] = { key, related or self.parent, relativePoint or key, x or 0, y or 0 }
        self.point = self.points[key]
    end
    function methods:GetPoint() return unpack(self.point or { "CENTER", UIParent, "CENTER", 0, 0 }) end
    function methods:ClearAllPoints() self.point, self.points = nil, {} end
    function methods:SetAllPoints(other) self.fill = other or self.parent end
    function methods:SetShown(v)
        if self.shown == v then return end
        self.shown = v
        local cb = self.scripts[v and "OnShow" or "OnHide"]
        if cb then cb(self) end
    end
    function methods:Show() self:SetShown(true) end
    function methods:Hide() self:SetShown(false) end
    function methods:IsShown() return self.shown end
    function methods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function methods:SetFrameLevel(n) self.level = n end
    function methods:GetFrameLevel() return self.level or 1 end
    function methods:SetScale(n) self.scale = n end
    function methods:GetScale() return self.scale end
    function methods:GetEffectiveScale() return self.scale end
    function methods:EnableMouse(v) self.mouse = v end
    function methods:SetMovable(v) self.movable = v end
    function methods:SetEnabled(v) self.enabled = v end
    function methods:SetChecked(v) self.checked = v end
    function methods:GetChecked() return self.checked end
    function methods:SetValue(v)
        if self.value == v then return end
        self.value = v
        if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end
    end
    function methods:SetScrollChild(child) self.scrollChild = child; child.parent = self end
    function methods:SetHorizontalScroll(v) self.scrollX = v end
    function methods:SetVerticalScroll(v) self.scrollY = v end
    function methods:GetHorizontalScroll() return self.scrollX or 0 end
    function methods:GetVerticalScroll() return self.scrollY or 0 end
    function methods:CreateFontString(name, _, template) return object("Font", name, self, template) end
    function methods:CreateTexture(name) return object("Texture", name, self) end
    function methods:CreateMaskTexture() return object("Mask", nil, self) end
    function methods:SetHighlightTexture(t) self.highlight = self:CreateTexture(); self.highlight:SetTexture(t) end
    function methods:GetHighlightTexture() return self.highlight end
    function methods:SetOwner(f) self.owner, self.lines = f, {} end
    function methods:AddLine(text) self.lines[#self.lines + 1] = text end
    function methods:IsOwned(f) return self.owner == f end

    -- The in-game timer catches paint errors to keep the overlay recoverable.
    -- In a test, a partially painted UI must fail even if other checks pass.
    _G.print = function(first, ...)
        if type(first) == "string" and first:find("MDTHelper UI error:", 1, true) then error(first, 0) end
        log(first, ...)
    end
    _G.GetLocale = function() return locale or "enUS" end
    _G.CreateFrame = object
    _G.UIParent = object("Frame")
    UIParent:SetSize(1920, 1080)
    _G.GameTooltip = object("Tooltip")
    _G.GameTooltip_Hide = function() GameTooltip:Hide() end
    _G.STANDARD_TEXT_FONT = "client-font"
    _G.SlashCmdList, _G.UISpecialFrames = {}, {}
    _G.tinsert, _G.strlower = table.insert, string.lower
    _G.wipe = function(t) for k in pairs(t) do t[k] = nil end end
    _G.strtrim = function(value) return value:match("^%s*(.-)%s*$") end
    _G.C_Timer = { After = function(_, callback) callback() end }
    _G.Settings = {
        RegisterCanvasLayoutCategory = function(f) S.options = f; return { GetID = function() return 7 end } end,
        RegisterAddOnCategory = function() end,
        OpenToCategory = function(id) S.opened = id end,
    }
    _G.hooksecurefunc = function(t, k, hook)
        local old = t[k]
        t[k] = function(...) old(...); hook(...) end
    end
    _G.SetPortraitTextureFromCreatureDisplayID = function(f, id)
        f.displayId = id
        S.portraits = S.portraits + 1
    end
    _G.DrawLine = function() S.lines = S.lines + 1 end
    _G.InCombatLockdown = function() return S.combat or false end
    _G.GetCursorPosition = function() return S.x or 0, S.y or 0 end
    _G.MDTHelperDB, _G.MDT, _G.MDTFrame, _G.MythicDungeonToolsAPI = nil, nil, nil, nil
    S.H = {}
    function S:load(...)
        for _, module in ipairs({...}) do
            assert(loadfile("MDTHelper/" .. module .. ".lua"))("MDTHelper", self.H)
        end
    end
    function S:fire(event, ...)
        for _, obj in ipairs(self.objects) do
            if obj.events[event] and obj.scripts.OnEvent then obj.scripts.OnEvent(obj, event, ...) end
        end
    end
    function S:find(key, value)
        for _, obj in ipairs(self.objects) do if obj[key] == value then return obj end end
        error("Missing " .. key .. " " .. tostring(value))
    end
    return S
end
