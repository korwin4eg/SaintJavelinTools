local _, ns = ...

-- The addon's look: flat dark panels with thin borders, the guild's blue and yellow as accents.
-- Everything is drawn with plain textures, so no Blizzard templates are needed.
local UI = {}
ns.UI = UI

local C = {
    bg       = { 0.055, 0.060, 0.075, 0.96 },  -- window
    title    = { 0.085, 0.092, 0.115, 1 },     -- title bar
    panel    = { 0.090, 0.098, 0.120, 0.92 },  -- panels inside the window
    field    = { 0.035, 0.040, 0.050, 0.95 },  -- input fields
    button   = { 0.140, 0.150, 0.180, 1 },
    hover    = { 1, 1, 1, 0.07 },
    border   = { 0.20, 0.22, 0.27, 1 },
    borderHi = { 0.32, 0.35, 0.42, 1 },
    blue     = { 0.00, 0.36, 0.73, 1 },        -- guild blue
    blueSoft = { 0.00, 0.36, 0.73, 0.35 },
    yellow   = { 1.00, 0.835, 0.00, 1 },       -- guild yellow
    text     = { 0.92, 0.93, 0.95 },
    muted    = { 0.55, 0.58, 0.64 },
}
UI.C = C
UI.YELLOW_HEX = "ffd500"

local WHITE = "Interface\\Buttons\\WHITE8X8"

-- a solid rectangle
function UI.Tex(frame, layer, color, sub)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetTexture(WHITE)
    t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return t
end

-- a one pixel border around `frame`; returns the four edges (recolour with UI.BorderColor)
function UI.Border(frame, color, layer)
    local e = {}
    local function edge(p1, p2, horizontal)
        local t = UI.Tex(frame, layer or "BORDER", color or C.border, 7)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horizontal then t:SetHeight(1) else t:SetWidth(1) end
        e[#e + 1] = t
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
    frame.sjtBorder = e
    return e
end

function UI.BorderColor(frame, color)
    for _, t in ipairs(frame.sjtBorder or {}) do t:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
end

-- background + border on any frame
function UI.Panel(frame, color, border)
    if not frame.sjtBg then
        frame.sjtBg = UI.Tex(frame, "BACKGROUND", color or C.panel, -8)
        frame.sjtBg:SetAllPoints()
        UI.Border(frame, border or C.border)
    end
    return frame
end

-- ---------------------------------------------------------------------------
-- buttons
-- ---------------------------------------------------------------------------

local function paintButton(b)
    local c = b.sjtSelected and C.blue or (b.sjtPrimary and C.blue or C.button)
    local a = b:IsEnabled() and (c[4] or 1) or 0.45
    b.sjtFill:SetVertexColor(c[1], c[2], c[3], a)
    if b.sjtSelected then
        UI.BorderColor(b, C.yellow)
    else
        UI.BorderColor(b, b:IsEnabled() and C.borderHi or C.border)
    end
end

-- a flat button; kind "primary" is filled with the guild blue
function UI.Button(parent, text, w, h, kind, template)
    local b = CreateFrame("Button", nil, parent, template)
    b:SetSize(w or 100, h or 22)
    b.sjtFill = UI.Tex(b, "BACKGROUND", C.button)
    b.sjtFill:SetAllPoints()
    UI.Border(b, C.borderHi)
    local hl = UI.Tex(b, "HIGHLIGHT", C.hover)
    hl:SetAllPoints()
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    -- narrow buttons ("X", "-", "+", "Inv"): no side insets, or the text gets cut to ".."
    local function placeText(self)
        local narrow = (self:GetWidth() or 0) <= 40
        if narrow == self.sjtNarrow then return end
        self.sjtNarrow = narrow
        fs:ClearAllPoints()
        if narrow then
            fs:SetPoint("CENTER", 0, 0)
            fs:SetWidth(0)
        else
            fs:SetPoint("LEFT", 6, 0)
            fs:SetPoint("RIGHT", -6, 0)
        end
    end
    b:SetFontString(fs)
    b:SetNormalFontObject("GameFontHighlightSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetDisabledFontObject("GameFontDisableSmall")
    b:SetPushedTextOffset(0, -1)
    placeText(b)
    b:HookScript("OnSizeChanged", placeText)
    b.sjtPrimary = kind == "primary"
    if text then b:SetText(text) end
    -- "selected" look for tabs and chosen options; the old LockHighlight calls map onto it
    function b:SetSelected(on) self.sjtSelected = on and true or false paintButton(self) end
    function b:LockHighlight() self:SetSelected(true) end
    function b:UnlockHighlight() self:SetSelected(false) end
    b:HookScript("OnEnable", paintButton)
    b:HookScript("OnDisable", paintButton)
    paintButton(b)
    return b
end

-- ---------------------------------------------------------------------------
-- secure buttons outside our windows
-- A secure button inside a window makes the whole window protected, and the game then refuses to
-- hide it in combat (the window would not close). So secure buttons live on a layer of their own
-- over UIParent: each follows a plain placeholder in the window (place, size, scale, shown or
-- not) whenever we are out of combat, and the layer itself is hidden in combat by the game.
-- ---------------------------------------------------------------------------

local secureLayer = CreateFrame("Frame", "SaintJavelinToolsSecureLayer", UIParent)
secureLayer:SetAllPoints(UIParent)
RegisterStateDriver(secureLayer, "visibility", "[combat] hide; show")
UI.SecureLayer = secureLayer

local placed = {}          -- { button, placeholder }
local placeTicker

function UI.SyncSecure()
    if InCombatLockdown() then return end
    for _, p in ipairs(placed) do
        local b, ph = p[1], p[2]
        local left, bottom = ph:GetLeft(), ph:GetBottom()
        if ph:IsVisible() and left and bottom then
            local scale = ph:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local w, h = ph:GetSize()
            local top = ph:GetParent()
            while top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
            -- above everything in the window: panels inside it sit above the placeholder's own level
            -- and would cover the button (it showed dim, under the window's background)
            local strata = ph:GetFrameStrata()
            local lvl = math.min(9000, math.max(ph:GetFrameLevel(), top:GetFrameLevel()) + 200)
            if p.left ~= left or p.bottom ~= bottom or p.scale ~= scale or p.w ~= w or p.h ~= h
                or p.lvl ~= lvl or p.strata ~= strata or not b:IsShown() then
                p.strata = strata
                p.left, p.bottom, p.scale, p.w, p.h, p.lvl = left, bottom, scale, w, h, lvl
                b:SetScale(scale)
                b:SetSize(w, h)
                b:ClearAllPoints()
                -- in the button's own units, which equal the placeholder's once the scales match
                b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, bottom)
                b:SetFrameStrata(strata)
                b:SetFrameLevel(lvl)
                b:Show()
            end
        elseif b:IsShown() then
            b:Hide()
            p.left = nil
        end
    end
end

-- always on: a placeholder that had no place yet when it was shown (the window had just been
-- built) never says so again, and the window can be dragged or scrolled at any time. Ten
-- buttons at most, ten times a second: nothing to notice.
placeTicker = CreateFrame("Frame")
local tick = 0
placeTicker:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick < 0.1 then return end
    tick = 0
    UI.SyncSecure()
end)

-- a secure button made on the layer; place it with the returned placeholder, not the button
function UI.SecureButton(placeholderParent, text, w, h, kind)
    local b = UI.Button(secureLayer, text, w, h, kind, "SecureActionButtonTemplate")
    b:Hide()
    local ph = CreateFrame("Frame", nil, placeholderParent)
    ph:SetSize(w or 100, h or 22)
    ph.button = b
    placed[#placed + 1] = { b, ph }
    ph:HookScript("OnShow", UI.SyncSecure)
    ph:HookScript("OnHide", UI.SyncSecure)
    ph:HookScript("OnSizeChanged", UI.SyncSecure)
    return b, ph
end

local regen = CreateFrame("Frame")
regen:RegisterEvent("PLAYER_REGEN_ENABLED")
regen:SetScript("OnEvent", UI.SyncSecure)


-- a small square close button with an X
function UI.CloseButton(parent, onClick)
    local b = UI.Button(parent, "X", 22, 22)
    b:GetFontString():SetFontObject("GameFontNormal")
    b:SetNormalFontObject("GameFontNormal")
    b:SetHighlightFontObject("GameFontHighlight")
    b:SetScript("OnClick", onClick or function(self) self:GetParent():Hide() end)
    return b
end

-- ---------------------------------------------------------------------------
-- inputs
-- ---------------------------------------------------------------------------

function UI.Edit(parent, w, h)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w or 120, h or 22)
    e:SetAutoFocus(false)
    e:SetFontObject("ChatFontNormal")
    e:SetTextInsets(6, 6, 0, 0)
    e.sjtBg = UI.Tex(e, "BACKGROUND", C.field)
    e.sjtBg:SetAllPoints()
    UI.Border(e, C.border)
    e:HookScript("OnEditFocusGained", function(self) UI.BorderColor(self, C.blue) end)
    e:HookScript("OnEditFocusLost", function(self) UI.BorderColor(self, C.border) end)
    e:SetScript("OnEscapePressed", e.ClearFocus)
    return e
end

-- an input with grey hint text while empty (e.Instructions, like Blizzard's search box)
function UI.Search(parent, w, h, hint)
    local e = UI.Edit(parent, w, h)
    e:SetTextInsets(20, 6, 0, 0)
    local icon = e:CreateTexture(nil, "OVERLAY")
    icon:SetSize(12, 12)
    icon:SetPoint("LEFT", 5, 0)
    icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
    icon:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])
    local ins = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ins:SetPoint("LEFT", 20, 0)
    ins:SetPoint("RIGHT", -6, 0)
    ins:SetJustifyH("LEFT")
    ins:SetText(hint or "")
    e.Instructions = ins
    local function update(self) ins:SetShown(self:GetText() == "" and not self:HasFocus()) end
    e:HookScript("OnTextChanged", update)
    e:HookScript("OnEditFocusGained", update)
    e:HookScript("OnEditFocusLost", update)
    return e
end

-- a flat check box; label is optional text to its right
function UI.Check(parent, label, size)
    size = size or 16
    local c = CreateFrame("CheckButton", nil, parent)
    c:SetSize(size, size)
    local bg = UI.Tex(c, "BACKGROUND", C.field)
    bg:SetAllPoints()
    UI.Border(c, C.borderHi)
    local mark = UI.Tex(c, "ARTWORK", C.blue)
    mark:SetPoint("TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", -3, 3)
    c:SetCheckedTexture(mark)
    local hl = UI.Tex(c, "HIGHLIGHT", C.hover)
    hl:SetAllPoints()
    if label then
        c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        c.label:SetPoint("LEFT", c, "RIGHT", 6, 0)
        c.label:SetText(label)
    end
    return c
end

-- ---------------------------------------------------------------------------
-- windows
-- ---------------------------------------------------------------------------

local TITLE_H = 28

-- a movable window with a title bar; f.Inset is the area for content, f:SetTitle(text)
UI.windows = {}

function UI.Window(name, parent, w, h, opts)
    opts = opts or {}
    local f = CreateFrame("Frame", name, parent or UIParent)
    UI.windows[#UI.windows + 1] = f
    f:SetScale(UI.Scale())
    f:SetSize(w or 400, h or 300)
    f:SetFrameStrata(opts.strata or "HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)

    f.sjtBg = UI.Tex(f, "BACKGROUND", C.bg, -8)
    f.sjtBg:SetAllPoints()
    UI.Border(f, C.border)
    -- a thin line of the guild yellow along the top
    local accent = UI.Tex(f, "ARTWORK", C.yellow)
    accent:SetPoint("TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", -1, -1)
    accent:SetHeight(2)

    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -3)
    bar:SetPoint("TOPRIGHT", -1, -3)
    bar:SetHeight(TITLE_H)
    local barBg = UI.Tex(bar, "BACKGROUND", C.title)
    barBg:SetAllPoints()
    local line = UI.Tex(bar, "BORDER", C.border)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if f.OnMoved then f:OnMoved() end
    end)
    f.TitleBar = bar

    local x = 10
    if opts.icon then
        local icon = bar:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", 8, 0)
        icon:SetTexture(opts.icon)
        f.TitleIcon = icon
        x = 34
    end
    f.TitleText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.TitleText:SetPoint("LEFT", x, 0)
    f.TitleText:SetJustifyH("LEFT")
    function f:SetTitle(text) self.TitleText:SetText(text or "") end

    f.CloseButton = UI.CloseButton(bar, function() f:Hide() end)
    f.CloseButton:SetPoint("RIGHT", -4, 0)

    f.Inset = CreateFrame("Frame", nil, f)
    f.Inset:SetPoint("TOPLEFT", 8, -(TITLE_H + 3 + 8))
    f.Inset:SetPoint("BOTTOMRIGHT", -8, 8)

    if opts.title then f:SetTitle(opts.title) end
    if name and opts.escape ~= false then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

-- section heading: yellow text with a faint line after it
function UI.Heading(parent, text)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetTextColor(C.yellow[1], C.yellow[2], C.yellow[3])
    fs:SetText(text)
    return fs
end

-- ---------------------------------------------------------------------------
-- chat font: one font file with both Latin and Cyrillic letters.
-- The game's chat font draws Latin and Cyrillic with two different fonts, so Ukrainian and
-- English lines look different in size and shape; Fira Sans (SIL OFL) has both.
-- ---------------------------------------------------------------------------

UI.CHAT_FONT_FILE = "Interface\\AddOns\\SaintJavelinTools\\Fonts\\FiraSans-Regular.ttf"
local chatFont

function UI.ChatFont()
    if chatFont then return chatFont end
    chatFont = CreateFont("SaintJavelinToolsChatFont")
    local _, size = ChatFontNormal:GetFont()
    size = math.max(11, math.floor((tonumber(size) or 14) - 1 + 0.5))
    local ok = pcall(chatFont.SetFont, chatFont, UI.CHAT_FONT_FILE, size, "")
    if not ok or not chatFont:GetFont() then
        chatFont:SetFontObject(ChatFontNormal)      -- the file is missing until the game restarts
    end
    chatFont:SetShadowOffset(1, -1)
    chatFont:SetShadowColor(0, 0, 0, 0.9)
    chatFont:SetJustifyH("LEFT")
    return chatFont
end

-- ---------------------------------------------------------------------------
-- scale of all the addon's windows
-- ---------------------------------------------------------------------------

UI.SCALE_MIN, UI.SCALE_MAX, UI.SCALE_STEP = 0.7, 1.5, 0.05

function UI.Scale()
    local v = tonumber(ns.db and ns.db.scale) or 1
    return math.min(UI.SCALE_MAX, math.max(UI.SCALE_MIN, v))
end

-- set the scale of every window, keeping each window's top-left corner where it is on screen
function UI.SetScale(v)
    v = math.min(UI.SCALE_MAX, math.max(UI.SCALE_MIN, math.floor(v / UI.SCALE_STEP + 0.5) * UI.SCALE_STEP))
    ns.db.scale = v
    for _, f in ipairs(UI.windows) do
        if f:GetScale() ~= v then
            local left, top = f:GetLeft(), f:GetTop()
            local old = f:GetScale()
            f:SetScale(v)
            if left and top then
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / v, top * old / v)
            end
            if f.OnMoved then f:OnMoved() end
        end
    end
    ns.Fire("SCALE_CHANGED", v)
end

-- a flat slider: thin line, blue part up to the value, small light handle
function UI.Slider(parent, w, minV, maxV, step)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(w or 120, 14)
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step or 1)
    s:SetObeyStepOnDrag(true)
    s:EnableMouseWheel(true)
    s:SetHitRectInsets(0, 0, -4, -4)

    local track = UI.Tex(s, "BACKGROUND", { 0.32, 0.33, 0.37, 1 })
    track:SetHeight(2)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    local fill = UI.Tex(s, "ARTWORK", C.blue)
    fill:SetHeight(2)
    fill:SetPoint("LEFT")
    s.Fill = fill

    s:SetThumbTexture(WHITE)
    local thumb = s:GetThumbTexture()
    thumb:SetSize(5, 12)
    thumb:SetVertexColor(0.86, 0.87, 0.9, 1)
    s.Thumb = thumb

    local function paint(self)
        local lo, hi = self:GetMinMaxValues()
        local frac = (hi > lo) and (self:GetValue() - lo) / (hi - lo) or 0
        fill:SetWidth(math.max(1, frac * self:GetWidth()))
    end
    s:HookScript("OnValueChanged", paint)
    s:HookScript("OnSizeChanged", paint)
    s:HookScript("OnEnter", function() thumb:SetVertexColor(C.yellow[1], C.yellow[2], C.yellow[3], 1) end)
    s:HookScript("OnLeave", function() thumb:SetVertexColor(0.86, 0.87, 0.9, 1) end)
    s:SetScript("OnMouseWheel", function(self, delta)
        self:SetValue(self:GetValue() + delta * (step or 1))
        if self.OnCommit then self:OnCommit(self:GetValue()) end
    end)
    s:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" then self.dragging = true end
    end)
    s:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.default then
            self:SetValue(self.default)
        end
        self.dragging = nil
        if self.OnCommit then self:OnCommit(self:GetValue()) end
    end)
    paint(s)
    return s
end
