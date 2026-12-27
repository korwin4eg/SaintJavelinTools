local _, ns = ...

-- Dashboard: the first tab. The guild emblem and who is online on the left; on the right the
-- guild message of the day, the next events and the guild polls.

local UI = ns.UI
local C = UI.C
local P = ns.Polls

local EMBLEM = "Interface\\AddOns\\SaintJavelinTools\\Textures\\Dashboard"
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
    -- the picture sits in the middle of a 512x512 texture: 344 wide, 512 high
    emblem:SetTexCoord(84 / 512, 428 / 512, 0, 1)
    emblem:SetSize(200, 298)
    emblem:SetPoint("TOP", 0, -14)

    local name = left:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    name:SetPoint("TOP", emblem, "BOTTOM", 0, -12)
    name:SetText(ns.GUILD_NAME)
    name:SetTextColor(C.yellow[1], C.yellow[2], C.yellow[3])

    local line = UI.Tex(left, "ARTWORK", C.blue)
    line:SetSize(LEFT_W - 60, 2)
    line:SetPoint("TOP", name, "BOTTOM", 0, -8)

    local stats = left:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    stats:SetPoint("TOP", line, "BOTTOM", 0, -10)
    stats:SetWidth(LEFT_W - 20)
    stats:SetJustifyH("CENTER")
    stats:SetSpacing(4)
    p.stats = stats

    local discord = UI.Button(left, "Наш Discord", 150, 24, "primary")
    discord:SetPoint("BOTTOM", 0, 14)
    discord:SetScript("OnClick", function()
        if ns.RecipesUI and ns.RecipesUI.ShowURL then
            ns.RecipesUI.ShowURL(ns.DISCORD_URL, nil, "Discord гільдії", "Ctrl+C — скопіювати, потім встав у браузер")
        end
    end)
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
    page.stats:SetText(("Учасників: |cffffffff%d|r\nЗараз у грі: |cff40ff40%d|r\nЗ аддоном онлайн: |cff4da6ff%d|r")
        :format(total, online, withAddon))
end

-- ---------------------------------------------------------------------------
-- guild message of the day
-- ---------------------------------------------------------------------------

local function buildMotd(p, right)
    local f = panel(right, "Оголошення гільдії")
    f:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
    f:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
    f:SetHeight(110)
    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 12, -30)
    text:SetPoint("RIGHT", -12, 0)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetSpacing(2)
    text:SetMaxLines(3)
    text:SetFont(UI.CHAT_FONT_FILE, 13, "")
    local info = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    info:SetPoint("BOTTOMLEFT", 12, 8)
    info:SetPoint("RIGHT", -12, 0)
    info:SetJustifyH("LEFT")
    info:SetMaxLines(2)
    p.motd, p.info = text, info
    return f
end

local function refreshMotd()
    local motd = GetGuildRosterMOTD and GetGuildRosterMOTD() or ""
    if type(motd) ~= "string" or ns.Secret(motd) or motd == "" then
        motd = "|cff8c8c8cОголошення гільдії поки порожнє. Його змінюють у стандартному вікні гільдії.|r"
    end
    page.motd:SetText(motd)
    local info = GetGuildInfoText and GetGuildInfoText() or ""
    if type(info) ~= "string" or ns.Secret(info) then info = "" end
    page.info:SetText(info:gsub("\n+", "  "))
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
ns.Listen("EVENTS_CHANGED", queue)
ns.Listen("MEMBERSHIP_CHANGED", queue)
for _, e in ipairs({ "GUILD_MOTD", "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE" }) do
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
