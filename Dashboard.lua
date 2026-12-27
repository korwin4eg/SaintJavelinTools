local _, ns = ...

-- Dashboard: the first tab. The guild emblem and who is online on the left; on the right the
-- guild message of the day, the next events and the guild polls.

local UI = ns.UI
local C = UI.C
local P = ns.Polls

local EMBLEM = "Interface\\AddOns\\SaintJavelinTools\\Textures\\Emblem"
local LEFT_W = 250
local EVENTS_SHOWN = 4

local page
local dlg

local WEEKDAY = { "Нд", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб" }
local function fmtWhen(t)
    local d = date("*t", t)
    return ("%s %02d.%02d %02d:%02d"):format(WEEKDAY[d.wday], d.day, d.month, d.hour, d.min)
end

local function panel(parent, title)
    local f = CreateFrame("Frame", nil, parent)
    UI.Panel(f)
    f.title = UI.Heading(f, title)
    f.title:SetPoint("TOPLEFT", 10, -8)
    return f
end

-- ---------------------------------------------------------------------------
-- left: emblem and the guild
-- ---------------------------------------------------------------------------

local function buildLeft(p)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT", 4, -4)
    left:SetPoint("BOTTOMLEFT", 4, 4)
    left:SetWidth(LEFT_W)
    UI.Panel(left)

    -- a soft blue fade behind the emblem
    local glow = UI.Tex(left, "BACKGROUND", C.blue, 1)
    glow:SetPoint("TOPLEFT", 1, -1)
    glow:SetPoint("TOPRIGHT", -1, -1)
    glow:SetHeight(330)
    if glow.SetGradient and CreateColor then
        pcall(glow.SetGradient, glow, "VERTICAL", CreateColor(0, 0.36, 0.73, 0), CreateColor(0, 0.36, 0.73, 0.28))
    else
        glow:SetAlpha(0.12)
    end

    local emblem = left:CreateTexture(nil, "ARTWORK")
    emblem:SetTexture(EMBLEM)
    emblem:SetSize(190, 190)
    emblem:SetPoint("TOP", 0, -24)

    local name = left:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    name:SetPoint("TOP", emblem, "BOTTOM", 0, -8)
    name:SetText(ns.GUILD_NAME)
    name:SetTextColor(C.yellow[1], C.yellow[2], C.yellow[3])

    local line = UI.Tex(left, "ARTWORK", C.blue)
    line:SetSize(LEFT_W - 60, 2)
    line:SetPoint("TOP", name, "BOTTOM", 0, -6)

    local stats = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    stats:SetPoint("TOP", line, "BOTTOM", 0, -8)
    stats:SetWidth(LEFT_W - 20)
    stats:SetJustifyH("CENTER")
    stats:SetSpacing(3)
    p.stats = stats

    -- level 60: how many, and who got there last
    local h60 = UI.Heading(left, "60-й рівень")
    -- pressed to the bottom of the column: refreshStats() places it by what it holds
    h60:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 14, 160)
    p.h60, p.left = h60, left
    local s60 = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s60:SetPoint("TOPLEFT", h60, "BOTTOMLEFT", 0, -6)
    s60:SetWidth(LEFT_W - 28)
    s60:SetJustifyH("LEFT")
    s60:SetSpacing(3)
    p.s60 = s60
    local recent = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    recent:SetPoint("TOPLEFT", s60, "BOTTOMLEFT", 0, -8)
    p.recent = recent
    recent:SetText("Нещодавно взяли 60:")
    p.dings = {}
    for i = 1, 5 do
        local r = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r:SetPoint("TOPLEFT", recent, "BOTTOMLEFT", 6, -4 - (i - 1) * 15)
        r:SetWidth(LEFT_W - 40)
        r:SetJustifyH("LEFT")
        r:SetWordWrap(false)
        p.dings[i] = r
    end
    p.dingsEmpty = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p.dingsEmpty:SetPoint("TOPLEFT", recent, "BOTTOMLEFT", 6, -4)
    p.dingsEmpty:SetWidth(LEFT_W - 40)
    p.dingsEmpty:SetJustifyH("LEFT")
    p.dingsEmpty:SetText("Аддон ще не бачив, хто взяв 60-й. Список наповнюватиметься сам.")
    return left
end

local function refreshStats()
    local total, online = 0, 0
    if GetNumGuildMembers then
        local t, o = GetNumGuildMembers()
        total, online = t or 0, o or 0
    end
    local withAddon = 0
    if ns.Comm and ns.Comm.AddonState and GetGuildRosterInfo then
        for i = 1, total do
            local n, _, _, _, _, _, _, _, isOnline = GetGuildRosterInfo(i)
            if isOnline and type(n) == "string" and not ns.Secret(n) and ns.Comm.AddonState(n) == 2 then
                withAddon = withAddon + 1
            end
        end
    end
    page.stats:SetText(("Учасників: |cffffffff%d|r, у грі: |cff40ff40%d|r\nЗ аддоном зараз: |cff4da6ff%d|r")
        :format(total, online, withAddon))

    local NW = ns.News
    if not NW then return end
    local st = NW.LevelStats()
    local share = st.total > 0 and math.floor(st.at60 / st.total * 100 + 0.5) or 0
    page.s60:SetText(("|cffffffff%d|r з %d учасників (%d%%)\nЗараз у грі: |cff40ff40%d|r, за тиждень нових: |cffffd100%d|r")
        :format(st.at60, st.total, share, st.online60, st.week))
    local list = NW.RecentDings(5)
    page.dingsEmpty:SetShown(#list == 0)
    for i, r in ipairs(page.dings) do
        local d = list[i]
        if d then
            r:SetText(("%s  |cff8c8c8c%s|r"):format(ns.ColorName(ns.Short(d.name), d.classFile), date("%d.%m %H:%M", d.ts)))
            r:Show()
        else
            r:Hide()
        end
    end
    -- the whole block sits on the bottom edge: its height below the heading, plus a margin
    local below = (page.s60:GetStringHeight() or 28) + 6 + 8 + (page.recent:GetStringHeight() or 12) + 4
    if #list > 0 then
        below = below + #list * 15
    else
        below = below + (page.dingsEmpty:GetStringHeight() or 24)
    end
    page.h60:ClearAllPoints()
    page.h60:SetPoint("BOTTOMLEFT", page.left, "BOTTOMLEFT", 14, math.floor(below + 12))
end

-- ---------------------------------------------------------------------------
-- the guild announcement (the addon's own, officers write it)
-- ---------------------------------------------------------------------------

local annDlg

local function openAnnDialog()
    local NW = ns.News
    if not NW.CanEdit() then return end
    if not annDlg then
        local f = UI.Window(nil, UIParent, 480, 300, { title = "Оголошення гільдії" })
        f:SetFrameStrata("DIALOG")
        f:SetPoint("CENTER")
        local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("TOPLEFT", 16, -40)
        hint:SetPoint("RIGHT", -16, 0)
        hint:SetJustifyH("LEFT")
        hint:SetText("Бачать усі, у кого стоїть аддон. Залиш порожнім, щоб прибрати оголошення.")
        local e = UI.Edit(f, 448, 170)
        e:SetPoint("TOPLEFT", 16, -60)
        e:SetMultiLine(true)
        e:SetTextInsets(8, 8, 6, 6)
        e:SetMaxBytes(NW.ANN_MAX)
        e:SetFont(UI.CHAT_FONT_FILE, 13, "")
        e:SetScript("OnEscapePressed", function() f:Hide() end)
        f.edit = e
        f.count = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        f.count:SetPoint("TOPRIGHT", e, "BOTTOMRIGHT", 0, -4)
        e:HookScript("OnTextChanged", function(self)
            f.count:SetText(("%d / %d"):format(#(self:GetText() or ""), NW.ANN_MAX))
        end)
        local ok = UI.Button(f, "Зберегти", 100, 24, "primary")
        ok:SetPoint("BOTTOMRIGHT", -16, 12)
        local cancel = UI.Button(f, "Скасувати", 100, 24)
        cancel:SetPoint("RIGHT", ok, "LEFT", -8, 0)
        cancel:SetScript("OnClick", function() f:Hide() end)
        ok:SetScript("OnClick", function()
            if NW.SetAnnouncement(e:GetText()) then f:Hide() end
        end)
        annDlg = f
    end
    local a = NW.Announcement()
    annDlg.edit:SetText(a and a.text or "")
    annDlg:Show()
    annDlg.edit:SetFocus()
end

local function buildMotd(p, right)
    local f = panel(right, "Оголошення гільдії")
    f:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
    f:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
    f:SetHeight(130)
    local edit = UI.Button(f, "Редагувати", 100, 20)
    edit:SetPoint("TOPRIGHT", -8, -6)
    edit:SetScript("OnClick", openAnnDialog)
    f.edit = edit
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 12, -30)
    text:SetPoint("RIGHT", -12, 0)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetSpacing(2)
    text:SetMaxLines(5)
    text:SetFont(UI.CHAT_FONT_FILE, 13, "")
    local info = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    info:SetPoint("BOTTOMRIGHT", -12, 6)
    info:SetJustifyH("RIGHT")
    -- the whole text on hover, when it is too long for the panel
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local a = ns.News and ns.News.Announcement()
        if not a or not text:IsTruncated() then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(a.text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", GameTooltip_Hide)
    p.motd, p.info, p.annPanel = text, info, f
    return f
end

local function refreshMotd()
    local NW = ns.News
    local a = NW and NW.Announcement()
    page.annPanel.edit:SetShown(NW and NW.CanEdit() or false)
    if a then
        page.motd:SetText(a.text)
        page.info:SetText(("%s, %s"):format(a.by and ns.Short(a.by) or "?", date("%d.%m.%Y %H:%M", a.rev)))
    else
        page.motd:SetText(NW and NW.CanEdit() and "|cff8c8c8cОголошень поки немає. Натисни \"Редагувати\", щоб написати перше.|r"
            or "|cff8c8c8cОголошень поки немає.|r")
        page.info:SetText("")
    end
end

-- ---------------------------------------------------------------------------
-- next events
-- ---------------------------------------------------------------------------

local function openEvent(id)
    ns.Show(4)
    if ns.EventsUI and ns.EventsUI.Open then ns.EventsUI.Open(id) end
end

local function buildEvents(p, right, above)
    local f = panel(right, "Найближчі події")
    f:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -8)
    f:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -8)
    f:SetHeight(36 + EVENTS_SHOWN * 30 + 6)
    local all = UI.Button(f, "Усі події", 90, 20)
    all:SetPoint("TOPRIGHT", -8, -6)
    all:SetScript("OnClick", function() ns.Show(4) end)
    f.rows = {}
    for i = 1, EVENTS_SHOWN do
        local r = CreateFrame("Button", nil, f)
        r:SetHeight(28)
        r:SetPoint("TOPLEFT", 8, -32 - (i - 1) * 30)
        r:SetPoint("RIGHT", -8, 0)
        local hl = UI.Tex(r, "HIGHLIGHT", C.hover)
        hl:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(24, 24)
        r.icon:SetPoint("LEFT", 2, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.when = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        r.when:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.when:SetWidth(110)
        r.when:SetJustifyH("LEFT")
        r.title = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.title:SetPoint("LEFT", r.when, "RIGHT", 6, 0)
        r.title:SetPoint("RIGHT", -170, 0)
        r.title:SetJustifyH("LEFT")
        r.title:SetWordWrap(false)
        r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.info:SetPoint("RIGHT", -4, 0)
        r.info:SetWidth(165)
        r.info:SetJustifyH("RIGHT")
        r:SetScript("OnClick", function(self) if self.id then openEvent(self.id) end end)
        f.rows[i] = r
    end
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOPLEFT", 14, -40)
    f.empty:SetText("Найближчим часом подій немає.")
    p.events = f
    return f
end

local function refreshEvents()
    local D = ns.EventsData
    local list = {}
    if D then
        local t = ns.Now()
        for _, ev in ipairs(D.List()) do
            -- still to come, or started less than three hours ago
            if ev.start > t - 3 * 3600 then list[#list + 1] = ev end
        end
    end
    local f = page.events
    f.empty:SetShown(#list == 0)
    local me = ns.Me()
    for i, r in ipairs(f.rows) do
        local ev = list[i]
        r.id = ev and ev.id
        r:SetShown(ev ~= nil)
        if ev then
            local kind = D.KIND[ev.kind] or D.KIND.O
            r.icon:SetTexture(kind.icon)
            r.when:SetText(fmtWhen(ev.start))
            r.title:SetText(ev.title)
            local n = 0
            for _, s in pairs(ev.signups or {}) do
                if s.status == "Y" or s.status == "L" then n = n + 1 end
            end
            local mine = me and ev.signups and ev.signups[me]
            local st = mine and D.STATUS[mine.status]
            local tail = st and ("|cff%02x%02x%02x%s|r"):format(math.floor(st.color[1] * 255), math.floor(st.color[2] * 255),
                math.floor(st.color[3] * 255), st.label)
                or "|cff8c8c8cти не записаний|r"
            r.info:SetText(("%d йде  —  %s"):format(n, tail))
        end
    end
end

-- ---------------------------------------------------------------------------
-- polls
-- ---------------------------------------------------------------------------

local ANSWER_H, CARD_GAP = 22, 10

local function answerEnter(self)
    local p = self.poll and P.Get(self.poll)
    if not p then return end
    local who = P.Voters(p, self.index)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(p.opts[self.index], 1, 0.82, 0, true)
    if #who == 0 then
        GameTooltip:AddLine("Ще ніхто не обрав", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine(table.concat(who, ", "), 1, 1, 1, true)
    end
    if P.IsOpen(p) then
        local _, _, mine = P.Counts(p)
        GameTooltip:AddLine(mine == self.index and "Клік — забрати свій голос" or "Клік — проголосувати", 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
end

local function cardMenu(card)
    local p = card.poll and P.Get(card.poll)
    if not p or not P.CanDelete(p) or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(card, function(_, root)
        root:CreateTitle("Опитування")
        root:CreateButton("Видалити опитування", function() P.Delete(p.id) end)
    end)
end

local function newCard(parent)
    local c = CreateFrame("Frame", nil, parent)
    UI.Panel(c, C.field, C.border)
    c.q = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.q:SetPoint("TOPLEFT", 10, -8)
    c.q:SetPoint("RIGHT", -10, 0)
    c.q:SetJustifyH("LEFT")
    c.q:SetFont(UI.CHAT_FONT_FILE, 14, "")
    c.meta = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.meta:SetPoint("TOPLEFT", c.q, "BOTTOMLEFT", 0, -3)
    c.meta:SetPoint("RIGHT", -10, 0)
    c.meta:SetJustifyH("LEFT")
    c.answers = {}
    c:EnableMouse(true)
    c:SetScript("OnMouseUp", function(self, button) if button == "RightButton" then cardMenu(self) end end)
    return c
end

local function answerButton(c, i)
    local b = c.answers[i]
    if b then return b end
    b = CreateFrame("Button", nil, c)
    b:SetHeight(ANSWER_H)
    b.bg = UI.Tex(b, "BACKGROUND", C.panel)
    b.bg:SetAllPoints()
    b.fill = UI.Tex(b, "BORDER", C.blueSoft)
    b.fill:SetPoint("TOPLEFT")
    b.fill:SetPoint("BOTTOMLEFT")
    UI.Border(b, C.border)
    local hl = UI.Tex(b, "HIGHLIGHT", C.hover)
    hl:SetAllPoints()
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 8, 0)
    b.text:SetPoint("RIGHT", -80, 0)
    b.text:SetJustifyH("LEFT")
    b.text:SetWordWrap(false)
    b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.count:SetPoint("RIGHT", -8, 0)
    b.index = i
    b:SetScript("OnClick", function(self) if self.poll then P.Vote(self.poll, self.index) end end)
    b:SetScript("OnEnter", answerEnter)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetMotionScriptsWhileDisabled(true)
    c.answers[i] = b
    return b
end

local function fillCard(c, p, width)
    c.poll = p.id
    local open = P.IsOpen(p)
    c.q:SetWidth(width - 20)
    c.q:SetText(p.q)
    local who = p.creator and ns.Short(p.creator) or "?"
    local counts, total, mine = P.Counts(p)
    if open then
        c.meta:SetText(("Триває до %s  —  створив %s  —  голосів: %d"):format(fmtWhen(p.ends), who, total))
    else
        c.meta:SetText(("|cffff8080Завершено %s|r  —  створив %s  —  голосів: %d"):format(fmtWhen(p.ends), who, total))
    end
    local y = -8 - (c.q:GetStringHeight() or 14) - 3 - 14 - 6
    for i = 1, p.n do
        local b = answerButton(c, i)
        b.poll = p.id
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 10, y)
        b:SetPoint("RIGHT", -10, 0)
        b.text:SetText(p.opts[i])
        local share = total > 0 and counts[i] / total or 0
        b.count:SetText(("%d  (%d%%)"):format(counts[i], math.floor(share * 100 + 0.5)))
        b.fill:SetWidth(math.max(1, (width - 20) * share))
        b.fill:SetShown(share > 0)
        UI.BorderColor(b, mine == i and C.yellow or C.border)
        b.text:SetTextColor(mine == i and C.yellow[1] or 1, mine == i and C.yellow[2] or 1, mine == i and C.yellow[3] or 1)
        b:SetEnabled(open)
        b:Show()
        y = y - ANSWER_H - 4
    end
    for i = p.n + 1, #c.answers do c.answers[i]:Hide() end
    c:SetHeight(-y + 6)
    c:Show()
end

local function buildPolls(p, right, above)
    local f = panel(right, "Опитування")
    f:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -8)
    f:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -8)
    f:SetPoint("BOTTOM", right, "BOTTOM", 0, 0)
    local new = UI.Button(f, "Нове опитування", 130, 20, "primary")
    new:SetPoint("TOPRIGHT", -8, -6)
    new:SetScript("OnClick", function() ns.Dashboard.OpenPollDialog() end)
    f.new = new

    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", 8, -32)
    scroll:SetPoint("BOTTOMRIGHT", -8, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(10, 10)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - delta * 40)))
    end)
    f.scroll, f.child, f.cards = scroll, child, {}
    f.empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOPLEFT", 14, -40)
    f.empty:SetPoint("RIGHT", -14, 0)
    f.empty:SetJustifyH("LEFT")
    p.polls = f
    return f
end

local function refreshPolls()
    local f = page.polls
    f.new:SetShown(P.CanCreate())
    local list = P.List()
    f.empty:SetShown(#list == 0)
    f.empty:SetText(P.CanCreate() and "Опитувань ще немає. Створи перше кнопкою \"Нове опитування\"."
        or "Опитувань поки немає. Їх створюють офіцери.")
    local width = math.max(200, f.scroll:GetWidth())
    f.child:SetWidth(width)
    local y = 0
    for i, p in ipairs(list) do
        local c = f.cards[i] or newCard(f.child)
        f.cards[i] = c
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", 0, -y)
        c:SetWidth(width)
        fillCard(c, p, width)
        y = y + c:GetHeight() + CARD_GAP
    end
    for i = #list + 1, #f.cards do f.cards[i]:Hide() end
    f.child:SetHeight(math.max(1, y))
    local max = math.max(0, y - f.scroll:GetHeight())
    if f.scroll:GetVerticalScroll() > max then f.scroll:SetVerticalScroll(max) end
end

-- ---------------------------------------------------------------------------
-- new poll dialog (officers)
-- ---------------------------------------------------------------------------

local DURATIONS = { { 1, "1 день" }, { 3, "3 дні" }, { 7, "7 днів" }, { 14, "14 днів" } }

local function buildDialog()
    local f = UI.Window(nil, UIParent, 440, 330, { title = "Нове опитування" })
    f:SetFrameStrata("DIALOG")
    f:SetPoint("CENTER")
    local y = -40
    local function label(text)
        local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        l:SetPoint("TOPLEFT", 16, y)
        l:SetText(text)
        y = y - 16
    end
    label("Питання")
    f.q = UI.Edit(f, 408, 24)
    f.q:SetPoint("TOPLEFT", 16, y)
    f.q:SetMaxBytes(150)
    y = y - 32
    label("Варіанти відповіді (від 2 до 5)")
    f.opts = {}
    for i = 1, 5 do
        local e = UI.Edit(f, 408, 22)
        e:SetPoint("TOPLEFT", 16, y)
        e:SetMaxBytes(120)
        f.opts[i] = e
        y = y - 26
    end
    y = y - 4
    local dl = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dl:SetPoint("TOPLEFT", 16, y - 4)
    dl:SetText("Триватиме:")
    f.days, f.dayBtns = 3, {}
    local x = 90
    for _, d in ipairs(DURATIONS) do
        local b = UI.Button(f, d[2], 70, 22)
        b:SetPoint("TOPLEFT", x, y)
        b.days = d[1]
        b:SetScript("OnClick", function(self)
            f.days = self.days
            for _, o in ipairs(f.dayBtns) do o:SetSelected(o.days == f.days) end
        end)
        f.dayBtns[#f.dayBtns + 1] = b
        x = x + 76
    end
    f.err = f:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
    f.err:SetPoint("BOTTOMLEFT", 16, 18)
    f.err:SetPoint("RIGHT", -230, 0)
    f.err:SetJustifyH("LEFT")
    local ok = UI.Button(f, "Створити", 100, 24, "primary")
    ok:SetPoint("BOTTOMRIGHT", -16, 12)
    local cancel = UI.Button(f, "Скасувати", 100, 24)
    cancel:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    cancel:SetScript("OnClick", function() f:Hide() end)
    ok:SetScript("OnClick", function()
        local answers = {}
        for _, e in ipairs(f.opts) do answers[#answers + 1] = e:GetText() end
        local id, err = P.Create(f.q:GetText(), answers, f.days)
        if not id then f.err:SetText(err or "Не вдалося створити") return end
        f:Hide()
    end)
    return f
end

ns.Dashboard = {}
function ns.Dashboard.OpenPollDialog()
    if not P.CanCreate() then
        ns.Print("створювати опитування можуть лише офіцери")
        return
    end
    dlg = dlg or buildDialog()
    dlg.q:SetText("")
    for _, e in ipairs(dlg.opts) do e:SetText("") end
    dlg.days = 3
    for _, o in ipairs(dlg.dayBtns) do o:SetSelected(o.days == 3) end
    dlg.err:SetText("")
    dlg:Show()
    dlg.q:SetFocus()
end

-- ---------------------------------------------------------------------------
-- page
-- ---------------------------------------------------------------------------

local function refresh()
    if not page or not page:IsVisible() then return end
    refreshStats()
    refreshMotd()
    refreshEvents()
    refreshPolls()
end

local pending = false
local function queue()
    if pending then return end
    pending = true
    C_Timer.After(0.2, function() pending = false refresh() end)
end

ns.Listen("POLLS_CHANGED", queue)
ns.Listen("NEWS_CHANGED", queue)
ns.Listen("EVENTS_CHANGED", queue)
ns.Listen("MEMBERSHIP_CHANGED", queue)
for _, e in ipairs({ "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE" }) do
    ns.On(e, function() if page and page:IsVisible() then queue() end end)
end

local function build(p)
    page = p
    buildLeft(p)
    local right = CreateFrame("Frame", nil, p)
    right:SetPoint("TOPLEFT", 4 + LEFT_W + 8, -4)
    right:SetPoint("BOTTOMRIGHT", -4, 4)
    local motd = buildMotd(p, right)
    local events = buildEvents(p, right, motd)
    buildPolls(p, right, events)
    p:SetScript("OnSizeChanged", queue)
end

ns.RegisterPage(1, {
    build = build,
    onShow = function()
        if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        refresh()
        -- the scroll area knows its width only after the first layout
        C_Timer.After(0, refresh)
    end,
})
