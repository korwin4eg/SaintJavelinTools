local _, ns = ...

local WIDTH, HEIGHT = 1000, 600         -- default size
local MIN_W, MIN_H = 880, 520
local MAX_W, MAX_H = 1600, 1100
local TABS = {
    { key = "home",   label = "Головна",       icon = "Interface\\AddOns\\SaintJavelinTools\\Textures\\Emblem" },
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

-- the tab number of a page by its key ("chat", "events"...), so callers don't depend on the order
function ns.TabIndex(key)
    for i, def in ipairs(TABS) do
        if def.key == key then return i end
    end
end

-- unread counter on a tab icon (index: number or key)
function ns.SetTabBadge(index, count)
    if type(index) == "string" then index = ns.TabIndex(index) end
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

-- ---------------------------------------------------------------------------
-- not in the guild: only a "join the guild" panel
-- ---------------------------------------------------------------------------

local function joinMessage()
    local name = ns.Me() or UnitName("player") or ""
    local level = UnitLevel("player") or 0
    local class = UnitClass("player") or ""
    return ("Привіт! Хочу вступити до гільдії %s. %s, %d рівень, %s."):format(ns.GUILD_NAME, name, level, class)
end

-- ---------------------------------------------------------------------------
-- finding who to ask: /who for the guild's online members, then their addon names the guild
-- master and officers online; the join message goes to each of them
-- ---------------------------------------------------------------------------

local whoPending           -- callback(list of guild members online) while our /who is out
local whoFriendsShown
local whoChat             -- guild members from /who lines in the chat

local function sendChat(text, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then send(text, "WHISPER", nil, target) end
end

-- whisper someone and tell whether it went through: the game answers an undeliverable
-- whisper with a system line ("No player named ... is currently playing.")
local notFound
local function notFoundPattern()
    if notFound == nil then
        local fmt = ERR_CHAT_PLAYER_NOT_FOUND_S
        notFound = type(fmt) == "string" and ("^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$") or false
    end
    return notFound
end
local watching           -- { name, cb } while a checked whisper waits
ns.On("CHAT_MSG_SYSTEM", function(_, msg)
    local w = watching
    if not w or type(msg) ~= "string" or ns.Secret(msg) then return end
    local pat = notFoundPattern()
    local who = pat and msg:match(pat)
    if who and (ns.SameChar(who, w.name) or ns.FirstName(who) == ns.FirstName(w.name)) then
        watching = nil
        w.cb(false)
    end
end)
function ns.WhisperChecked(name, text, cb)
    watching = { name = name, cb = cb }
    sendChat(text, name)
    C_Timer.After(2, function()
        if watching and watching.cb == cb then
            watching = nil
            cb(true)
        end
    end)
end

local function readWho()
    local out = {}
    local F = C_FriendList
    local n = (F and F.GetNumWhoResults and F.GetNumWhoResults()) or (GetNumWhoResults and GetNumWhoResults()) or 0
    for i = 1, n do
        local name, guild
        if F and F.GetWhoInfo then
            local info = F.GetWhoInfo(i)
            if type(info) == "table" then name, guild = info.fullName, info.fullGuildName end
        elseif GetWhoInfo then
            name, guild = GetWhoInfo(i)
        end
        if type(name) == "string" and not ns.Secret(name) and type(guild) == "string"
            and guild:lower() == ns.GUILD_NAME:lower() and not ns.SameChar(name, ns.Me()) then
            out[#out + 1] = name
        end
    end
    return out
end

ns.On("WHO_LIST_UPDATE", function()
    if whoPending then ns.Comm.JoinLog("WHO_LIST_UPDATE") end
    if not whoPending then return end
    local cb = whoPending
    whoPending = nil
    -- our search should not leave the social window open
    if FriendsFrame and FriendsFrame:IsShown() and not whoFriendsShown and not InCombatLockdown() then
        pcall(HideUIPanel, FriendsFrame)
    end
    cb(readWho())
end)

-- the /who itself is sent by the secure join button (a macro): the modern client blocks SendWho
-- from addon code even on a click. Here we only wait for its answer.
local WHO_QUERY = ('g-"%s"'):format(ns.GUILD_NAME)
local function findGuildOnline(cb)
    local F = C_FriendList
    whoFriendsShown = FriendsFrame and FriendsFrame:IsShown()
    whoPending = cb
    whoChat = {}
    if F and F.SetWhoToUi then pcall(F.SetWhoToUi, true) elseif SetWhoToUI then pcall(SetWhoToUI, 1) end
    ns.Comm.JoinLog("/who sent by the button: " .. WHO_QUERY)
    C_Timer.After(8, function()
        if whoPending == cb then
            whoPending = nil
            local okN, n1, n2 = pcall(F and F.GetNumWhoResults or GetNumWhoResults)
            ns.Comm.JoinLog(("/who timed out: results now %s/%s, system lines %d")
                :format(tostring(okN and n1), tostring(okN and n2), whoChat and whoChat.lines or 0))
            -- the list may be there without the event
            local list = readWho()
            if okN and (n1 or 0) > 0 then cb(list)
            elseif whoChat and whoChat.done then cb(whoChat)
            else cb(nil) end
        end
    end)
end

-- the same answer as chat lines: "[Name]: Level 60 Human Warrior <Saint Javelin> - Zone", then "N players total"
ns.On("CHAT_MSG_SYSTEM", function(_, msg)
    if not whoPending or not whoChat or type(msg) ~= "string" or ns.Secret(msg) then return end
    whoChat.lines = (whoChat.lines or 0) + 1
    if whoChat.lines <= 6 then ns.Comm.JoinLog("system line: " .. msg:gsub("|", "!")) end
    local name = msg:match("|Hplayer:([^|:]+)")
    if name and msg:find("<" .. ns.GUILD_NAME .. ">", 1, true) then
        if not ns.SameChar(name, ns.Me()) then whoChat[#whoChat + 1] = name end
        return
    end
    if msg:find("^%d+ players? total") or msg:find("^%d+ player total") then
        whoChat.done = true
        local cb = whoPending
        whoPending = nil
        local out = {}
        for i, n in ipairs(whoChat) do out[i] = n end
        cb(out)
    end
end)

-- the whole request; done(text for the panel)
local function requestJoin(done)
    findGuildOnline(function(online)
        local log = ns.Comm.JoinLog
        if not online then
            -- without /who we can still try the guild master directly
            log("/who: no answer from the game, whispering the guild master directly")
            ns.WhisperChecked(ns.RECRUITER, joinMessage(), function(delivered)
                if delivered then
                    log("guild master: delivered")
                    done("Повідомлення надіслано гільд-майстру |cffffd100" .. ns.Short(ns.RECRUITER) .. "|r. Чекай на відповідь у грі.")
                else
                    log("guild master: not delivered")
                    done("|cffff6060Гра не відповіла на пошук гравців (/who), а гільд-майстра зараз немає в грі. Спробуй ще раз за хвилину або напиши в наш Discord.|r")
                end
            end)
            return
        end
        log("/who: " .. #online .. " online in the guild: " .. table.concat(online, ", "))
        if #online == 0 then
            done("|cffff6060На жаль, зараз нікого з гільдії немає онлайн. Спробуй пізніше.|r")
            return
        end
        -- 1. the guild master first: if /who shows him, whisper him and make sure it arrived
        local gm
        for _, n in ipairs(online) do
            if ns.SameChar(n, ns.RECRUITER) then gm = n break end
        end
        local function askOfficers()
            -- 2. otherwise the officers online, named by a guild member's addon
            for i = #online, 2, -1 do local j = math.random(i) online[i], online[j] = online[j], online[i] end
            ns.Comm.AskOfficers(online, function(officers, replies)
                local stats = ("|cff8c8c8c(у гільдії онлайн: %d, відповіли аддони: %d)|r"):format(#online, replies or 0)
                if officers and #officers > 0 then
                    local sent = {}
                    for i = 1, math.min(#officers, 6) do
                        sendChat(joinMessage(), officers[i])
                        sent[#sent + 1] = "|cffffd100" .. ns.Short(officers[i]) .. "|r"
                    end
                    log("sent the join message to " .. table.concat(officers, ", "))
                    done("Повідомлення надіслано: " .. table.concat(sent, ", ") .. ". Чекай на відповідь у грі.\n" .. stats)
                elseif officers then
                    log("replies: no officers online")
                    done("|cffff6060На жаль, зараз нікого з офіцерів гільдії немає онлайн. Спробуй пізніше.|r\n" .. stats)
                else
                    log("nobody answered")
                    done("|cffff6060Ніхто з гільдії не відповів на запит аддона. Спробуй пізніше або напиши в наш Discord.|r\n" .. stats)
                end
            end)
        end
        if gm then
            log("guild master online: " .. gm .. ", whispering")
            ns.WhisperChecked(gm, joinMessage(), function(delivered)
                if delivered then
                    log("guild master: delivered")
                    done("Повідомлення надіслано гільд-майстру |cffffd100" .. ns.Short(gm) .. "|r. Чекай на відповідь у грі.")
                else
                    log("guild master: not delivered, asking for officers")
                    askOfficers()
                end
            end)
        else
            log("guild master not online, asking for officers")
            askOfficers()
        end
    end)
end

local function buildJoinPanel(f)
    local p = CreateFrame("Frame", nil, f.content)
    p:SetAllPoints()
    p:Hide()

    local box = CreateFrame("Frame", nil, p)
    box:SetSize(460, 330)
    box:SetPoint("CENTER", 0, 10)

    local logo = box:CreateTexture(nil, "ARTWORK")
    logo:SetSize(120, 120)
    logo:SetPoint("TOP", 0, 0)
    if ns.Emblem and ns.Emblem.PATH then logo:SetTexture(ns.Emblem.PATH) else logo:SetTexture(ns.ICON) end

    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    title:SetPoint("TOP", logo, "BOTTOM", 0, -14)
    title:SetText(ns.GUILD_NAME)

    local text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOP", title, "BOTTOM", 0, -12)
    text:SetWidth(440)
    text:SetJustifyH("CENTER")
    text:SetSpacing(3)
    p.text = text

    -- a secure macro button: the game lets only it send the /who; our part runs just before it.
    -- Protected frames may not hang on text, so it sits at a fixed place in the box.
    local btn = ns.UI.Button(box, "Хочу вступити до гільдії", 240, 30, nil, "SecureActionButtonTemplate")
    btn:SetPoint("TOP", box, "TOP", 0, -252)
    btn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "/who " .. WHO_QUERY)
    btn:HookScript("PreClick", function(self, button, down)
        -- the action runs once, on the press or the release as the game is set; so do we
        local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
        if (down and true or false) ~= (useDown and true or false) then return end
        if self.busy then return end
        self.busy = true
        p.note:SetText("Шукаю, хто з гільдії зараз онлайн…")
        requestJoin(function(text)
            p.note:SetText(text)
            -- no new search for 30 seconds: the macro is switched off meanwhile
            if not InCombatLockdown() then self:SetAttribute("type", nil) self:Disable() end
            C_Timer.After(30, function()
                self.busy = false
                if not InCombatLockdown() then self:SetAttribute("type", "macro") self:Enable() end
            end)
        end)
    end)
    btn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Приватне повідомлення гільд-майстру та офіцерам, які зараз онлайн")
        GameTooltip:AddLine(joinMessage(), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    btn:HookScript("OnLeave", GameTooltip_Hide)
    p.button = btn

    local note = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    note:SetPoint("TOP", btn, "BOTTOM", 0, -10)
    note:SetWidth(440)
    note:SetJustifyH("CENTER")
    p.note = note
    return p
end

-- show the pages for members and the join panel for everyone else
function ns.ApplyGate()
    local f = ns.frame
    if not f then return end
    local member = ns.IsMember()
    for _, tab in ipairs(f.Tabs) do tab:SetShown(member) end
    f.refresh:SetShown(member)
    if f.scaleBox then f.scaleBox:SetShown(member) end
    if member then
        f.join:Hide()
        return true
    end
    for _, page in pairs(f.pages) do page:Hide() end
    local other = ns.MyGuildName()
    if other then
        f.join.text:SetText(("Цей аддон працює лише для гільдії %s.\n\nЗараз ти в гільдії |cffffd100%s|r. " ..
            "Щоб вступити до %s, спершу треба вийти з неї."):format(ns.GUILD_NAME, other, ns.GUILD_NAME))
    else
        f.join.text:SetText(("Цей аддон працює лише для гільдії %s.\n\n" ..
            "Хочеш до нас? Натисни кнопку, і гільд-майстер та офіцери, які зараз онлайн, отримають від тебе приватне повідомлення.\n\n" ..
            "Або заходь у наш Discord — кнопка вгорі вікна."):format(ns.GUILD_NAME))
    end
    if f.SetTitle then f:SetTitle(ns.TITLE) elseif f.TitleText then f.TitleText:SetText(ns.TITLE) end
    f.join:Show()
    return false
end

ns.Listen("MEMBERSHIP_CHANGED", function()
    if ns.frame and ns.frame:IsShown() then ns.Show(ns.db.tab) end
end)

function ns.SelectTab(index)
    local f = ns.CreateMainFrame()
    if not ns.ApplyGate() then return end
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

    -- the guild's Discord: the game cannot open links, so the link is shown ready to copy
    local discord = ns.UI.Button(f.TitleBar, "|cff8c9effDiscord|r", 76, 20)
    discord:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
    discord:SetScript("OnClick", function()
        if ns.RecipesUI and ns.RecipesUI.ShowURL then
            ns.RecipesUI.ShowURL(ns.DISCORD_URL, nil, "Discord гільдії " .. ns.GUILD_NAME)
        else
            ns.Print("Discord гільдії: " .. ns.DISCORD_URL)
        end
    end)
    discord:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Discord гільдії " .. ns.GUILD_NAME)
        GameTooltip:AddLine(ns.DISCORD_URL, 1, 1, 1)
        GameTooltip:AddLine("Натисни, скопіюй посилання (Ctrl+C) і відкрий у браузері", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    discord:SetScript("OnLeave", GameTooltip_Hide)
    f.discord = discord
    refresh:SetScript("OnClick", function() ns.RefreshAll() end)
    refresh:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Оновити дані без /reload")
        GameTooltip:AddLine("Склад гільдії, події й записи, спеки, рецепти (і з FojjiCore).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    refresh:SetScript("OnLeave", GameTooltip_Hide)
    f.refresh = refresh

    -- scale of the addon's windows (title bar, left of "Оновити")
    local scaleBox = CreateFrame("Frame", nil, f.TitleBar)
    scaleBox:SetSize(220, 20)
    scaleBox:SetPoint("RIGHT", f.discord, "LEFT", -12, 0)
    local scaleLabel = scaleBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scaleLabel:SetPoint("LEFT", 0, 0)
    scaleLabel:SetText("Масштаб")
    scaleLabel:SetTextColor(0.62, 0.64, 0.68)
    local scaleValue = scaleBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    scaleValue:SetPoint("RIGHT", 0, 0)
    scaleValue:SetWidth(38)
    scaleValue:SetJustifyH("RIGHT")
    local slider = ns.UI.Slider(scaleBox, 110, ns.UI.SCALE_MIN, ns.UI.SCALE_MAX, ns.UI.SCALE_STEP)
    slider:SetPoint("RIGHT", scaleValue, "LEFT", -8, 0)
    slider.default = 1
    local function showValue(v) scaleValue:SetText(("%d%%"):format(math.floor(v * 100 + 0.5))) end
    slider:SetValue(ns.UI.Scale())
    showValue(ns.UI.Scale())
    slider:HookScript("OnValueChanged", function(self, v) showValue(v) end)
    -- applied when the handle is let go: the slider itself scales with the window
    function slider:OnCommit(v)
        if math.abs(v - ns.UI.Scale()) > 0.001 then ns.UI.SetScale(v) end
    end
    slider:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Масштаб вікон аддону")
        GameTooltip:AddLine("Тягни або крути коліщатко миші", 1, 1, 1)
        GameTooltip:AddLine("ПКМ — 100%", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    slider:HookScript("OnLeave", GameTooltip_Hide)
    ns.Listen("SCALE_CHANGED", function(v)
        if math.abs(slider:GetValue() - v) > 0.001 then slider:SetValue(v) end
        showValue(v)
    end)
    f.scaleBox = scaleBox

    f.pages = {}
    for i in ipairs(TABS) do
        local page = CreateFrame("Frame", nil, content)
        page:SetAllPoints()
        page:Hide()
        f.pages[i] = page
        local def = ns.pages[i]
        if def then
            -- one page failing to build must not take the whole window down
            if def.build then
                local ok, err = pcall(def.build, page)
                if not ok then geterrorhandler()(err) end
            end
            if def.onShow then page:SetScript("OnShow", def.onShow) end
            if def.onHide then page:SetScript("OnHide", def.onHide) end
        end
    end

    f.join = buildJoinPanel(f)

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
    -- the window opens on the dashboard
    ns.SelectTab(index or 1)
end

function ns.Toggle()
    local f = ns.CreateMainFrame()
    if f:IsShown() then f:Hide() else ns.Show() end
end

-- the game refusing our /who (it needs a click) shows up here
for _, ev in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    ns.On(ev, function(event, addon, func)
        if whoPending and ns.Comm and ns.Comm.JoinLog then
            ns.Comm.JoinLog(("%s: %s %s"):format(event, tostring(addon), tostring(func)))
        end
    end)
end
