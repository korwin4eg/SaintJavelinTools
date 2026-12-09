local _, ns = ...

local WIDTH, HEIGHT = 1000, 600         -- default size
local MIN_W, MIN_H = 880, 520
local MAX_W, MAX_H = 1600, 1100
local TABS = {
    { key = "roster", label = "Склад гільдії", icon = "Interface\\Icons\\Spell_Holy_PrayerOfFortitude" },
    { key = "chat",   label = "Гільд-чат",     icon = "Interface\\Icons\\INV_Letter_02" },
    { key = "events", label = "Події",         icon = "Interface\\Icons\\INV_Misc_Note_06" },
    { key = "recipes", label = "Рецепти",       icon = "Interface\\Icons\\Trade_BlackSmithing" },
    { key = "settings", label = "Налаштування", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
}
local TAB_SIZE, TAB_GAP = 36, 10

ns.pages = {}       -- [index] = { build = fn(page), onShow = fn(page) }
function ns.RegisterPage(index, def) ns.pages[index] = def end

local function savePosition(f)
    local point, _, relPoint, x, y = f:GetPoint(1)
    ns.db.pos = { point, relPoint, x, y }
end

local function restorePosition(f)
    f:ClearAllPoints()
    local p = ns.db.pos
    if p and p[1] then
        f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        f:SetPoint("CENTER")
    end
end

local function createShell()
    -- our own flat window (Style.lua): title bar with the emblem, refresh and close buttons
    local f = ns.UI.Window("SaintJavelinToolsFrame", UIParent, WIDTH, HEIGHT,
        { icon = ns.Emblem.PATH, title = ns.TITLE, escape = false })
    return f
end

-- vertical icon tabs on the right edge of the window
local UIC = function() return ns.UI.C end

local function paintTab(tab, selected)
    local C = UIC()
    local c = selected and C.blue or C.title
    tab.bg:SetVertexColor(c[1], c[2], c[3], 1)
    ns.UI.BorderColor(tab, selected and C.yellow or C.border)
    tab.icon:SetDesaturated(not selected)
    tab.icon:SetAlpha(selected and 1 or 0.8)
end

local function tabOnEnter(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.label)
    GameTooltip:Show()
end

local function createTabs(f)
    f.Tabs = {}
    for i, def in ipairs(TABS) do
        local tab = CreateFrame("CheckButton", "SaintJavelinToolsFrameTab" .. i, f)
        tab:SetID(i)
        tab:SetSize(TAB_SIZE + 6, TAB_SIZE + 6)
        if i == 1 then
            tab:SetPoint("TOPLEFT", f, "TOPRIGHT", -1, -40)
        else
            tab:SetPoint("TOPLEFT", f.Tabs[i - 1], "BOTTOMLEFT", 0, -TAB_GAP)
        end
        tab.label = def.label

        tab.bg = ns.UI.Tex(tab, "BACKGROUND", ns.UI.C.title)
        tab.bg:SetAllPoints()
        ns.UI.Border(tab, ns.UI.C.border)

        local icon = tab:CreateTexture(nil, "ARTWORK")
        icon:SetSize(TAB_SIZE - 6, TAB_SIZE - 6)
        icon:SetPoint("CENTER", 0, 0)
        icon:SetTexture(def.icon)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        tab.icon = icon

        local hl = ns.UI.Tex(tab, "HIGHLIGHT", ns.UI.C.hover)
        hl:SetAllPoints()
        paintTab(tab, false)

        -- unread counter in the corner
        local badge = CreateFrame("Frame", nil, tab)
        badge:SetSize(18, 14)
        badge:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 4, -4)
        badge:SetFrameLevel(tab:GetFrameLevel() + 2)
        local bbg = badge:CreateTexture(nil, "BACKGROUND")
        bbg:SetAllPoints()
        bbg:SetColorTexture(0.75, 0.1, 0.1, 0.95)
        badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        badge.text:SetPoint("CENTER", 0, 0)
        badge:Hide()
        tab.badge = badge

        tab:SetScript("OnEnter", tabOnEnter)
        tab:SetScript("OnLeave", GameTooltip_Hide)
        tab:SetScript("OnClick", function(self)
            PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
            ns.SelectTab(self:GetID())
        end)
        f.Tabs[i] = tab
    end
end

-- unread counter on a tab icon
function ns.SetTabBadge(index, count)
    local f = ns.frame
    if not f or not f.Tabs or not f.Tabs[index] then return end
    local badge = f.Tabs[index].badge
    if count and count > 0 then
        badge.text:SetText(count > 99 and "99+" or count)
        badge:SetWidth(math.max(16, badge.text:GetStringWidth() + 6))
        badge:Show()
    else
        badge:Hide()
    end
end

function ns.SelectTab(index)
    local f = ns.CreateMainFrame()
    if not ns.pages[index] then index = 1 end
    ns.db.tab = index
    for i, tab in ipairs(f.Tabs) do
        tab:SetChecked(i == index)
        paintTab(tab, i == index)
    end
    -- show the page name in the window title
    local label = TABS[index] and TABS[index].label
    local title = label and (ns.TITLE .. "   |cff8c8c8c/|r   |cffffffff" .. label .. "|r") or ns.TITLE
    if f.SetTitle then f:SetTitle(title) elseif f.TitleText then f.TitleText:SetText(title) end
    for i, page in pairs(f.pages) do
        page:SetShown(i == index)
    end
end

function ns.CreateMainFrame()
    if ns.frame then return ns.frame end
    local f = createShell()
    ns.frame = f
    local size = ns.db.size
    f:SetSize(size and size[1] or WIDTH, size and size[2] or HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    if f.SetDontSavePosition then f:SetDontSavePosition(true) end
    f.OnMoved = savePosition           -- the title bar moves the window
    restorePosition(f)

    -- drag the bottom-right corner to resize
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif f.SetMinResize then
        f:SetMinResize(MIN_W, MIN_H)
        f:SetMaxResize(MAX_W, MAX_H)
    end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(f:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        -- pin the top-left corner first, otherwise the window jumps when sizing starts
        local left, top = f:GetLeft(), f:GetTop()
        if left and top then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        ns.db.size = { math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) }
        savePosition(f)
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Тягни, щоб змінити розмір", 1, 1, 1)
        GameTooltip:AddLine("ПКМ — стандартний розмір", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", GameTooltip_Hide)
    grip:RegisterForClicks("RightButtonUp")
    grip:SetScript("OnClick", function()
        f:SetSize(WIDTH, HEIGHT)
        ns.db.size = nil
    end)
    f.grip = grip

    f:Hide()
    tinsert(UISpecialFrames, f:GetName())   -- closes on Escape

    -- content area
    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 0, 0)
    content:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", 0, 0)
    f.content = content

    createTabs(f)

    -- refresh: fetch everything again without /reload (title bar, next to close)
    local refresh = ns.UI.Button(f.TitleBar, "Оновити", 86, 20)
    refresh:SetPoint("RIGHT", f.CloseButton, "LEFT", -6, 0)
    refresh:SetScript("OnClick", function() ns.RefreshAll() end)
    refresh:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Оновити дані без /reload")
        GameTooltip:AddLine("Склад гільдії, події й записи, спеки, рецепти (і з FojjiCore).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    refresh:SetScript("OnLeave", GameTooltip_Hide)
    f.refresh = refresh

    f.pages = {}
    for i in ipairs(TABS) do
        local page = CreateFrame("Frame", nil, content)
        page:SetAllPoints()
        page:Hide()
        f.pages[i] = page
        local def = ns.pages[i]
        if def then
            if def.build then def.build(page) end
            if def.onShow then page:SetScript("OnShow", def.onShow) end
            if def.onHide then page:SetScript("OnHide", def.onHide) end
        end
    end

    f:SetScript("OnShow", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_OPEN or 839)
    end)
    f:SetScript("OnHide", function()
        PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_CLOSE or 840)
    end)
    return f
end

function ns.Show(index)
    local f = ns.CreateMainFrame()
    f:Show()
    ns.SelectTab(index or ns.db.tab or 1)
end

function ns.Toggle()
    local f = ns.CreateMainFrame()
    if f:IsShown() then f:Hide() else ns.Show() end
end
