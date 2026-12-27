local _, ns = ...

-- Weekly gold donations to the guild bank.
--   * the amount is set by the guild master (default 10 gold) and shared with the guild;
--   * a donation is recorded by the donor's own addon (exact time) and, when an officer opens
--     the bank, read from the bank's money log (time to the hour, last 25 entries);
--   * the week starts on Monday, 00:00 Kyiv time (UTC+2);
--   * officers and the guild master see a "Внесок" column in the roster; everyone sees whether
--     they have paid this week, and the guild bank window gets a "Тижневий внесок" button.
--
-- Messages:
--   DN^who^amount^t^src   one donation (src "a": the donor's addon, "b": the bank log)
--   DS^amount^rev^by      the weekly amount, set by the guild master
--   DQ^since              "send me donations newer than this"
--   DR^requester          "I am answering him" (so only one officer answers)

local N = {}
ns.Donations = N

local DEFAULT_AMOUNT = 10 * 10000        -- 10 gold, in copper
local WEEK = 7 * 86400
local TZ = 2 * 3600                      -- Kyiv, UTC+2
local KEEP = 365 * 86400                 -- records older than a year are dropped
local SYNC_WINDOW = 12 * WEEK            -- a sync answer covers the last 12 weeks
local SAME_WINDOW = 2 * 3600             -- bank-log times are only good to the hour

local function now() return (GetServerTime and GetServerTime()) or time() end

-- ---------------------------------------------------------------------------
-- storage: ns.db.donate[guild] = { amount, amountRev, amountBy, recs = { {w, a, t, s} } }
-- ---------------------------------------------------------------------------

local function store()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.donate = ns.db.donate or {}
    local s = ns.db.donate[key]
    if not s then
        s = { recs = {} }
        ns.db.donate[key] = s
    end
    s.recs = s.recs or {}
    return s
end

function N.WeekStart(t)
    t = t or now()
    -- 1970-01-05 was a Monday
    local k = math.floor((t + TZ - 4 * 86400) / WEEK)
    return k * WEEK + 4 * 86400 - TZ
end

function N.Amount()
    local s = store()
    return (s and s.amount) or DEFAULT_AMOUNT
end

local function money(copper)
    copper = math.floor(copper or 0)
    local get = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if get then
        local ok, txt = pcall(get, copper)
        if ok and type(txt) == "string" then return txt end
    end
    return ("%dg"):format(math.floor(copper / 10000))
end
N.Money = money

function ns.IAmGM()
    if IsGuildLeader then
        local ok, r = pcall(IsGuildLeader)
        if ok and r then return true end
    end
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex == 0
end

local function isGM(name)
    if ns.SameChar(name, ns.Me()) then return ns.IAmGM() end
    local m = ns.EventsData and ns.EventsData.Member(name)
    return m ~= nil and m.rank == 0
end

local function isOfficer(name)
    return ns.EventsData and ns.EventsData.IsOfficer(name) or false
end

function N.CanSee()
    return ns.EventsData and ns.EventsData.IAmOfficer() or false
end

-- ---------------------------------------------------------------------------
-- records
-- ---------------------------------------------------------------------------

local function changed()
    if ns.Roster and ns.Roster.QueueRefresh then ns.Roster.QueueRefresh() end
    if N.UpdateBankButton then N.UpdateBankButton() end
end

-- an addon record is exact; a bank-log one is good to the hour, so the same donation can come
-- from both: same person, same amount, within two hours = the same donation
local function known(recs, who, amount, t, src)
    for _, r in ipairs(recs) do
        if r.w == who and r.a == amount then
            if r.t == t then return r end
            if (src == "b" or r.s == "b") and math.abs(r.t - t) <= SAME_WINDOW then return r end
        end
    end
    return nil
end

-- add one donation; true when it is new
local function add(who, amount, t, src)
    who = ns.Canon(who)
    amount, t = tonumber(amount), tonumber(t)
    if not who or not amount or amount <= 0 or not t or t <= 0 then return false end
    if t < now() - KEEP or t > now() + 3600 then return false end
    local s = store()
    if not s then return false end
    local r = known(s.recs, who, amount, t, src)
    if r then
        -- the exact time wins over the bank log's guess
        if r.s == "b" and src == "a" then r.t, r.s = t, "a" end
        return false
    end
    s.recs[#s.recs + 1] = { w = who, a = amount, t = t, s = src }
    return true
end

local function prune()
    local s = store()
    if not s then return end
    local limit = now() - KEEP
    for i = #s.recs, 1, -1 do
        if s.recs[i].t < limit then table.remove(s.recs, i) end
    end
end

local function send(r)
    ns.Comm.Send(("DN^%s^%d^%d^%s"):format(r.w, r.a, r.t, r.s or "a"))
end

-- what this member gave: this week, in total, the last one, weeks in a row
function N.Info(name)
    local s = store()
    local key = ns.Canon(name)
    local out = { week = 0, total = 0, count = 0, last = nil, lastAmount = 0, streak = 0, weeks = {} }
    if not s or not key then return out end
    local ws = N.WeekStart()
    for _, r in ipairs(s.recs) do
        if r.w == key then
            out.total = out.total + r.a
            out.count = out.count + 1
            if r.t >= ws then out.week = out.week + r.a end
            if not out.last or r.t > out.last then out.last, out.lastAmount = r.t, r.a end
            local w = N.WeekStart(r.t)
            out.weeks[w] = (out.weeks[w] or 0) + r.a
        end
    end
    -- full weeks in a row, counting back from this one (or the last one, if this one is not paid yet)
    local amount = N.Amount()
    local w = ws
    if (out.weeks[w] or 0) < amount then w = w - WEEK end
    while (out.weeks[w] or 0) >= amount do
        out.streak = out.streak + 1
        w = w - WEEK
    end
    out.paid = out.week >= amount
    return out
end

function N.MyInfo() return N.Info(ns.Me()) end

-- ---------------------------------------------------------------------------
-- the weekly amount (guild master only)
-- ---------------------------------------------------------------------------

function N.SetAmount(copper)
    if not ns.IAmGM() then
        ns.Print("суму тижневого внеску змінює лише гільд-майстер")
        return false
    end
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then return false end
    local s = store()
    if not s then return false end
    s.amount, s.amountRev, s.amountBy = copper, now(), ns.Me()
    ns.Comm.Send(("DS^%d^%d^%s"):format(s.amount, s.amountRev, s.amountBy or ""), "DS")
    changed()
    return true
end

local function shareAmount()
    local s = store()
    if s and s.amount and s.amountRev and s.amountBy then
        ns.Comm.Send(("DS^%d^%d^%s"):format(s.amount, s.amountRev, s.amountBy), "DS")
    end
end

ns.Comm.On("DS", function(sender, p)
    local amount, rev, by = tonumber(p[2]), tonumber(p[3]), p[4]
    if not amount or amount <= 0 or not rev or not by or by == "" then return end
    -- set by the guild master; relayed by him or by an officer
    if not isGM(by) then return end
    if not (ns.SameChar(sender, by) or isOfficer(sender)) then return end
    local s = store()
    if not s or (s.amountRev or 0) >= rev then return end
    s.amount, s.amountRev, s.amountBy = amount, rev, ns.Canon(by)
    changed()
end)

-- ---------------------------------------------------------------------------
-- receiving donations
-- ---------------------------------------------------------------------------

ns.Comm.On("DN", function(sender, p)
    local who, amount, t, src = p[2], p[3], p[4], p[5] or "a"
    -- your own donations you report yourself; what the bank log shows, officers report
    if src == "a" and not ns.SameChar(sender, who) and not isOfficer(sender) then return end
    if src == "b" and not isOfficer(sender) then return end
    if add(who, amount, t, src) then changed() end
end)

-- ---------------------------------------------------------------------------
-- sync on login: ask for what we missed; one officer answers
-- ---------------------------------------------------------------------------

local answering = {}        -- [requester] = true while we wait to answer him
local answered = {}         -- [requester] = GetTime() someone answered him

ns.Comm.On("DR", function(sender, p)
    local who = ns.Canon(p[2])
    if who then answered[who] = GetTime() answering[who] = nil end
end)

ns.Comm.On("DQ", function(sender, p)
    if not N.CanSee() then return end            -- officers answer
    local since = tonumber(p[2]) or 0
    since = math.max(since, now() - SYNC_WINDOW)
    local who = ns.Canon(sender)
    if not who or answering[who] then return end
    if answered[who] and GetTime() - answered[who] < 60 then return end
    answering[who] = true
    -- a random pause: whoever goes first answers, the rest see his DR and stay quiet
    C_Timer.After(1 + math.random() * 5, function()
        if not answering[who] then return end
        answering[who] = nil
        answered[who] = GetTime()
        ns.Comm.Send("DR^" .. who)
        shareAmount()
        local s = store()
        if not s then return end
        for _, r in ipairs(s.recs) do
            if r.t > since then send(r) end
        end
    end)
end)

local asked = false
local function askSync()
    if asked or not ns.IsMember() then return end
    asked = true
    local s = store()
    local latest = 0
    if s then
        for _, r in ipairs(s.recs) do if r.t > latest then latest = r.t end end
    end
    -- a little overlap, so nothing falls between two sessions
    ns.Comm.Send(("DQ^%d"):format(math.max(0, latest - 3600)))
end

ns.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(20, function()
        prune()
        askSync()
        if ns.IAmGM() then shareAmount() end
    end)
end)
ns.Listen("MEMBERSHIP_CHANGED", function() asked = false C_Timer.After(5, askSync) end)

-- ---------------------------------------------------------------------------
-- my own deposits: the bank's money goes up by what mine went down by
-- ---------------------------------------------------------------------------

local bankOpen = false
local bankMoney, myMoney
local myDrop                       -- { amount, at } of my last money drop while the bank is open
local bankRise                     -- { amount, at } of the last rise of the bank's money

local function recordMine(amount)
    local me = ns.Me()
    if not me then return end
    local t = now()
    if add(me, amount, t, "a") then
        send({ w = ns.Canon(me), a = amount, t = t, s = "a" })
        local info = N.MyInfo()
        if info.paid then
            ns.Print(("дякуємо! Внесок %s зараховано, тижневий внесок цього тижня зроблено."):format(money(amount)))
        else
            ns.Print(("дякуємо! Внесок %s зараховано. До тижневої суми лишилось %s.")
                :format(money(amount), money(N.Amount() - info.week)))
        end
        changed()
    end
end

local function match()
    if myDrop and bankRise and myDrop.amount == bankRise.amount and math.abs(myDrop.at - bankRise.at) < 3 then
        local amount = myDrop.amount
        myDrop, bankRise = nil, nil
        recordMine(amount)
    end
end

ns.On("PLAYER_MONEY", function()
    local m = GetMoney()
    if bankOpen and myMoney and m < myMoney then
        myDrop = { amount = myMoney - m, at = GetTime() }
        match()
    end
    myMoney = m
end)

ns.On("GUILDBANK_UPDATE_MONEY", function()
    local m = GetGuildBankMoney and GetGuildBankMoney()
    if type(m) ~= "number" or ns.Secret(m) then return end
    if bankOpen and bankMoney and m > bankMoney then
        bankRise = { amount = m - bankMoney, at = GetTime() }
        match()
    end
    bankMoney = m
end)

-- ---------------------------------------------------------------------------
-- the bank's money log (officers): adds deposits made without the addon
-- ---------------------------------------------------------------------------

local function readBankLog()
    if not (GetNumGuildBankMoneyTransactions and GetGuildBankMoneyTransaction) then return end
    if not N.CanSee() then return end
    local n = GetNumGuildBankMoneyTransactions() or 0
    local t0 = now()
    local new = 0
    for i = 1, n do
        local kind, who, amount, years, months, days, hours = GetGuildBankMoneyTransaction(i)
        if kind == "deposit" and type(who) == "string" and not ns.Secret(who) and type(amount) == "number"
            and (years or 0) == 0 and (months or 0) == 0 then
            -- "N hours ago" is rounded down: the middle of that hour is the best guess
            local t = t0 - ((days or 0) * 24 + (hours or 0)) * 3600 - 1800
            if add(who, amount, t, "b") then
                new = new + 1
                send({ w = ns.Canon(who), a = amount, t = t, s = "b" })
            end
        end
    end
    if new > 0 then changed() end
end

ns.On("GUILDBANKLOG_UPDATE", readBankLog)

-- ---------------------------------------------------------------------------
-- the button in the guild bank window
-- ---------------------------------------------------------------------------

local button

local function bankFrame()
    return _G.GuildBankFrame
end

-- what is left to give this week (the button gives exactly that, once)
local function due()
    local info = N.MyInfo()
    return math.max(0, N.Amount() - info.week), info
end

function N.UpdateBankButton()
    if not button then return end
    local left, info = due()
    if info.paid then
        button:SetText("Тижневий внесок зроблено")
        button:Disable()
    elseif button.pending then
        button:SetText("Вношу…")
        button:Disable()
    else
        button:SetText(("Тижневий внесок (%s)"):format(money(left)))
        button:Enable()
    end
    local glow = not info.paid and not button.pending
    button.glow:SetShown(glow)
    if glow then
        if not button.pulse:IsPlaying() then button.pulse:Play() end
    else
        button.pulse:Stop()
    end
end

-- once a week: only while this week's donation is not made; anything more goes through Deposit
local function deposit()
    if button.pending then return end
    local left, info = due()
    if info.paid or left <= 0 then
        N.UpdateBankButton()
        return
    end
    if not DepositGuildBankMoney then
        ns.Print("гра не дала аддону внести золото. Скористайся кнопкою Deposit у вікні банку.")
        return
    end
    if GetMoney() < left then
        ns.Print(("не вистачає золота: треба %s."):format(money(left)))
        return
    end
    -- no second click until the deposit is seen (or 5 seconds pass)
    button.pending = true
    N.UpdateBankButton()
    C_Timer.After(5, function()
        button.pending = nil
        N.UpdateBankButton()
    end)
    DepositGuildBankMoney(left)
end

-- the button lives on its own, not inside the bank window: bag addons (Baganator,
-- EllesmereUI Bags and others) hide or replace that window. It sits under the window when the
-- window is there; otherwise at its own place on the screen, which Shift+drag moves.
local function place()
    if not button then return end
    button:ClearAllPoints()
    local f = bankFrame()
    if f and f:IsShown() and f:IsVisible() then
        button:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -6, -4)
        button.free = false
        return
    end
    local pos = ns.db.donateButtonPos
    if pos then
        button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        button:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 240)
    end
    button.free = true
end

local function makeButton()
    if button then return end
    button = ns.UI.Button(UIParent, "Тижневий внесок", 210, 24)
    button:SetFrameStrata("HIGH")
    button:SetClampedToScreen(true)
    button:SetMovable(true)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function(self)
        if self.free and IsShiftKeyDown() then self:StartMoving() end
    end)
    button:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        if x and y then ns.db.donateButtonPos = { x = x, y = y } end
    end)
    button:Hide()
    -- a soft pulsing glow while this week's donation is not made yet
    local glow = button:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT", -6, 6)
    glow:SetPoint("BOTTOMRIGHT", 6, -6)
    glow:SetColorTexture(1, 0.75, 0.1, 0.5)
    button.glow = glow
    local ag = glow:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(0.15)
    a:SetToAlpha(0.8)
    a:SetDuration(0.8)
    button.pulse = ag
    button:SetScript("OnClick", deposit)
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript("OnEnter", function(self)
        local left, info = due()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Тижневий внесок у гільд-банк", 1, 0.82, 0)
        GameTooltip:AddLine(("Сума: %s на тиждень (тиждень — з понеділка)"):format(money(N.Amount())), 1, 1, 1)
        if info.paid then
            GameTooltip:AddLine(("Цього тижня внесено: %s — дякуємо!"):format(money(info.week)), 0.3, 1, 0.3)
            GameTooltip:AddLine("Кнопка знову запрацює в понеділок. Більше внести можна кнопкою Deposit.", 0.8, 0.8, 0.8, true)
        elseif info.week > 0 then
            GameTooltip:AddLine(("Цього тижня внесено %s, кнопка внесе решту: %s"):format(money(info.week), money(left)), 1, 0.6, 0.2)
        else
            GameTooltip:AddLine("Цього тижня внесок ще не зроблено", 1, 0.6, 0.2)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Внесок добровільний — ніхто не зобов'язаний його робити. Це лише спосіб підтримати гільдію на спільні потреби, коли є така змога. Дякуємо кожному, хто долучається!", 0.55, 0.85, 1, true)
        if self.free then
            GameTooltip:AddLine("Shift+перетягування — перемістити кнопку", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

-- the bank window opened / closed. The modern client signals it in more than one way
-- (its own event, the interaction manager, the window itself), so all of them lead here
-- and a repeat is harmless.
local function bankOpened()
    if bankOpen then
        if button then place() button:Show() end
        return
    end
    bankOpen = true
    myMoney = GetMoney()
    local m = GetGuildBankMoney and GetGuildBankMoney()
    bankMoney = (type(m) == "number" and not ns.Secret(m)) and m or nil
    if not ns.IsMember() then return end
    makeButton()
    N.UpdateBankButton()
    place()
    button:Show()
    -- a bag addon may hide the bank window a moment later: place the button again then
    C_Timer.After(0.3, function() if bankOpen then place() end end)
    -- officers: read the money log (the answer comes as GUILDBANKLOG_UPDATE)
    if N.CanSee() and QueryGuildBankLog then
        local tabs = (MAX_GUILDBANK_TABS or 8) + 1
        pcall(QueryGuildBankLog, tabs)
    end
end

local function bankClosed()
    bankOpen = false
    myDrop, bankRise = nil, nil
    if button then button:Hide() end
end

local GUILD_BANKER = (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker) or 10

ns.On("GUILDBANKFRAME_OPENED", bankOpened)
ns.On("GUILDBANKFRAME_CLOSED", bankClosed)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, kind)
    if kind == GUILD_BANKER then bankOpened() end
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(_, kind)
    if kind == GUILD_BANKER then bankClosed() end
end)

-- and the window itself: Blizzard_GuildBankUI loads the first time the bank is opened
local hooked = false
local function hookFrame()
    local f = bankFrame()
    if hooked or not f then return end
    hooked = true
    f:HookScript("OnShow", bankOpened)
    -- a bag addon may hide the window while the bank is still open: then the button stays
    f:HookScript("OnHide", function()
        C_Timer.After(0.2, function()
            local PIM = C_PlayerInteractionManager
            if PIM and PIM.IsInteractingWithNpcOfType then
                local ok, still = pcall(PIM.IsInteractingWithNpcOfType, GUILD_BANKER)
                if ok and still then place() return end
                if ok then bankClosed() return end
            end
            bankClosed()
        end)
    end)
    if f:IsShown() then bankOpened() end
end
ns.On("ADDON_LOADED", function(_, name)
    if name == "Blizzard_GuildBankUI" then hookFrame() end
end)
ns.OnLoad(hookFrame)
