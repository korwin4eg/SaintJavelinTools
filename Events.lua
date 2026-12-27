local _, ns = ...

local D = ns.EventsData
local Cal = ns.EventsCalendar

local UI = {}
ns.EventsUI = UI

local page
local sel = { day = nil, id = nil }
local my = { role = nil, spec = nil, forEvent = nil }

local LEFT_W = 292
local ROLE_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"
local ROLE_COORDS = {
    T = { 0, 19 / 64, 22 / 64, 41 / 64 },
    H = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
    D = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
}
local CLASS_TEX = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------

local function hex(c)
    return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

local function statusText(key, text)
    local s = D.STATUS[key]
    if not s then return text or "" end
    return "|cff" .. hex(s.color) .. (text or s.label) .. "|r"
end

local function setRoleIcon(tex, role)
    tex:SetTexture(ROLE_TEX)
    tex:SetTexCoord(unpack(ROLE_COORDS[role] or ROLE_COORDS.D))
end

local function setClassIcon(tex, classFile)
    local c = CLASS_ICON_TCOORDS and classFile and CLASS_ICON_TCOORDS[classFile]
    if c then
        tex:SetTexture(CLASS_TEX)
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
        tex:Show()
    else
        tex:Hide()
    end
end

local function fmtWhen(t)
    local d = date("*t", t)
    return ("%s, %s о %s"):format(Cal.WEEKDAYS_SHORT[d.wday], date("%d.%m.%Y", t), date("%H:%M", t))
end

local function counted(ev)
    local n = 0
    for _, s in pairs(ev.signups) do
        if s.status == "Y" or s.status == "L" then n = n + 1 end
    end
    return n
end

local function menuAvailable() return MenuUtil and MenuUtil.CreateContextMenu end

-- ---------------------------------------------------------------------------
-- left: calendar + list
-- ---------------------------------------------------------------------------

local function eventRowOnClick(row)
    sel.id = row.ev.id
    UI.RefreshList()
    UI.RefreshDetails()
end

local function initEventRow(row, ev)
    if not row.built then
        row.built = true
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
        row.bg:SetColorTexture(1, 1, 1, 0.04)
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(0.3, 0.65, 1, 0.3)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.1)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(28, 28)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
        row.title:SetPoint("RIGHT", -70, 0)
        row.title:SetJustifyH("LEFT")
        row.title:SetWordWrap(false)
        row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 1)
        row.sub:SetJustifyH("LEFT")
        row.mine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.mine:SetPoint("TOPRIGHT", -5, -4)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.count:SetPoint("BOTTOMRIGHT", -5, 4)
        row:SetScript("OnClick", eventRowOnClick)
    end
    row.ev = ev
    local kind = D.KIND[ev.kind] or D.KIND.O
    row.icon:SetTexture(kind.icon)
    row.title:SetText(ev.title)
    row.sub:SetText(fmtWhen(ev.start))
    local past = ev.start < ns.Now()
    row.icon:SetDesaturated(past)
    row.title:SetTextColor(past and 0.6 or 1, past and 0.6 or 0.82, past and 0.6 or 0)
    local s = ev.signups[ns.Me() or ""]
    row.mine:SetText(s and statusText(s.status) or "")
    row.count:SetText(("%d записано"):format(counted(ev)))
    row.sel:SetShown(ev.id == sel.id)
end

local function buildLeft(p)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(LEFT_W)

    local cal = Cal.Create(left, function(key)
        sel.day = key
        -- picking a day with exactly one event opens it
        if key then
            local found
            for _, ev in ipairs(D.List()) do
                if Cal.DayKey(ev.start) == key then
                    if found then found = false break end
                    found = ev
                end
            end
            if found then sel.id = found.id end
        end
        UI.RefreshList()
        UI.RefreshDetails()
    end)
    cal:SetPoint("TOPLEFT", 2, -2)
    page.cal = cal

    local newBtn = ns.UI.Button(left)
    newBtn:SetSize(140, 22)
    newBtn:SetPoint("TOPLEFT", cal, "BOTTOMLEFT", 0, -8)
    newBtn:SetText("+ Нова подія")
    newBtn:SetScript("OnClick", function() UI.OpenDialog(nil) end)
    page.newBtn = newBtn

    local listTitle = left:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    listTitle:SetPoint("TOPLEFT", cal, "BOTTOMLEFT", 2, -40)
    page.listTitle = listTitle

    local all = CreateFrame("Button", nil, left)
    all:SetSize(80, 16)
    all:SetPoint("TOPRIGHT", cal, "BOTTOMRIGHT", 0, -38)
    all.text = all:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    all.text:SetAllPoints()
    all.text:SetJustifyH("RIGHT")
    all.text:SetText("|cff4da6ffусі події|r")
    all:SetScript("OnClick", function()
        sel.day = nil
        cal:Select(nil)
        UI.RefreshList()
    end)
    page.allBtn = all

    local box = CreateFrame("Frame", nil, left, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", listTitle, "BOTTOMLEFT", -2, -6)
    box:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -14, 0)
    local bar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(38)
    view:SetPadding(0, 0, 0, 0, 2)
    view:SetElementInitializer("Button", initEventRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    page.list = box

    local empty = left:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOP", box, "TOP", 0, -30)
    empty:SetWidth(LEFT_W - 30)
    page.listEmpty = empty
    return left
end

function UI.RefreshList()
    if not page then return end
    local list = {}
    local now = ns.Now()
    for _, ev in ipairs(D.List()) do
        if sel.day then
            if Cal.DayKey(ev.start) == sel.day then list[#list + 1] = ev end
        elseif ev.start >= now - 6 * 3600 then
            list[#list + 1] = ev
        end
    end
    if sel.day then
        local y, m, d = sel.day:match("^(%d+)-(%d+)-(%d+)$")
        page.listTitle:SetText(("Події на %s.%s.%s"):format(d, m, y))
        page.allBtn:Show()
    else
        page.listTitle:SetText("Найближчі події")
        page.allBtn:Hide()
    end
    page.listEmpty:SetText(#list == 0 and (sel.day and "Цього дня подій нема." or "Подій поки нема.") or "")
    page.list:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
end

-- ---------------------------------------------------------------------------
-- right: one event
-- ---------------------------------------------------------------------------

local function signupSort(a, b)
    if a.className ~= b.className then return a.className < b.className end
    if a.specName ~= b.specName then return a.specName < b.specName end
    local sa, sb = D.STATUS[a.s.status].order, D.STATUS[b.s.status].order
    if sa ~= sb then return sa < sb end
    return a.name < b.name
end

local function signupMenu(row)
    local e = row.entry
    if not e or not menuAvailable() then return end
    local ev = D.Get(sel.id)
    if not ev then return end
    local officer = D.IAmOfficer()
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(ns.ColorName(ns.Short(e.name), e.classFile))
        if not ns.SameChar(e.name, ns.Me()) then
            root:CreateButton("Шепнути", function() ns.Whisper(e.name) end)
            local state = UI.InviteState(e.name)
            local inv = root:CreateButton("Запросити в групу", function() UI.InviteSignup(e.name) end)
            if state ~= "ok" and inv.SetEnabled then inv:SetEnabled(false) end
        end
        if officer then
            local st = root:CreateButton("Статус")
            for _, s in ipairs(D.STATUSES) do
                st:CreateRadio(statusText(s.key), function() return e.s.status == s.key end, function()
                    D.SetSignup(ev.id, e.name, e.s.role, e.s.class, e.s.spec, s.key)
                end)
            end
            local rl = root:CreateButton("Роль")
            for _, r in ipairs(D.ROLES) do
                if D.RoleAllowed(e.s.class, r.key) then
                    rl:CreateRadio(r.one, function() return e.s.role == r.key end, function()
                        D.SetSignup(ev.id, e.name, r.key, e.s.class, e.s.spec, e.s.status)
                    end)
                end
            end
        end
    end)
end

local function signupOnEnter(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR_RIGHT", 16, -8)
    GameTooltip:AddLine(ns.ColorName(ns.Short(e.name), e.classFile))
    GameTooltip:AddLine(("%s%s"):format(e.className, e.specName ~= "" and (" — " .. e.specName) or ""), 1, 1, 1)
    GameTooltip:AddLine("Роль: " .. (D.ROLE[e.s.role] and D.ROLE[e.s.role].one or "?"), 1, 1, 1)
    GameTooltip:AddLine("Статус: " .. statusText(e.s.status))
    GameTooltip:AddLine("Записався: " .. date("%d.%m %H:%M", e.s.ts), 0.6, 0.6, 0.6)
    if D.IAmOfficer() then GameTooltip:AddLine("ПКМ — змінити статус або роль", 0.5, 0.5, 0.5) end
    GameTooltip:Show()
end

local function initSignupRow(row, e)
    if not row.built then
        row.built = true
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.1)
        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetSize(3, 16)
        row.bar:SetPoint("LEFT", 0, 0)
        row.spec = row:CreateTexture(nil, "ARTWORK")
        row.spec:SetSize(14, 14)
        row.spec:SetPoint("LEFT", 6, 0)
        row.spec:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.inv = ns.UI.Button(row, "Inv", 30, 15)
        row.inv:SetPoint("RIGHT", 0, 0)
        row.inv:SetMotionScriptsWhileDisabled(true)
        row.inv:SetScript("OnClick", function(self)
            if row.entry then UI.InviteSignup(row.entry.name) end
        end)
        row.inv:SetScript("OnEnter", function(self)
            local e = row.entry
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Запросити в групу: " .. ns.ColorName(ns.Short(e.name), e.classFile))
            local state = UI.InviteState(e.name)
            if state == "group" then GameTooltip:AddLine("Уже в твоїй групі", 0.6, 0.6, 0.6)
            elseif state == "offline" then GameTooltip:AddLine("Не в мережі", 1, 0.3, 0.3)
            else GameTooltip:AddLine("Повна група стане рейдом, якщо ти лідер", 0.6, 0.6, 0.6, true) end
            GameTooltip:Show()
        end)
        row.inv:SetScript("OnLeave", GameTooltip_Hide)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.spec, "RIGHT", 4, 0)
        row.name:SetPoint("RIGHT", row.inv, "LEFT", -4, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row:RegisterForClicks("RightButtonUp")
        row:SetScript("OnClick", signupMenu)
        row:SetScript("OnEnter", signupOnEnter)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.entry = e
    local c = D.STATUS[e.s.status].color
    row.bar:SetColorTexture(c[1], c[2], c[3], 1)
    -- spec icon; a question mark when the spec is not known
    row.spec:SetTexture(e.specIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local name = ns.ColorName(ns.Short(e.name), e.classFile)
    if e.s.status ~= "Y" then name = name .. " " .. statusText(e.s.status, "(" .. D.STATUS[e.s.status].label .. ")") end
    row.name:SetText(name)
    local mine = ns.SameChar(e.name, ns.Me())
    row.inv:SetShown(not mine)
    row.inv:SetEnabled(not mine and UI.InviteState(e.name) == "ok")
end

local function roleButton(parent, role, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(26, 26)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    setRoleIcon(b.icon, role)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)
    b.ring = b:CreateTexture(nil, "OVERLAY")
    b.ring:SetPoint("TOPLEFT", -3, 3)
    b.ring:SetPoint("BOTTOMRIGHT", 3, -3)
    b.ring:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.ring:SetBlendMode("ADD")
    b.role = role
    b:SetScript("OnClick", onClick)
    b:SetMotionScriptsWhileDisabled(true)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Роль: " .. D.ROLE[role].one)
        if not self:IsEnabled() then
            GameTooltip:AddLine("Твій клас не має такої ролі", 1, 0.4, 0.4)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function mySignupChanged(newStatus)
    local ev = D.Get(sel.id)
    local me = ns.Me()
    if not ev or not me then return end
    local cur = ev.signups[me]
    local status = newStatus or (cur and cur.status)
    if not status then UI.RefreshDetails() return end   -- not signed yet: just remember the choice
    local classID = D.MyClass()
    D.SetSignup(ev.id, me, my.role or "D", classID, my.spec or 0, status)
end

local function openSpecMenu(btn)
    if not menuAvailable() then return end
    local classID = D.MyClass()
    local specs = D.SpecsOfClass(classID)
    MenuUtil.CreateContextMenu(btn, function(_, root)
        root:CreateTitle("Спеціалізація")
        for _, sp in ipairs(specs) do
            root:CreateRadio(("|T%s:14:14|t %s"):format(sp.icon or "", sp.name), function() return my.spec == sp.id end, function()
                my.spec = sp.id
                if sp.role then my.role = sp.role end
                mySignupChanged(nil)
                UI.RefreshDetails()
            end)
        end
    end)
end

function UI.MakeSpecButton(parent, i)
    local sb = CreateFrame("Button", nil, parent)
    sb:SetSize(26, 26)
    sb:SetPoint("LEFT", (i - 1) * 32, 0)
    sb.icon = sb:CreateTexture(nil, "ARTWORK")
    sb.icon:SetAllPoints()
    sb.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local hl = sb:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.2)
    sb.ring = sb:CreateTexture(nil, "OVERLAY")
    sb.ring:SetPoint("TOPLEFT", -3, 3)
    sb.ring:SetPoint("BOTTOMRIGHT", 3, -3)
    sb.ring:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    sb.ring:SetBlendMode("ADD")
    sb:SetScript("OnClick", function(self)
        my.spec = self.spec.id
        local me = ns.Me()
        if me then
            ns.db.mySpec = ns.db.mySpec or {}
            ns.db.mySpec[me] = self.spec.id
        end
        if self.spec.role then my.role = self.spec.role end
        mySignupChanged(nil)
        UI.RefreshDetails()
    end)
    sb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.spec.name)
        if self.spec.role and D.ROLE[self.spec.role] then
            GameTooltip:AddLine("Роль: " .. D.ROLE[self.spec.role].one, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    sb:SetScript("OnLeave", GameTooltip_Hide)
    return sb
end

local function buildColumn(parent, role)
    local col = CreateFrame("Frame", nil, parent)
    local bg = col:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.25)
    local icon = col:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 4, -3)
    setRoleIcon(icon, role)
    col.header = col:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    col.header:SetPoint("LEFT", icon, "RIGHT", 4, 0)

    local box = CreateFrame("Frame", nil, col, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 2, -24)
    box:SetPoint("BOTTOMRIGHT", -10, 2)
    local bar = CreateFrame("EventFrame", nil, col, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 1, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 1, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(18)
    view:SetElementInitializer("Button", initSignupRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    col.box = box
    return col
end

local function buildRight(p)
    local r = CreateFrame("Frame", nil, p)
    r:SetPoint("TOPLEFT", LEFT_W + 12, 0)
    r:SetPoint("BOTTOMRIGHT")
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.2)
    page.right = r

    r.empty = r:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    r.empty:SetPoint("CENTER")
    r.empty:SetWidth(360)
    r.empty:SetText("Обери подію в календарі або в списку ліворуч.")

    local b = CreateFrame("Frame", nil, r)
    b:SetAllPoints()
    r.body = b

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(42, 42)
    b.icon:SetPoint("TOPLEFT", 8, -8)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -1)
    b.title:SetPoint("RIGHT", -150, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    b.when = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.when:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3)
    b.creator = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.creator:SetPoint("TOPLEFT", b.when, "BOTTOMLEFT", 0, -2)
    b.desc = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.desc:SetPoint("TOPLEFT", b.icon, "BOTTOMLEFT", 0, -8)
    b.desc:SetPoint("RIGHT", -118, 0)            -- clear of the officer buttons on the right
    b.desc:SetJustifyH("LEFT")
    b.desc:SetJustifyV("TOP")
    b.desc:SetHeight(28)
    if b.desc.SetMaxLines then b.desc:SetMaxLines(2) end
    -- a long description: the whole text in a tooltip
    b.descHover = CreateFrame("Frame", nil, b)
    b.descHover:SetAllPoints(b.desc)
    b.descHover:EnableMouse(true)
    b.descHover:SetScript("OnEnter", function(self)
        local ev = D.Get(sel.id)
        if not (ev and ev.desc and ev.desc ~= "") then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT", 16, -8)
        GameTooltip:AddLine("Опис")
        GameTooltip:AddLine(ev.desc, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b.descHover:SetScript("OnLeave", GameTooltip_Hide)

    b.edit = ns.UI.Button(b)
    b.edit:SetSize(100, 22)
    b.edit:SetPoint("TOPRIGHT", -8, -8)
    b.edit:SetText("Редагувати")
    b.edit:SetScript("OnClick", function() UI.OpenDialog(D.Get(sel.id)) end)
    b.del = ns.UI.Button(b)
    b.del:SetSize(100, 22)
    b.del:SetPoint("TOPRIGHT", b.edit, "BOTTOMRIGHT", 0, -4)
    b.del:SetText("Видалити")
    b.del:SetScript("OnClick", function()
        local ev = D.Get(sel.id)
        if ev then StaticPopup_Show("SAINTJAVELINTOOLS_DELETE_EVENT", ev.title, nil, ev.id) end
    end)
    b.announce = ns.UI.Button(b)
    b.announce:SetSize(100, 22)
    b.announce:SetPoint("TOPRIGHT", b.del, "BOTTOMRIGHT", 0, -4)
    b.announce:SetText("Оголошення")
    b.announce:SetMotionScriptsWhileDisabled(true)
    b.announce:SetScript("OnClick", function(self)
        local ev = D.Get(sel.id)
        if ev then UI.Announce(ev) end
        UI.RefreshDetails()
    end)
    b.announce:SetScript("OnEnter", function(self)
        local ev = D.Get(sel.id)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Оголосити подію в гільд-чаті")
        if ev then GameTooltip:AddLine(UI.AnnounceText(ev), 1, 1, 1, true) end
        if not self:IsEnabled() then
            GameTooltip:AddLine(ev and ev.start < ns.Now() and "Подія вже минула" or "Щойно оголошено, зачекай трохи", 1, 0.3, 0.3)
        end
        GameTooltip:Show()
    end)
    b.announce:SetScript("OnLeave", GameTooltip_Hide)

    local sep = b:CreateTexture(nil, "ARTWORK")
    sep:SetColorTexture(1, 0.82, 0, 0.25)
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", 8, -98)
    sep:SetPoint("TOPRIGHT", -8, -98)

    -- my signup: role, spec, status
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 10, -112)
    label:SetText("Мій запис:")
    b.roles = {}
    local prev = label
    for i, role in ipairs(D.ROLES) do
        local rb = roleButton(b, role.key, function(self)
            my.role = self.role
            mySignupChanged(nil)
            UI.RefreshDetails()
        end)
        rb:SetPoint("LEFT", prev, "RIGHT", i == 1 and 10 or 6, 0)
        b.roles[role.key] = rb
        prev = rb
    end
    -- spec icons of my class right after the roles (a drop-down only if the game gives none)
    local divider = b:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, 0.2)
    divider:SetSize(1, 22)
    divider:SetPoint("LEFT", prev, "RIGHT", 9, 0)
    b.specBar = CreateFrame("Frame", nil, b)
    b.specBar:SetSize(1, 26)
    b.specBar:SetPoint("LEFT", prev, "RIGHT", 18, 0)
    b.specBtns = {}
    b.spec = ns.UI.Button(b.specBar)
    b.spec:SetSize(150, 22)
    b.spec:SetPoint("LEFT")
    b.spec:SetScript("OnClick", openSpecMenu)
    b.myState = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.myState:SetPoint("LEFT", b.specBar, "RIGHT", 10, 0)
    b.myState:SetPoint("RIGHT", -8, 0)
    b.myState:SetJustifyH("LEFT")

    b.statuses = {}
    local sw = 82
    for i, s in ipairs(D.STATUSES) do
        local btn = ns.UI.Button(b)
        btn:SetSize(sw, 22)
        btn:SetPoint("TOPLEFT", 8 + (i - 1) * (sw + 4), -142)
        btn:SetText(statusText(s.key))
        btn.key = s.key
        btn:SetScript("OnClick", function(self) mySignupChanged(self.key) end)
        b.statuses[s.key] = btn
    end

    -- who is coming
    -- going / late, by role
    b.cols = {}
    for _, role in ipairs(D.ROLES) do b.cols[role.key] = buildColumn(b, role.key) end

    -- maybe / bench / can't: one line each at the bottom
    local o = CreateFrame("Frame", nil, b)
    o:SetPoint("BOTTOMLEFT", 8, 8)
    o:SetPoint("BOTTOMRIGHT", -8, 8)
    o:SetHeight(1)
    o.bg = o:CreateTexture(nil, "BACKGROUND")
    o.bg:SetPoint("TOPLEFT", -2, 3)
    o.bg:SetPoint("BOTTOMRIGHT", 2, -3)
    o.bg:SetColorTexture(0, 0, 0, 0.25)
    o.labels, o.chips = {}, {}
    b.others = o

    b:SetScript("OnSizeChanged", function() UI.Layout() end)
end

local OTHER_STATUSES = { "T", "B", "N" }
local OTHER_INDENT = 130
local ROLE_INLINE = {
    T = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:13:13:0:0:64:64:0:19:22:41|t",
    H = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:13:13:0:0:64:64:20:39:1:20|t",
    D = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:13:13:0:0:64:64:20:39:22:41|t",
}

local function makeChip(o)
    local c = CreateFrame("Button", nil, o)
    c:SetHeight(16)
    c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.text:SetPoint("LEFT", 2, 0)
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    c:RegisterForClicks("RightButtonUp")
    c:SetScript("OnClick", signupMenu)
    c:SetScript("OnEnter", signupOnEnter)
    c:SetScript("OnLeave", GameTooltip_Hide)
    return c
end

function UI.LayoutOthers()
    local b = page.right.body
    local o = b.others
    local lists = b.otherLists or {}
    local W = o:GetWidth()
    if not W or W < 100 then return end
    local LINE = 17
    local y, used = 0, 0
    for gi, key in ipairs(OTHER_STATUSES) do
        local list = lists[key] or {}
        local lab = o.labels[gi]
        if not lab then
            lab = o:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            lab:SetJustifyH("LEFT")
            o.labels[gi] = lab
        end
        if #list == 0 then
            lab:Hide()
        else
            lab:Show()
            lab:ClearAllPoints()
            lab:SetPoint("TOPLEFT", 2, -y - 2)
            lab:SetText(statusText(key, ("%s (%d):"):format(D.STATUS[key].label, #list)))
            local x = OTHER_INDENT
            for _, e in ipairs(list) do
                used = used + 1
                local c = o.chips[used] or makeChip(o)
                o.chips[used] = c
                c.entry = e
                local spec = e.specIcon and ("|T" .. e.specIcon .. ":13:13:0:0:64:64:5:59:5:59|t ") or ""
                c.text:SetText((ROLE_INLINE[D.FitRole(e.s.class, e.s.role)] or "") .. " " .. spec .. ns.ColorName(ns.Short(e.name), e.classFile))
                local cw = c.text:GetStringWidth() + 6
                c:SetWidth(cw)
                if x + cw > W and x > OTHER_INDENT then
                    x = OTHER_INDENT
                    y = y + LINE
                end
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", x, -y)
                c:Show()
                x = x + cw + 10
            end
            y = y + LINE
        end
    end
    for i = used + 1, #o.chips do o.chips[i]:Hide() end
    o:SetHeight(math.max(y, 1))
    o.bg:SetShown(y > 0)
    return y
end

-- place status buttons and columns for the current width
function UI.Layout()
    if not page then return end
    local b = page.right.body
    local w = b:GetWidth()
    if not w or w < 200 then return end
    local sw = math.floor((w - 16 - 4 * 4) / 5)
    for i, s in ipairs(D.STATUSES) do
        local btn = b.statuses[s.key]
        btn:SetWidth(sw)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", 8 + (i - 1) * (sw + 4), -142)
    end
    local othersH = UI.LayoutOthers() or 0
    local bottom = othersH > 0 and (othersH + 18) or 8
    local colW = math.floor((w - 16 - 12) / 3)
    for i, role in ipairs(D.ROLES) do
        local col = b.cols[role.key]
        local x = 8 + (i - 1) * (colW + 6)
        col:ClearAllPoints()
        col:SetPoint("TOPLEFT", x, -176)
        col:SetPoint("BOTTOMLEFT", x, bottom)
        col:SetWidth(colW)
    end
end

function UI.RefreshDetails()
    if not page then return end
    local r = page.right
    local ev = sel.id and D.Get(sel.id)
    if not ev then
        sel.id = nil
        r.body:Hide()
        r.empty:Show()
        return
    end
    r.empty:Hide()
    r.body:Show()
    local b = r.body
    local kind = D.KIND[ev.kind] or D.KIND.O
    local officer = D.ICanManageEvents()
    local me = ns.Me()

    b.icon:SetTexture(kind.icon)
    b.title:SetText(ev.title)
    b.when:SetText(fmtWhen(ev.start) .. "  |cff" .. hex(kind.color) .. kind.label .. "|r")
    local creator = ev.creator and ev.creator ~= "" and ns.Short(ev.creator) or "?"
    b.creator:SetText("Створив: " .. creator)
    b.desc:SetText(ev.desc or "")
    b.desc:SetPoint("RIGHT", officer and -118 or -8, 0)
    b.edit:SetShown(officer)
    b.del:SetShown(officer)
    b.announce:SetShown(officer)
    b.announce:SetEnabled(ev.start >= ns.Now() and not UI.AnnouncedRecently(ev))

    -- my choices: from my signup, or from my current spec
    local mine = me and ev.signups[me]
    if my.forEvent ~= ev.id then
        my.forEvent = ev.id
        -- my main spec from the guild list comes first, then the spec I'm in now
        local mainSpec = me and D.GetMemberSpecs(me)
        local main = mainSpec and D.SpecInfo(mainSpec)
        local cur = D.MyCurrentSpec()
        local pick = main or cur
        my.spec = (mine and mine.spec ~= 0 and mine.spec) or (pick and pick.id) or nil
        my.role = (mine and mine.role) or (pick and pick.role) or (cur and cur.role) or "D"
    end
    local myClass = select(3, UnitClass("player"))
    my.role = D.FitRole(myClass, my.role)
    for key, rb in pairs(b.roles) do
        local allowed = D.RoleAllowed(myClass, key)
        rb:SetEnabled(allowed)
        rb:SetAlpha(allowed and 1 or 0.3)
        rb.ring:SetShown(my.role == key)
        rb.icon:SetDesaturated(my.role ~= key)
    end
    local specs = D.MySpecs()
    if #specs > 0 then
        b.spec:Hide()
        for i, sp in ipairs(specs) do
            local sb = b.specBtns[i] or UI.MakeSpecButton(b.specBar, i)
            b.specBtns[i] = sb
            sb.spec = sp
            sb.icon:SetTexture(sp.icon)
            sb.ring:SetShown(my.spec == sp.id)
            sb.icon:SetDesaturated(my.spec ~= sp.id)
            sb:Show()
        end
        for i = #specs + 1, #b.specBtns do b.specBtns[i]:Hide() end
        b.specBar:SetWidth(#specs * 32)
    else
        local spec = D.SpecInfo(my.spec)
        b.spec:SetText(spec and ("|T%s:14:14|t %s"):format(spec.icon or "", spec.name) or "Спеціалізація…")
        b.spec:Show()
        b.specBar:SetWidth(150)
    end

    local started = ev.start <= ns.Now()
    for key, btn in pairs(b.statuses) do
        btn:SetEnabled(not started)
        if btn.LockHighlight then
            if mine and mine.status == key then btn:LockHighlight() else btn:UnlockHighlight() end
        end
    end
    if started then
        b.myState:SetText("|cff8c8c8cПодія вже почалася|r")
    elseif mine then
        b.myState:SetText("Зараз: " .. statusText(mine.status))
    else
        b.myState:SetText("|cff8c8c8cОбери статус, щоб записатися|r")
    end

    -- going / late in role columns; maybe, bench and can't each on its own line below
    local byRole = { T = {}, H = {}, D = {} }
    local others = { T = {}, B = {}, N = {} }
    for name, s in pairs(ev.signups) do
        local className, classFile = D.ClassInfo(s.class)
        local sp = D.SpecInfo(s.spec)
        local e = { name = name, s = s, className = className or "", classFile = classFile,
            specName = sp and sp.name or "", specIcon = sp and sp.icon }
        if others[s.status] then
            table.insert(others[s.status], e)
        else
            local role = s.role ~= "X" and D.FitRole(s.class, s.role) or s.role
            if byRole[role] then table.insert(byRole[role], e) end
        end
    end
    for _, list in pairs(others) do table.sort(list, signupSort) end
    b.otherLists = others
    UI.Layout()
    for key, col in pairs(b.cols) do
        local list = byRole[key]
        table.sort(list, signupSort)
        local late = 0
        for _, e in ipairs(list) do if e.s.status == "L" then late = late + 1 end end
        col.header:SetText(("%s: %d%s"):format(D.ROLE[key].label, #list,
            late > 0 and (" |cff8c8c8c(" .. late .. " запізн.)|r") or ""))
        col.box:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    end
end

-- ---------------------------------------------------------------------------
-- create / edit dialog (officers)
-- ---------------------------------------------------------------------------

local dlg

-- maxLetters: a limit in characters (date, time); maxBytes: in bytes (text sent to others)
local function makeEdit(parent, width, maxBytes, maxLetters)
    local e = ns.UI.Edit(parent)
    e:SetAutoFocus(false)
    e:SetSize(width, 22)
    if maxLetters then
        e:SetMaxLetters(maxLetters)
    elseif e.SetMaxBytes then
        e:SetMaxBytes(maxBytes + 1)            -- the game counts the closing zero byte too
    else
        e:SetMaxLetters(maxBytes)
    end
    e:SetScript("OnEscapePressed", e.ClearFocus)
    return e
end

local function label(parent, text, anchor, x, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", anchor or parent, anchor and "BOTTOMLEFT" or "TOPLEFT", x or 0, y or 0)
    fs:SetText(text)
    return fs
end

local function buildDialog()
    local f = ns.UI.Window("SaintJavelinToolsEventDialog", UIParent, 440, 300, { strata = "DIALOG" })
    f:SetSize(440, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, f:GetName())

    local c = CreateFrame("Frame", nil, f)
    if f.Inset then
        c:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 12, -10)
        c:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -12, 10)
    else
        c:SetPoint("TOPLEFT", 24, -40)
        c:SetPoint("BOTTOMRIGHT", -24, 20)
    end

    local l1 = label(c, "Назва")
    f.title = makeEdit(c, 390, 48)
    f.title:SetPoint("TOPLEFT", l1, "BOTTOMLEFT", 6, -2)

    local l2 = label(c, "Тип", f.title, -6, -10)
    f.kinds = {}
    for i, k in ipairs(D.KINDS) do
        local b = CreateFrame("Button", nil, c)
        b:SetSize(94, 26)
        b:SetPoint("TOPLEFT", l2, "BOTTOMLEFT", (i - 1) * 98, -4)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.06)
        b.sel = b:CreateTexture(nil, "BORDER")
        b.sel:SetAllPoints()
        b.sel:SetColorTexture(k.color[1], k.color[2], k.color[3], 0.35)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.12)
        local icon = b:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", 3, 0)
        icon:SetTexture(k.icon)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        local t = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        t:SetText(k.label)
        b.key = k.key
        b:SetScript("OnClick", function(self)
            f.kind = self.key
            for _, other in ipairs(f.kinds) do other.sel:SetShown(other.key == f.kind) end
        end)
        f.kinds[i] = b
    end

    local l3 = label(c, "Дата (ДД.ММ.РРРР)", l2, 0, -40)
    f.date = makeEdit(c, 110, nil, 10)
    f.date:SetPoint("TOPLEFT", l3, "BOTTOMLEFT", 6, -2)
    local l4 = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    l4:SetPoint("LEFT", l3, "RIGHT", 40, 0)
    l4:SetText("Час (ГГ:ХХ)")
    f.time = makeEdit(c, 70, nil, 5)
    f.time:SetPoint("TOPLEFT", l4, "BOTTOMLEFT", 6, -2)
    local tz = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tz:SetPoint("LEFT", f.time, "RIGHT", 10, 0)
    tz:SetText("твій місцевий час")

    local l5 = label(c, "Опис", f.date, -6, -10)
    -- several lines, wrapped; Enter still saves
    f.desc = makeEdit(c, 390, D.DESC_MAX)
    f.desc:SetMultiLine(true)
    f.desc:SetHeight(84)
    f.desc:SetTextInsets(6, 6, 5, 5)
    f.desc:SetPoint("TOPLEFT", l5, "BOTTOMLEFT", 6, -2)
    f.descCount = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.descCount:SetPoint("BOTTOMRIGHT", f.desc, "TOPRIGHT", 0, 3)
    f.desc:HookScript("OnTextChanged", function(self)
        local n = #(self:GetText() or "")
        f.descCount:SetText(("%d / %d"):format(n, D.DESC_MAX))
        f.descCount:SetTextColor(n >= D.DESC_MAX and 1 or 0.55, n >= D.DESC_MAX and 0.4 or 0.55, n >= D.DESC_MAX and 0.4 or 0.55)
    end)

    f.err = c:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
    f.err:SetPoint("BOTTOMLEFT", 0, 34)
    f.err:SetPoint("BOTTOMRIGHT", 0, 34)
    f.err:SetJustifyH("LEFT")

    local save = ns.UI.Button(c)
    save:SetSize(120, 24)
    save:SetPoint("BOTTOMRIGHT", -130, 0)
    save:SetText("Зберегти")
    local cancel = ns.UI.Button(c)
    cancel:SetSize(120, 24)
    cancel:SetPoint("BOTTOMRIGHT")
    cancel:SetText("Скасувати")
    cancel:SetScript("OnClick", function() f:Hide() end)
    save:SetScript("OnClick", function() UI.SaveDialog() end)

    -- Tab moves between fields, Enter saves
    local order = { f.title, f.date, f.time, f.desc }
    for i, e in ipairs(order) do
        e:SetScript("OnTabPressed", function() order[i % #order + 1]:SetFocus() end)
        e:SetScript("OnEnterPressed", function() UI.SaveDialog() end)
    end
    return f
end

function UI.OpenDialog(ev)
    if not D.ICanManageEvents() then
        ns.Print("твоє звання не може створювати й редагувати події")
        return
    end
    dlg = dlg or buildDialog()
    dlg.editing = ev and ev.id or nil
    local title = ev and "Редагувати подію" or "Нова подія"
    if dlg.SetTitle then dlg:SetTitle(title) elseif dlg.TitleText then dlg.TitleText:SetText(title) end

    local start = ev and ev.start
    if not start then
        -- default: the day picked in the calendar (or today) at 20:00
        local base = date("*t")
        if sel.day then
            local y, m, d = sel.day:match("^(%d+)-(%d+)-(%d+)$")
            base = { year = tonumber(y), month = tonumber(m), day = tonumber(d) }
        end
        start = time({ year = base.year, month = base.month, day = base.day, hour = 20, min = 0, sec = 0 })
        if start < time() then start = start + 86400 end
    end
    dlg.title:SetText(ev and ev.title or "")
    dlg.date:SetText(date("%d.%m.%Y", start))
    dlg.time:SetText(date("%H:%M", start))
    dlg.desc:SetText(ev and ev.desc or "")
    dlg.kind = ev and ev.kind or "R"
    for _, b in ipairs(dlg.kinds) do b.sel:SetShown(b.key == dlg.kind) end
    dlg.err:SetText("")
    dlg:Show()
    dlg.title:SetFocus()
end

function UI.SaveDialog()
    local f = dlg
    if not f then return end
    local d, m, y = (f.date:GetText() or ""):match("^%s*(%d%d?)%.(%d%d?)%.(%d%d%d%d)%s*$")
    local hh, mm = (f.time:GetText() or ""):match("^%s*(%d%d?)[:%.](%d%d)%s*$")
    d, m, y, hh, mm = tonumber(d), tonumber(m), tonumber(y), tonumber(hh), tonumber(mm)
    if not d then f.err:SetText("Дата має бути у форматі ДД.ММ.РРРР, наприклад 28.11.2026") return end
    if not hh or hh > 23 or mm > 59 then f.err:SetText("Час має бути у форматі ГГ:ХХ, наприклад 20:00") return end
    local start = time({ year = y, month = m, day = d, hour = hh, min = mm, sec = 0 })
    local check = start and date("*t", start)
    if not check or check.day ~= d or check.month ~= m then f.err:SetText("Такої дати не існує") return end
    if not f.editing and start < time() - 300 then f.err:SetText("Цей час уже минув") return end
    if ns.Clean(f.title:GetText(), 48) == "" then f.err:SetText("Вкажи назву події") return end

    local id, err = D.Save({ id = f.editing, start = start, kind = f.kind,
        title = f.title:GetText(), desc = f.desc:GetText() })
    if not id then f.err:SetText(err or "Не вдалося зберегти") return end

    f:Hide()
    sel.id = id
    sel.day = Cal.DayKey(start)
    if page then page.cal:Select(sel.day) end
    UI.Refresh()
end

-- open one event (from the dashboard)
function UI.Open(id)
    local ev = D.Get(id)
    if not ev then return end
    sel.id = id
    sel.day = Cal.DayKey(ev.start)
    if page then page.cal:Select(sel.day) end
    UI.Refresh()
end

-- ---------------------------------------------------------------------------
-- group invites from the signup lists
-- ---------------------------------------------------------------------------

-- "ok", "group" (already with me) or "offline"
function UI.InviteState(name)
    if ns.InMyGroup(name) then return "group" end
    local m = D.Member(name)
    if m and not m.online then return "offline" end
    return "ok"
end

function UI.InviteSignup(name)
    if UI.InviteState(name) ~= "ok" then return end
    local m = D.Member(name)
    ns.InviteToGroup(m and m.full or name)
end

ns.On("GROUP_ROSTER_UPDATE", function()
    if page and page:IsVisible() then UI.RefreshDetails() end
end)

-- ---------------------------------------------------------------------------
-- announcement in guild chat (officers)
-- ---------------------------------------------------------------------------

local ANNOUNCE_GAP = 60          -- seconds before the same event can be announced again
local announced = {}             -- [event id] = GetTime() of the last announcement

function UI.AnnounceText(ev)
    local d = date("*t", ev.start)
    local title = ns.Clean(ev.title or "", 48):gsub('"', "'")
    return ('Створено подію "%s" на %s, %s о %s. Перевірте події в аддоні SJT!'):format(
        title, Cal.WEEKDAYS_SHORT[d.wday], date("%d.%m", ev.start), date("%H:%M", ev.start))
end

function UI.AnnouncedRecently(ev)
    local t = announced[ev.id]
    return t ~= nil and GetTime() - t < ANNOUNCE_GAP
end

function UI.Announce(ev)
    if not D.ICanManageEvents() then return end
    if ev.start < ns.Now() or UI.AnnouncedRecently(ev) then return end
    announced[ev.id] = GetTime()
    ns.SendChat(UI.AnnounceText(ev), "GUILD")
    C_Timer.After(ANNOUNCE_GAP + 0.5, function() UI.RefreshDetails() end)
end

StaticPopupDialogs["SAINTJAVELINTOOLS_DELETE_EVENT"] = {
    text = "Видалити подію \"%s\"? Вона зникне в усіх.",
    button1 = YES or "Так",
    button2 = NO or "Ні",
    OnAccept = function(_, id) D.Delete(id) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- ---------------------------------------------------------------------------
-- page
-- ---------------------------------------------------------------------------

function UI.Refresh()
    if not page or not page:IsVisible() then return end
    local inGuild = IsInGuild()
    page.noGuild:SetShown(not inGuild)
    page.left:SetShown(inGuild)
    page.right:SetShown(inGuild)
    if not inGuild then return end
    page.newBtn:SetShown(D.ICanManageEvents())
    page.cal:Update()
    UI.RefreshList()
    UI.RefreshDetails()
end

local pending = false
local function queueRefresh()
    if pending then return end
    pending = true
    C_Timer.After(0.1, function()
        pending = false
        UI.Refresh()
    end)
end
ns.Listen("EVENTS_CHANGED", queueRefresh)
ns.On("GUILD_ROSTER_UPDATE", function() if page and page:IsVisible() then queueRefresh() end end)

ns.RegisterPage(4, {
    build = function(p)
        page = p
        page.left = buildLeft(p)
        buildRight(p)
        page.noGuild = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        page.noGuild:SetPoint("CENTER")
        page.noGuild:SetText("Події доступні лише в гільдії.")
    end,
    onShow = function()
        ns.RequestRoster()
        UI.Refresh()
    end,
})
