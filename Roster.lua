local _, ns = ...

local ROW_HEIGHT = 20
local COLUMNS = {
    { key = "name",  label = "Ім'я",      width = 150 },
    { key = "sj",    label = "SJ",        width = 36, justify = "CENTER",
      tip = "Saint Javelin Tools: синій значок SJ — гравець зараз у грі з аддоном, сірий — аддон у нього був" },
    { key = "level", label = "Рів.",      width = 40, justify = "CENTER" },
    { key = "class", label = "Клас",      width = 80 },
    { key = "rank",  label = "Звання",    width = 110 },
    { key = "main",  label = "Основний спек", width = 110, role = true },
    { key = "second", label = "Другий спек",  width = 110, role = true },
    { key = "zone",  label = "Локація",   width = 120 },
    { key = "donate", label = "Внесок",   width = 56, justify = "CENTER", officer = true,
      tip = "Тижневий внесок у гільд-банк (бачать лише офіцери та гільд-майстер). Наведи на клітинку — подробиці." },
    { key = "note",  label = "Нотатка" },             -- takes the rest
}
local ALL_COLUMNS = COLUMNS
-- the columns this player sees: the donation column is for officers only (set when the page is built)
local function pickColumns()
    local officer = ns.EventsData and ns.EventsData.IAmOfficer()
    local out = {}
    for _, col in ipairs(ALL_COLUMNS) do
        if not col.officer or officer then out[#out + 1] = col end
    end
    COLUMNS = out
end

local R = {}
ns.Roster = R

-- ---------------------------------------------------------------------------
-- data
-- ---------------------------------------------------------------------------

local function lastOnlineText(index)
    if not GetGuildRosterLastOnline then return "офлайн" end
    local y, m, d, h = GetGuildRosterLastOnline(index)
    if (y or 0) > 0 then return ("офлайн %d р."):format(y) end
    if (m or 0) > 0 then return ("офлайн %d міс."):format(m) end
    if (d or 0) > 0 then return ("офлайн %d дн."):format(d) end
    if (h or 0) > 0 then return ("офлайн %d год."):format(h) end
    return "офлайн <1 год."
end

local function lastOnlineHours(index)
    if not GetGuildRosterLastOnline then return 0 end
    local y, m, d, h = GetGuildRosterLastOnline(index)
    return (((y or 0) * 12 + (m or 0)) * 30 + (d or 0)) * 24 + (h or 0)
end

local function str(v)
    if type(v) ~= "string" or ns.Secret(v) then return "" end
    return v
end

function R.Fetch()
    local list, total, online = {}, 0, 0
    if not IsInGuild() or not GetNumGuildMembers then return list, 0, 0 end
    for i = 1, GetNumGuildMembers() or 0 do
        local name, rank, rankIndex, level, classLocal, zone, note, officerNote,
              isOnline, status, classFile, _, _, isMobile = GetGuildRosterInfo(i)
        if type(name) == "string" and not ns.Secret(name) and name ~= "" then
            total = total + 1
            local on = isOnline and not isMobile
            if on then online = online + 1 end
            list[#list + 1] = {
                index = i,
                full = name,
                name = ns.Short(name),
                rank = str(rank),
                rankIndex = tonumber(rankIndex) or 99,
                level = tonumber(level) or 0,
                classLocal = str(classLocal),
                classFile = ns.Plain(classFile),
                zone = on and str(zone) or lastOnlineText(i),
                away = on and 0 or lastOnlineHours(i),
                note = str(note),
                officerNote = str(officerNote),
                online = on and true or false,
                mobile = isMobile and true or false,
                status = tonumber(status) or 0,
            }
            local e = list[#list]
            if ns.Donations then
                local info = ns.Donations.Info(name)
                e.donated = info.week
                e.paid = info.paid
            end
            e.sj = ns.Comm and ns.Comm.AddonState(name) or 0
            if e.sj == 2 and not e.online then e.sj = 1 end
            local D = ns.EventsData
            if D then
                e.main, e.second = D.GetMemberSpecs(name)
                local m, s2 = e.main and D.SpecInfo(e.main), e.second and D.SpecInfo(e.second)
                -- empty ones sort last
                e.mainName = m and m.name or "\255"
                e.secondName = s2 and s2.name or "\255"
            end
        end
    end
    return list, total, online
end

-- ---------------------------------------------------------------------------
-- sorting / filtering
-- ---------------------------------------------------------------------------

local SORTS = {
    online = function(a, b)
        if a.online ~= b.online then return a.online end
        if a.online then
            if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end
        elseif a.away ~= b.away then
            return a.away < b.away
        end
        return nil
    end,
    name  = function(a, b) if a.name ~= b.name then return a.name < b.name end end,
    sj    = function(a, b) if a.sj ~= b.sj then return a.sj > b.sj end end,
    level = function(a, b) if a.level ~= b.level then return a.level < b.level end end,
    class = function(a, b) if a.classLocal ~= b.classLocal then return a.classLocal < b.classLocal end end,
    rank  = function(a, b) if a.rankIndex ~= b.rankIndex then return a.rankIndex < b.rankIndex end end,
    zone  = function(a, b)
        if a.online ~= b.online then return a.online end
        if a.online then
            if a.zone ~= b.zone then return a.zone < b.zone end
        elseif a.away ~= b.away then
            return a.away < b.away
        end
    end,
    note  = function(a, b) if a.note ~= b.note then return a.note < b.note end end,
    main  = function(a, b) if a.mainName ~= b.mainName then return a.mainName < b.mainName end end,
    second = function(a, b) if a.secondName ~= b.secondName then return a.secondName < b.secondName end end,
    donate = function(a, b) if (a.donated or 0) ~= (b.donated or 0) then return (a.donated or 0) > (b.donated or 0) end end,
}

local function sortList(list)
    local key, asc = ns.db.sortKey or "online", ns.db.sortAsc
    local cmp = SORTS[key] or SORTS.online
    -- "online" is a ready-made order; the default direction for it is the natural one
    if key == "online" then asc = true end
    table.sort(list, function(a, b)
        if cmp(a, b) then return asc end
        if cmp(b, a) then return not asc end
        return a.name < b.name
    end)
end

local function matches(e, q)
    if q == "" then return true end
    local hay = (e.name .. " " .. e.rank .. " " .. e.classLocal .. " " .. e.zone .. " " .. e.note):lower()
    return hay:find(q, 1, true) ~= nil
end

-- ---------------------------------------------------------------------------
-- rows
-- ---------------------------------------------------------------------------

local function canSeeOfficerNotes()
    if C_GuildInfo and C_GuildInfo.CanViewOfficerNote then return C_GuildInfo.CanViewOfficerNote() end
    if CanViewOfficerNote then return CanViewOfficerNote() end
    return false
end

local function rowOnEnter(row)
    local d = row.data
    if not d then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR_RIGHT", 16, -8)
    GameTooltip:AddLine(ns.ColorName(d.name, d.classFile))
    GameTooltip:AddLine(("%d рівень, %s"):format(d.level, d.classLocal), 1, 1, 1)
    GameTooltip:AddLine("Звання: " .. d.rank, 1, 1, 1)
    if (d.sj or 0) > 0 then
        local v = ns.Comm.AddonVersion(d.full)
        GameTooltip:AddLine("Saint Javelin Tools" .. (v and (" " .. v) or "") ..
            (d.sj == 2 and "" or "  |cff8c8c8c(зараз не в мережі з аддоном)|r"), 1, 0.835, 0)
    end
    GameTooltip:AddLine(d.online and ("Локація: " .. d.zone) or d.zone, 0.8, 0.8, 0.8)
    if d.mobile then GameTooltip:AddLine("У мобільному застосунку", 0.6, 0.6, 0.6) end
    if d.note ~= "" then GameTooltip:AddLine("Нотатка: " .. d.note, 1, 0.82, 0, true) end
    if d.officerNote ~= "" and canSeeOfficerNotes() then
        GameTooltip:AddLine("Офіцерська нотатка: " .. d.officerNote, 0.25, 1, 0.25, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("ЛКМ — шепнути, ПКМ — меню", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function openMenu(row)
    local d = row.data
    if not d then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Whisper(d.full)
        return
    end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(ns.ColorName(d.name, d.classFile) .. " |cff8c8c8c— " .. d.rank .. "|r")
        root:CreateButton("Шепнути", function() ns.Whisper(d.full) end)
        if not ns.SameChar(d.full, ns.Me()) then
            -- always in the menu, so it is clear where it went: greyed out while they are offline
            local inv = root:CreateButton(d.online and "Запросити в групу" or "Запросити в групу (не в грі)",
                function() ns.Invite(d.full) end)
            if not d.online and inv.SetEnabled then inv:SetEnabled(false) end
        end
    end)
end

local function rowOnClick(row, button)
    local d = row.data
    if not d then return end
    if button == "RightButton" then
        openMenu(row)
    else
        ns.Whisper(d.full)
    end
end

-- ---------------------------------------------------------------------------
-- main / second role
-- ---------------------------------------------------------------------------

local ROLE_NAMES = { T = "Tank", H = "Healer", D = "DPS" }
local ROLE_ORDER = { T = 1, H = 2, D = 3 }
local ROLE_ICON = {
    T = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:14:14:0:0:64:64:0:19:22:41|t",
    H = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:14:14:0:0:64:64:20:39:1:20|t",
    D = "|TInterface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES:14:14:0:0:64:64:20:39:22:41|t",
}

function R.SpecText(specID)
    local sp = specID and ns.EventsData.SpecInfo(specID)
    if not sp then return "" end
    return ("|T%s:14:14:0:0:64:64:5:59:5:59|t %s"):format(sp.icon or "", sp.name)
end

local function roleLine(sp)
    return sp and sp.role and ROLE_NAMES[sp.role] and ("Роль: " .. ROLE_NAMES[sp.role]) or nil
end

function R.RoleCellEnter(cell, row)
    local d = row.data
    if not d then return end
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:AddLine(cell.which == "main" and "Основний спек" or "Другий спек")
    local sp = d[cell.which] and ns.EventsData.SpecInfo(d[cell.which])
    GameTooltip:AddLine(sp and sp.name or "не вказаний", 1, 1, 1)
    local rl = roleLine(sp)
    if rl then GameTooltip:AddLine(rl, 0.8, 0.8, 0.8) end
    if ns.EventsData.CanEditRoles(d.full) then
        GameTooltip:AddLine("Клік — змінити", 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
end

function R.RoleMenu(cell, d, which)
    if not d then return end
    local D = ns.EventsData
    if not D.CanEditRoles(d.full) then
        ns.Print("спеки змінює сам гравець або офіцери")
        return
    end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local specs = D.SpecsOfClass(D.ClassIDOf(d.classFile))
    MenuUtil.CreateContextMenu(cell, function(_, root)
        root:CreateTitle((which == "main" and "Основний спек: " or "Другий спек: ") .. ns.ColorName(d.name, d.classFile))
        local function set(specID)
            local main, second = D.GetMemberSpecs(d.full)
            if which == "main" then main = specID else second = specID end
            D.SetMemberSpecs(d.full, main, second)
        end
        for _, sp in ipairs(specs) do
            root:CreateRadio(R.SpecText(sp.id), function() return d[which] == sp.id end, function() set(sp.id) end)
        end
        root:CreateRadio("|cff8c8c8cНе вказано|r", function() return d[which] == nil end, function() set(nil) end)
    end)
end

function R.DonateCellEnter(cell, row)
    local d = row.data
    local DN = ns.Donations
    if not (d and DN) then return end
    local info = DN.Info(d.full)
    local amount = DN.Amount()
    GameTooltip:SetOwner(cell, "ANCHOR_CURSOR_RIGHT", 12, 0)
    GameTooltip:AddLine(ns.ColorName(d.name, d.classFile) .. " — тижневий внесок")
    if info.paid then
        GameTooltip:AddLine(("Цього тижня: %s — внесено"):format(DN.Money(info.week)), 0.3, 1, 0.3)
    elseif info.week > 0 then
        GameTooltip:AddLine(("Цього тижня: %s з %s"):format(DN.Money(info.week), DN.Money(amount)), 1, 0.82, 0)
    else
        GameTooltip:AddLine(("Цього тижня: не внесено (%s)"):format(DN.Money(amount)), 1, 0.4, 0.4)
    end
    if info.last then
        GameTooltip:AddLine(("Останній внесок: %s, %s"):format(date("%d.%m.%Y %H:%M", info.last), DN.Money(info.lastAmount)), 1, 1, 1)
        GameTooltip:AddLine(("Усього внесено: %s (%d разів)"):format(DN.Money(info.total), info.count), 1, 1, 1)
        GameTooltip:AddLine(("Тижнів поспіль: %d"):format(info.streak), 1, 1, 1)
    else
        GameTooltip:AddLine("Внесків ще не було (або аддон про них не знає)", 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine("Дані за останній рік: з аддонів гравців і журналу банку", 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
end

local function setupRow(row)
    row.cols = {}
    local x = 6
    for _, col in ipairs(COLUMNS) do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH(col.justify or "LEFT")
        fs:SetWordWrap(false)
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        if col.width then
            fs:SetWidth(col.width - 8)
            x = x + col.width
        else
            fs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        end
        row.cols[col.key] = fs
        if col.key == "sj" then
            -- a small blue badge with yellow "SJ": readable at any size, unlike the round emblem
            local badge = row:CreateTexture(nil, "ARTWORK")
            badge:SetSize(22, 13)
            badge:SetPoint("CENTER", fs, "CENTER", 0, 0)
            badge:SetColorTexture(0, 0.36, 0.73, 1)
            row.sjBadge = badge
            fs:SetFontObject("GameFontNormalSmall")
            fs:SetDrawLayer("OVERLAY", 2)
        end
        if col.key == "donate" then
            -- hover for the details: last donation, total, weeks in a row
            local cell = CreateFrame("Frame", nil, row)
            cell:SetPoint("TOPLEFT", row, "TOPLEFT", x - col.width - 2, 0)
            cell:SetSize(col.width, ROW_HEIGHT)
            cell:EnableMouse(true)
            cell:SetScript("OnEnter", function(self) R.DonateCellEnter(self, row) end)
            cell:SetScript("OnLeave", GameTooltip_Hide)
            cell:SetScript("OnMouseUp", function(_, button) rowOnClick(row, button) end)
            row.cell_donate = cell
        end
        if col.role then
            -- a clickable cell: pick the role from a menu
            local cell = CreateFrame("Button", nil, row)
            cell:SetPoint("TOPLEFT", row, "TOPLEFT", x - col.width - 2, 0)
            cell:SetSize(col.width, ROW_HEIGHT)
            cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            cell.which = col.key
            cell:SetScript("OnClick", function(self) R.RoleMenu(self, row.data, self.which) end)
            cell:SetScript("OnEnter", function(self) R.RoleCellEnter(self, row) end)
            cell:SetScript("OnLeave", GameTooltip_Hide)
            local hl = cell:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetColorTexture(1, 0.82, 0, 0.12)
            row["cell_" .. col.key] = cell
        end
    end
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.035)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.3, 0.65, 1, 0.15)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", rowOnClick)
    row:SetScript("OnEnter", rowOnEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row.isSetUp = true
end

-- the addon's emblem: bright when they are online with it, dim when they have had it
-- the "SJ" badge: bright blue with yellow letters when online with the addon, grey when they had it
local function paintSJ(c, badge, state)
    if not state or state == 0 then
        c:SetText("")
        if badge then badge:Hide() end
        return
    end
    c:SetText("SJ")
    if state == 2 then
        c:SetTextColor(1, 0.835, 0)
        if badge then badge:SetColorTexture(0, 0.36, 0.73, 1) badge:Show() end
    else
        c:SetTextColor(0.62, 0.64, 0.68)
        if badge then badge:SetColorTexture(0.2, 0.23, 0.29, 1) badge:Show() end
    end
end

local STATUS = { [1] = " |cffffd100<AFK>|r", [2] = " |cffff4040<DND>|r" }

local function initRow(row, d)
    if not row.isSetUp then setupRow(row) end
    row:SetHeight(ROW_HEIGHT)
    row.data = d
    row.stripe:SetShown(d.pos % 2 == 0)
    local c = row.cols
    local gray = not d.online
    if gray then
        c.name:SetText("|cff8c8c8c" .. d.name .. "|r" .. (d.mobile and " |cff8c8c8c(моб.)|r" or ""))
    else
        c.name:SetText(ns.ColorName(d.name, d.classFile) .. (STATUS[d.status] or ""))
    end
    paintSJ(c.sj, row.sjBadge, d.sj)
    c.level:SetText(d.level > 0 and d.level or "")
    c.class:SetText(d.classLocal)
    c.rank:SetText(d.rank)
    c.zone:SetText(d.zone)
    c.note:SetText(d.note)
    if c.donate then
        local DN = ns.Donations
        if not DN or (d.donated or 0) == 0 then
            c.donate:SetText("|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t")
        elseif d.paid then
            c.donate:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t")
        else
            c.donate:SetText("|TInterface\\RaidFrame\\ReadyCheck-Waiting:14:14|t")
        end
    end
    c.main:SetText(R.SpecText(d.main))
    c.second:SetText(R.SpecText(d.second))
    local v = gray and 0.55 or 1
    for key, fs in pairs(c) do
        if key ~= "name" and key ~= "sj" then fs:SetTextColor(v, v, v) end
    end
    if not gray then c.note:SetTextColor(1, 0.82, 0) end
end

-- ---------------------------------------------------------------------------
-- page
-- ---------------------------------------------------------------------------

local page

function R.Refresh()
    if not page or not page:IsVisible() then return end
    if not IsInGuild() then
        page.empty:SetText("Ти не перебуваєш у гільдії.")
        page.empty:Show()
        page.count:SetText("")
        page.scrollBox:SetDataProvider(CreateDataProvider({}))
        return
    end
    page.empty:Hide()

    local list, total, online = R.Fetch()
    local q = (page.search:GetText() or ""):lower()
    local shown = {}
    for _, e in ipairs(list) do
        if (ns.db.showOffline or e.online) and matches(e, q) then
            shown[#shown + 1] = e
        end
    end
    sortList(shown)
    for i, e in ipairs(shown) do e.pos = i end

    local guild = GetGuildInfo("player")
    page.count:SetText(("%s  |cff20ff20%d|r онлайн / %d"):format(
        type(guild) == "string" and not ns.Secret(guild) and ("|cff4da6ff<" .. guild .. ">|r") or "",
        online, total))

    page.scrollBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    R.UpdateHeaders()
    R.UpdateDonateLine()
end

function R.UpdateDonateLine()
    local dn = page and page.donate
    local DN = ns.Donations
    if not dn then return end
    if not DN then dn:Hide() return end
    local info, amount = DN.MyInfo(), DN.Amount()
    if info.paid then
        dn.bg:SetColorTexture(0.1, 0.6, 0.2, 0.2)
        dn.text:SetText(("|cff40ff40Тижневий внесок зроблено|r (%s)"):format(DN.Money(info.week)))
    elseif info.week > 0 then
        dn.bg:SetColorTexture(1, 0.55, 0.05, 0.35)
        dn.text:SetText(("|cffffb030Цього тижня внесено %s з %s|r"):format(DN.Money(info.week), DN.Money(amount)))
    else
        dn.bg:SetColorTexture(1, 0.4, 0.05, 0.45)
        dn.text:SetText(("|cffffb030Цього тижня внесок (%s) ще не зроблено|r"):format(DN.Money(amount)))
    end
    dn:SetWidth(math.max(200, dn.text:GetStringWidth() + 20))
    dn:Show()
end

-- several roster events can arrive in a burst; redraw once
local pending = false
function R.QueueRefresh()
    if pending then return end
    pending = true
    C_Timer.After(0.15, function()
        pending = false
        R.Refresh()
    end)
end

function R.UpdateHeaders()
    for _, h in ipairs(page.headers) do
        local label = h.col.label
        if ns.db.sortKey == h.col.key then
            label = label .. (ns.db.sortAsc and " |TInterface\\Buttons\\Arrow-Up-Up:12:12|t" or " |TInterface\\Buttons\\Arrow-Down-Up:12:12|t")
        end
        h.text:SetText(label)
    end
end

local function headerOnClick(h)
    local key = h.col.key
    if ns.db.sortKey == key then
        if ns.db.sortAsc then
            ns.db.sortAsc = false
        else
            -- third click: back to the default order (online first, by rank)
            ns.db.sortKey, ns.db.sortAsc = "online", false
        end
    else
        ns.db.sortKey, ns.db.sortAsc = key, true
    end
    R.Refresh()
end

local function build(p)
    page = p

    -- top bar --------------------------------------------------------------
    local okSearch, search = true, ns.UI.Search(p)
    if not okSearch then
        search = ns.UI.Edit(p)
        search:SetAutoFocus(false)
    end
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", 6, -4)
    if search.Instructions then search.Instructions:SetText("Пошук: ім'я, звання, нотатка…") end
    search:HookScript("OnTextChanged", function() R.Refresh() end)
    p.search = search

    local cb = ns.UI.Check(p)
    cb:SetSize(16, 16)
    cb:SetPoint("LEFT", search, "RIGHT", 14, 0)
    cb:SetChecked(ns.db.showOffline)
    cb:SetScript("OnClick", function(self)
        ns.db.showOffline = self:GetChecked() and true or false
        R.Refresh()
    end)
    local cbText = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cbText:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cbText:SetText("Показувати офлайн")
    if cb.Text then cb.Text:SetText("") end
    if cb.text then cb.text:SetText("") end

    local count = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    count:SetPoint("TOPRIGHT", -8, -8)
    p.count = count

    -- my weekly donation: highlighted while this week's is not made
    local dn = CreateFrame("Frame", nil, p)
    dn:SetSize(300, 20)
    dn:SetPoint("RIGHT", count, "LEFT", -16, 0)
    dn.bg = dn:CreateTexture(nil, "BACKGROUND")
    dn.bg:SetAllPoints()
    dn.bg:SetColorTexture(1, 0.55, 0.05, 0.25)
    dn.text = dn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dn.text:SetPoint("CENTER")
    dn:EnableMouse(true)
    dn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Тижневий внесок у гільд-банк", 1, 0.82, 0)
        GameTooltip:AddLine("Відкрий гільд-банк біля банкіра і натисни \"Тижневий внесок\". Будь-яке внесене золото теж зараховується. Тиждень починається з понеділка.", 1, 1, 1, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Внесок добровільний — ніхто не зобов'язаний його робити. Це лише спосіб підтримати гільдію на спільні потреби, коли є така змога. Дякуємо кожному, хто долучається!", 0.55, 0.85, 1, true)
        GameTooltip:Show()
    end)
    dn:SetScript("OnLeave", GameTooltip_Hide)
    p.donate = dn

    -- column headers ---------------------------------------------------------
    pickColumns()
    p.headers = {}
    local x = 0
    for i, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, p)
        h:SetHeight(20)
        h:SetPoint("TOPLEFT", p, "TOPLEFT", x, -32)
        if col.width then
            h:SetWidth(col.width)
            x = x + col.width
        else
            h:SetPoint("RIGHT", p, "RIGHT", -20, 0)
        end
        local bg = h:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.08 or 0.05)
        local hl = h:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.3, 0.65, 1, 0.2)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetPoint("LEFT", 6, 0)
        h.text:SetPoint("RIGHT", -4, 0)
        h.text:SetJustifyH(col.justify or "LEFT")
        h.col = col
        h:SetScript("OnClick", headerOnClick)
        if col.tip then
            h:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(col.tip, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            h:SetScript("OnLeave", GameTooltip_Hide)
        end
        p.headers[i] = h
    end

    -- list -----------------------------------------------------------------
    local scrollBox = CreateFrame("Frame", nil, p, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -54)
    scrollBox:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -20, 0)
    local scrollBar = CreateFrame("EventFrame", nil, p, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", initRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    p.scrollBox = scrollBox

    local empty = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("CENTER")
    empty:Hide()
    p.empty = empty

    R.UpdateHeaders()
end

local ticker
ns.RegisterPage(1, {
    build = build,
    onShow = function()
        ns.RequestRoster()
        R.Refresh()
        -- the server answers roster requests at most every ~10s; keep it fresh while open
        if ticker then ticker:Cancel() end
        ticker = C_Timer.NewTicker(15, ns.RequestRoster)
    end,
    onHide = function()
        if ticker then ticker:Cancel() ticker = nil end
    end,
})

ns.On("GUILD_ROSTER_UPDATE", function() R.QueueRefresh() end)
ns.Listen("EVENTS_CHANGED", function() R.QueueRefresh() end)
ns.On("PLAYER_GUILD_UPDATE", function() R.QueueRefresh() end)
