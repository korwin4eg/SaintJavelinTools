local _, ns = ...

-- Month grid for the events tab (weeks start on Monday).
local Cal = {}
ns.EventsCalendar = Cal

local MONTHS = { "Січень", "Лютий", "Березень", "Квітень", "Травень", "Червень",
    "Липень", "Серпень", "Вересень", "Жовтень", "Листопад", "Грудень" }
local WEEKDAYS = { "Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Нд" }
Cal.MONTHS = MONTHS
Cal.WEEKDAYS_SHORT = { "Нд", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб" }   -- by os.date wday (1 = Sunday)

local CELL_W, CELL_H = 41, 30

function Cal.DayKey(t)
    return date("%Y-%m-%d", t)
end

local function noon(y, m, d)
    return time({ year = y, month = m, day = d, hour = 12, min = 0, sec = 0 })
end

local function cellOnEnter(cell)
    if not cell.events or #cell.events == 0 then return end
    local D = ns.EventsData
    GameTooltip:SetOwner(cell, "ANCHOR_RIGHT")
    GameTooltip:AddLine(date("%d.%m.%Y", cell.time))
    for _, ev in ipairs(cell.events) do
        local k = D.KIND[ev.kind] or D.KIND.O
        GameTooltip:AddDoubleLine(ev.title, date("%H:%M", ev.start), k.color[1], k.color[2], k.color[3], 1, 1, 1)
    end
    GameTooltip:Show()
end

-- parent: frame to build in; onSelect(dayKey or nil)
function Cal.Create(parent, onSelect)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(CELL_W * 7, 24 + 18 + CELL_H * 6)
    local now = date("*t")
    c.year, c.month = now.year, now.month
    c.selected = nil

    local prev = ns.UI.Button(c)
    prev:SetSize(26, 22)
    prev:SetPoint("TOPLEFT")
    prev:SetText("<")
    local nextB = ns.UI.Button(c)
    nextB:SetSize(26, 22)
    nextB:SetPoint("TOPRIGHT")
    nextB:SetText(">")
    local title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -4)
    c.title = title

    local todayBtn = CreateFrame("Button", nil, c)
    todayBtn:SetAllPoints(title)
    todayBtn:SetScript("OnClick", function()
        local t = date("*t")
        c.year, c.month = t.year, t.month
        c:Update()
    end)
    todayBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Клік — повернутися до поточного місяця", 1, 1, 1)
        GameTooltip:Show()
    end)
    todayBtn:SetScript("OnLeave", GameTooltip_Hide)

    prev:SetScript("OnClick", function()
        c.month = c.month - 1
        if c.month < 1 then c.month, c.year = 12, c.year - 1 end
        c:Update()
    end)
    nextB:SetScript("OnClick", function()
        c.month = c.month + 1
        if c.month > 12 then c.month, c.year = 1, c.year + 1 end
        c:Update()
    end)

    for i, wd in ipairs(WEEKDAYS) do
        local fs = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetSize(CELL_W, 16)
        fs:SetPoint("TOPLEFT", (i - 1) * CELL_W, -26)
        fs:SetText(wd)
        if i >= 6 then fs:SetTextColor(1, 0.55, 0.4) end
    end

    c.cells = {}
    for i = 1, 42 do
        local row, col = math.floor((i - 1) / 7), (i - 1) % 7
        local cell = CreateFrame("Button", nil, c)
        cell:SetSize(CELL_W - 2, CELL_H - 2)
        cell:SetPoint("TOPLEFT", col * CELL_W + 1, -(44 + row * CELL_H))

        cell.bg = cell:CreateTexture(nil, "BACKGROUND")
        cell.bg:SetAllPoints()
        cell.bg:SetColorTexture(1, 1, 1, 0.05)

        cell.sel = cell:CreateTexture(nil, "BORDER")
        cell.sel:SetAllPoints()
        cell.sel:SetColorTexture(0.3, 0.65, 1, 0.35)
        cell.sel:Hide()

        -- gold frame around today
        cell.today = {}
        for _, edge in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
            { "TOPLEFT", "BOTTOMLEFT", 1, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 1, nil } }) do
            local t = cell:CreateTexture(nil, "ARTWORK")
            t:SetColorTexture(1, 0.82, 0, 1)
            t:SetPoint(edge[1])
            t:SetPoint(edge[2])
            -- 2 px and no pixel snapping: a 1 px line at a scaled, fractional position can vanish
            if edge[3] then t:SetWidth(2) else t:SetHeight(2) end
            if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) t:SetTexelSnappingBias(0) end
            t:Hide()
            cell.today[#cell.today + 1] = t
        end

        local hl = cell:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.12)

        cell.num = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell.num:SetPoint("TOPLEFT", 3, -2)

        cell.dots = {}
        for d = 1, 3 do
            local dot = cell:CreateTexture(nil, "OVERLAY")
            dot:SetSize(7, 7)
            dot:SetPoint("BOTTOMRIGHT", -3 - (d - 1) * 9, 3)
            dot:Hide()
            cell.dots[d] = dot
        end
        cell.more = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell.more:SetPoint("BOTTOMLEFT", 3, 2)

        cell:SetScript("OnClick", function(self)
            if c.selected == self.key then c.selected = nil else c.selected = self.key end
            if self.outside then
                local t = date("*t", self.time)
                c.year, c.month = t.year, t.month
            end
            c:Update()
            if onSelect then onSelect(c.selected) end
        end)
        cell:SetScript("OnEnter", cellOnEnter)
        cell:SetScript("OnLeave", GameTooltip_Hide)
        c.cells[i] = cell
    end

    function c:Update()
        self.title:SetText(("%s %d"):format(MONTHS[self.month], self.year))
        local first = noon(self.year, self.month, 1)
        local wday = date("*t", first).wday                -- 1 = Sunday
        local lead = (wday + 5) % 7                         -- days shown before the 1st
        local todayKey = Cal.DayKey(time())

        local byDay = {}
        for _, ev in ipairs(ns.EventsData.List()) do
            local k = Cal.DayKey(ev.start)
            byDay[k] = byDay[k] or {}
            table.insert(byDay[k], ev)
        end

        for i, cell in ipairs(self.cells) do
            local t = noon(self.year, self.month, i - lead)   -- time() normalises out-of-range days
            local d = date("*t", t)
            cell.time, cell.key = t, Cal.DayKey(t)
            cell.outside = d.month ~= self.month
            cell.num:SetText(d.day)
            local weekend = (i - 1) % 7 >= 5
            if cell.outside then
                cell.num:SetTextColor(0.4, 0.4, 0.4)
            elseif weekend then
                cell.num:SetTextColor(1, 0.6, 0.45)
            else
                cell.num:SetTextColor(1, 1, 1)
            end
            cell.bg:SetColorTexture(1, 1, 1, cell.outside and 0.02 or 0.06)
            for _, tex in ipairs(cell.today) do tex:SetShown(cell.key == todayKey) end
            cell.sel:SetShown(cell.key == self.selected)

            local evs = byDay[cell.key] or {}
            cell.events = evs
            for n, dot in ipairs(cell.dots) do
                local ev = evs[n]
                if ev then
                    local col = (ns.EventsData.KIND[ev.kind] or ns.EventsData.KIND.O).color
                    dot:SetColorTexture(col[1], col[2], col[3], 1)
                    dot:Show()
                else
                    dot:Hide()
                end
            end
            cell.more:SetText(#evs > 3 and ("+" .. (#evs - 3)) or "")
        end
    end

    function c:Select(key)
        self.selected = key
        if key then
            local y, m = key:match("^(%d+)-(%d+)")
            self.year, self.month = tonumber(y), tonumber(m)
        end
        self:Update()
    end

    return c
end
