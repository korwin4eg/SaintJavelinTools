local _, ns = ...

-- Settings tab: simple on/off switches.
local OPTIONS = {
    { header = "Карта" },
    { key = "showMap", label = "Показувати гільдійців на карті світу",
      hint = "Точки кольору класу для тих, у кого стоїть Saint Javelin Tools і хто ділиться позицією.",
      onChange = function() if ns.Map then ns.Map.Refresh() end end },
    { key = "shareMap", label = "Ділитися своєю позицією з гільдією",
      hint = "Раз на ~10 секунд аддон тихо надсилає гільдії, де ти. У підземеллях і рейдах — ніколи.",
      onChange = function() if ns.Map then ns.Map.Share(true) end end },
    { header = "Події" },
    { key = "remind", label = "Нагадувати про події за годину до початку",
      hint = "Повідомлення по центру екрана зі звуком." },
    { header = "Інше" },
    { label = "Кнопка біля мінікарти",
      get = function() return not ns.db.minimap.hide end,
      set = function(v) ns.db.minimap.hide = not v if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end end },
    { label = "Кнопка \"Рейд-чек\" вгорі екрана, коли я рейд-лідер",
      hint = "Також Ctrl+клік по кнопці біля мінікарти або /sjt raid.",
      get = function() return ns.db.raidButton ~= false end,
      set = function(v) ns.db.raidButton = v if ns.RaidCheck then ns.RaidCheck.UpdateButton() end end },
    { label = "Вікно розролювання луту",
      hint = "Відкривається в усіх з аддоном, коли рейд-лідер або Master Looter відкриває лут з боса. Лише Epic і вище. Також /sjt loot.",
      get = function() return ns.db.lootRoll ~= false end,
      set = function(v) ns.db.lootRoll = v end },
}

local function build(p)
    local y = -6
    p.checks = {}
    for _, opt in ipairs(OPTIONS) do
        if opt.header then
            local h = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            h:SetPoint("TOPLEFT", 10, y - 6)
            h:SetText(opt.header)
            y = y - 34
        else
            local cb = ns.UI.Check(p)
            cb:SetSize(18, 18)
            cb:SetPoint("TOPLEFT", 16, y)
            if cb.Text then cb.Text:SetText("") end
            if cb.text then cb.text:SetText("") end
            local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
            label:SetText(opt.label)
            cb.opt = opt
            cb:SetScript("OnClick", function(self)
                local v = self:GetChecked() and true or false
                if self.opt.set then self.opt.set(v) else ns.db[self.opt.key] = v end
                if self.opt.onChange then self.opt.onChange(v) end
            end)
            p.checks[#p.checks + 1] = cb
            y = y - 26
            if opt.hint then
                local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                hint:SetPoint("TOPLEFT", 50, y + 2)
                -- the left column only: the right one has the event ranks
                hint:SetWidth(400)
                hint:SetJustifyH("LEFT")
                hint:SetWordWrap(true)
                hint:SetText(opt.hint)
                y = y - math.max(16, math.ceil(hint:GetStringHeight() or 16) + 4)
            end
            y = y - 6
        end
    end

    -- weekly donation: the guild master sets the amount, everyone sees it
    local h = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    h:SetPoint("TOPLEFT", 10, y - 6)
    h:SetText("Тижневий внесок у гільд-банк")
    y = y - 34
    local info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    info:SetPoint("TOPLEFT", 20, y)
    p.donateInfo = info
    local gm = CreateFrame("Frame", nil, p)
    gm:SetPoint("TOPLEFT", 20, y - 22)
    gm:SetSize(400, 26)
    local label = gm:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", 0, 0)
    label:SetText("Сума на тиждень, золота:")
    local edit = ns.UI.Edit(gm, 70, 22)
    edit:SetPoint("LEFT", label, "RIGHT", 10, 0)
    edit:SetNumeric(true)
    edit:SetMaxLetters(6)
    local save = ns.UI.Button(gm, "Зберегти", 100, 22)
    save:SetPoint("LEFT", edit, "RIGHT", 10, 0)
    local function apply()
        local g = tonumber(edit:GetText())
        if not g or g <= 0 then ns.Print("вкажи суму в золоті, більше нуля") return end
        if ns.Donations.SetAmount(g * 10000) then
            ns.Print(("тижневий внесок тепер %s"):format(ns.Donations.Money(g * 10000)))
            edit:ClearFocus()
            p.updateDonate()
        end
    end
    save:SetScript("OnClick", apply)
    edit:SetScript("OnEnterPressed", apply)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    p.donateEdit, p.donateGM = edit, gm
    function p.updateDonate()
        local DN = ns.Donations
        if not DN then return end
        local amount = DN.Amount()
        if ns.IAmGM() then
            info:SetText(("Зараз: %s на тиждень. Тиждень починається з понеділка."):format(DN.Money(amount)))
            gm:Show()
            if not edit:HasFocus() then edit:SetText(tostring(math.floor(amount / 10000))) end
        else
            info:SetText(("%s на тиждень (суму задає гільд-майстер). Тиждень починається з понеділка."):format(DN.Money(amount)))
            gm:Hide()
        end
    end

    -- which ranks may create events: a checkbox per guild rank, the guild master ticks them
    local col = CreateFrame("Frame", nil, p)
    col:SetPoint("TOPLEFT", 480, -6)
    col:SetSize(360, 400)
    local rh = col:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    rh:SetPoint("TOPLEFT", 0, -6)
    rh:SetText("Хто може створювати події")
    local rinfo = col:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rinfo:SetPoint("TOPLEFT", 0, -30)
    rinfo:SetWidth(350)
    rinfo:SetJustifyH("LEFT")
    p.rankBoxes = {}
    local function rankBox(i)
        local cb = p.rankBoxes[i]
        if cb then return cb end
        cb = ns.UI.Check(col)
        cb:SetSize(18, 18)
        cb:SetPoint("TOPLEFT", 6, -64 - (i - 1) * 24)
        if cb.Text then cb.Text:SetText("") end
        if cb.text then cb.text:SetText("") end
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        cb:SetScript("OnClick", function()
            local list = {}
            for idx, b in ipairs(p.rankBoxes) do
                if b:IsShown() and b:GetChecked() then list[#list + 1] = idx - 1 end
            end
            if ns.EventsData.SetEventRanks(list) then p.updateRanks() end
        end)
        p.rankBoxes[i] = cb
        return cb
    end
    function p.updateRanks()
        local D = ns.EventsData
        if not D then return end
        local n = (GuildControlGetNumRanks and GuildControlGetNumRanks()) or 0
        local _, _, myRank = GetGuildInfo("player")
        local gm = myRank == 0
        local custom = D.EventRanks() ~= nil
        if gm then
            rinfo:SetText(custom and "Познач звання, які можуть створювати, редагувати, видаляти й оголошувати події. Гільд-майстер може завжди."
                or "Зараз — офіцерські звання (з правом писати в офіцерський чат). Познач потрібні звання, щоб задати самому.")
        else
            rinfo:SetText("Звання, які можуть створювати події (задає гільд-майстер):")
        end
        for i = 1, n do
            local cb = rankBox(i)
            local name = GuildControlGetRankName and GuildControlGetRankName(i) or ("Звання " .. i)
            cb.label:SetText(name)
            cb:SetChecked(D.RankCanManage(i - 1))
            cb:SetEnabled(gm and i > 1)
            cb.label:SetTextColor(1, 1, 1)
            if not gm or i == 1 then cb.label:SetTextColor(0.7, 0.7, 0.7) end
            cb:Show()
        end
        for i = n + 1, #p.rankBoxes do p.rankBoxes[i]:Hide() end
    end
    -- auto-invite, below the ranks (a guild has at most 10)
    local ai = CreateFrame("Frame", nil, p)
    ai:SetPoint("TOPLEFT", 480, -6 - 64 - 10 * 24 - 16)
    ai:SetSize(360, 110)
    local ah = ai:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ah:SetPoint("TOPLEFT", 0, 0)
    ah:SetText("Автоінвайт")
    local acb = ns.UI.Check(ai)
    acb:SetSize(18, 18)
    acb:SetPoint("TOPLEFT", 6, -30)
    if acb.Text then acb.Text:SetText("") end
    if acb.text then acb.text:SetText("") end
    local al = acb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    al:SetPoint("LEFT", acb, "RIGHT", 4, 0)
    al:SetText("Запрошувати в групу за словом:")
    local aedit = ns.UI.Edit(ai, 80, 22)
    aedit:SetPoint("LEFT", al, "RIGHT", 10, 0)
    aedit:SetMaxLetters(24)
    local function saveWord(self)
        local w = self:GetText()
        if w:match("^%s*$") then w = ns.AUTO_INVITE_WORD end
        ns.db.autoInviteWord = w
        self:SetText(w)
        self:ClearFocus()
    end
    aedit:SetScript("OnEnterPressed", saveWord)
    aedit:SetScript("OnEditFocusLost", function(self) ns.db.autoInviteWord = self:GetText() ~= "" and self:GetText() or ns.AUTO_INVITE_WORD end)
    aedit:SetScript("OnEscapePressed", function(self) self:SetText(ns.AutoInviteWord()) self:ClearFocus() end)
    acb:SetScript("OnClick", function(self)
        ns.db.autoInvite = self:GetChecked() and true or false
        if ns.db.autoInvite then aedit:Enable() else aedit:Disable() end
    end)
    local ahint = ai:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ahint:SetPoint("TOPLEFT", 30, -54)
    ahint:SetWidth(330)
    ahint:SetJustifyH("LEFT")
    ahint:SetWordWrap(true)
    ahint:SetText("Хто напише це слово тобі в шепіт або в гільд-чат, отримає запрошення в паті чи рейд. "
        .. "Працює, коли ти не в групі або лідер чи помічник; повна паті сама стає рейдом. За замовчуванням +++.")
    function p.updateAutoInvite()
        local on = ns.db.autoInvite ~= false
        acb:SetChecked(on)
        if on then aedit:Enable() else aedit:Disable() end
        if not aedit:HasFocus() then aedit:SetText(ns.AutoInviteWord()) end
    end

    ns.Listen("EVENTS_CHANGED", function() if p:IsVisible() then p.updateRanks() end end)
    ns.On("GUILD_RANKS_UPDATE", function() if p:IsVisible() then p.updateRanks() end end)

    local version = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", 10, 6)
    local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("SaintJavelinTools", "Version"))
        or (GetAddOnMetadata and GetAddOnMetadata("SaintJavelinTools", "Version")) or "?"
    version:SetText("Saint Javelin Tools " .. v .. "  —  /sjt відкриває вікно")
end

ns.RegisterPage(6, {
    build = build,
    onShow = function(p)
        if p.updateDonate then p.updateDonate() end
        if p.updateRanks then p.updateRanks() end
        if p.updateAutoInvite then p.updateAutoInvite() end
        for _, cb in ipairs(p.checks) do
            local opt = cb.opt
            if opt.get then cb:SetChecked(opt.get()) else cb:SetChecked(ns.db[opt.key] ~= false) end
        end
    end,
})
