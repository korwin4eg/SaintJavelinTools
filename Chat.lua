local _, ns = ...

local C = {}
ns.Chat = C

local EVENTS = {
    CHAT_MSG_GUILD = "GUILD",
    CHAT_MSG_OFFICER = "OFFICER",
    CHAT_MSG_GUILD_ACHIEVEMENT = "GUILD_ACHIEVEMENT",
}

local page, unread = nil, 0

-- ---------------------------------------------------------------------------
-- history storage (per guild, shared by all characters in it)
-- ---------------------------------------------------------------------------

local function guildKey() return ns.GuildKey() end

local function history()
    local key = guildKey()
    if not key then return nil end
    ns.db.chat[key] = ns.db.chat[key] or {}
    return ns.db.chat[key]
end

-- ---------------------------------------------------------------------------
-- formatting
-- ---------------------------------------------------------------------------

local function typeColor(chatType)
    local info = ChatTypeInfo and ChatTypeInfo[chatType]
    if info then return info.r, info.g, info.b end
    if chatType == "OFFICER" then return 0.25, 0.75, 0.25 end
    return 0.25, 1, 0.25
end

local function playerLink(target, shown, classFile)
    return ("|Hplayer:%s|h[%s]|h"):format(target, ns.ColorName(ns.Short(shown), classFile))
end

local function formatEntry(e)
    local link = playerLink(e.raw or e.a, e.a, e.c)
    local body
    if e.ch == "GUILD_ACHIEVEMENT" then
        -- the text is a pattern like "%s has earned the achievement [X]!"
        local ok, s = pcall(string.format, e.m, link)
        body = ok and s or (link .. " " .. e.m)
    elseif e.ch == "OFFICER" then
        body = "[Офіцер] " .. link .. ": " .. e.m
    else
        body = link .. ": " .. e.m
    end
    return "|cff7f7f7f" .. date("%H:%M", e.t) .. "|r " .. body, typeColor(e.ch)
end

local lastDay
local function addEntry(e)
    if not page then return end
    local day = date("%d.%m.%Y", e.t)
    if day ~= lastDay then
        page.messages:AddMessage("— " .. day .. " —", 0.5, 0.5, 0.5)
        lastDay = day
    end
    page.messages:AddMessage(formatEntry(e))
end

local function replay()
    if not page then return end
    page.messages:Clear()
    lastDay = nil
    local h = history()
    if not h or #h == 0 then
        page.messages:AddMessage("Тут з'являтимуться повідомлення гільд-чату. Історія зберігається між сесіями.", 0.6, 0.6, 0.6)
        return
    end
    for _, e in ipairs(h) do addEntry(e) end
end

-- ---------------------------------------------------------------------------
-- incoming messages
-- ---------------------------------------------------------------------------

local function classFromGUID(guid)
    if type(guid) ~= "string" or ns.Secret(guid) or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, classFile = pcall(GetPlayerInfoByGUID, guid)
    if ok and type(classFile) == "string" then return classFile end
    return nil
end

local function onMessage(event, text, author, _, _, _, _, _, _, _, _, _, guid)
    local chatType = EVENTS[event]
    if not chatType or not ns.IsMember() then return end

    if ns.Secret(text) or ns.Secret(author) then
        -- the game hides some chat during boss fights; it cannot be stored, but it can be shown
        if page then pcall(page.messages.AddMessage, page.messages, text, typeColor(chatType)) end
        return
    end
    if type(text) ~= "string" or type(author) ~= "string" then return end

    local e = { t = time(), ch = chatType, a = ns.Canon(author) or author, raw = author, c = classFromGUID(guid), m = text }

    local h = history()
    if h then
        h[#h + 1] = e
        local max = ns.db.chatMax or 300
        while #h > max do table.remove(h, 1) end
    end

    addEntry(e)

    if not (page and page:IsVisible()) then
        unread = unread + 1
        ns.SetTabBadge("chat", unread)
    end
end

for event in pairs(EVENTS) do ns.On(event, onMessage) end

-- when guild info arrives after login the history key may change
ns.On("PLAYER_GUILD_UPDATE", function() if page then replay() end end)

-- ---------------------------------------------------------------------------
-- sending
-- ---------------------------------------------------------------------------

local function send(box)
    local text = (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then
        box:ClearFocus()
        return
    end
    local chatType = "GUILD"
    -- "/o text" (or Cyrillic "/о") goes to the officer channel
    local officer = text:match("^/o%s+(.+)$") or text:match("^/о%s+(.+)$")
    if officer then chatType, text = "OFFICER", officer end
    if not IsInGuild() then
        ns.Print("ти не в гільдії")
        return
    end
    ns.SendChat(text, chatType)
    box:SetText("")
end

-- ---------------------------------------------------------------------------
-- page
-- ---------------------------------------------------------------------------

local function build(p)
    page = p

    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, 0)
    bg:SetPoint("BOTTOMRIGHT", 0, 34)
    bg:SetColorTexture(0, 0, 0, 0.35)

    local smf = CreateFrame("ScrollingMessageFrame", nil, p)
    smf:SetPoint("TOPLEFT", 8, -6)
    smf:SetPoint("BOTTOMRIGHT", -8, 40)
    smf:SetFontObject(ns.UI.ChatFont())
    smf:SetJustifyH("LEFT")
    smf:SetFading(false)
    smf:SetMaxLines(1000)
    smf:SetIndentedWordWrap(true)
    smf:SetHyperlinksEnabled(true)
    smf:EnableMouseWheel(true)
    smf:SetScript("OnMouseWheel", function(self, delta)
        if IsShiftKeyDown() then
            if delta > 0 then self:ScrollToTop() else self:ScrollToBottom() end
        elseif delta > 0 then
            self:ScrollUp(); self:ScrollUp()
        else
            self:ScrollDown(); self:ScrollDown()
        end
    end)
    smf:SetScript("OnHyperlinkClick", function(self, link, text, button)
        -- player names get our own menu: the game's player menu opened from addon code can't
        -- copy the name (CopyToClipboard is forbidden then) and can be blocked in other ways
        local who = link:match("^player:([^:]+)")
        if who then
            if button == "RightButton" and MenuUtil and MenuUtil.CreateContextMenu then
                MenuUtil.CreateContextMenu(self, function(_, root)
                    root:CreateTitle(ns.Short(who))
                    root:CreateButton("Шепнути", function() ns.Whisper(who) end)
                    root:CreateButton("Запросити в групу", function() ns.InviteToGroup(who) end)
                    root:CreateButton("Копіювати нік", function()
                        if ns.RecipesUI and ns.RecipesUI.ShowURL then
                            ns.RecipesUI.ShowURL(ns.Short(who), nil, "Нік гравця", "Ctrl+C — скопіювати")
                        end
                    end)
                end)
            elseif IsModifiedClick and IsModifiedClick("CHATLINK") then
                ns.TypeInChat(ns.Short(who))
            else
                ns.Whisper(who)
            end
            return
        end
        if SetItemRef then SetItemRef(link, text, button, self) end
    end)
    smf:SetScript("OnHyperlinkEnter", function(self, link)
        local kind = link:match("^(%a+):")
        if kind == "item" or kind == "spell" or kind == "achievement" or kind == "quest" or kind == "enchant" then
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            pcall(GameTooltip.SetHyperlink, GameTooltip, link)
            GameTooltip:Show()
        end
    end)
    smf:SetScript("OnHyperlinkLeave", GameTooltip_Hide)
    p.messages = smf

    local box = ns.UI.Edit(p)
    box:SetAutoFocus(false)
    box:SetHeight(22)
    box:SetPoint("BOTTOMLEFT", 10, 6)
    box:SetPoint("BOTTOMRIGHT", -250, 6)
    box:SetFontObject(ns.UI.ChatFont())
    if box.SetMaxBytes then box:SetMaxBytes(256) else box:SetMaxLetters(255) end
    box:SetScript("OnEnterPressed", send)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    p.input = box

    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 4, 0)
    hint:SetText("Напиши в гільдію… (/o — офіцерам)")
    box:HookScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
    box:HookScript("OnEditFocusGained", function() hint:Hide() end)
    box:HookScript("OnEditFocusLost", function(self) hint:SetShown(self:GetText() == "") end)

    local btn = ns.UI.Button(p)
    btn:SetSize(96, 22)
    btn:SetPoint("LEFT", box, "RIGHT", 8, 0)
    btn:SetText("Надіслати")
    btn:SetScript("OnClick", function() send(box) end)

    -- copy mode: the same history as plain text in an edit box, where it can be selected
    local okSF, sf = pcall(CreateFrame, "ScrollFrame", nil, p, "ScrollFrameTemplate")
    if not okSF then sf = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate") end
    sf:SetPoint("TOPLEFT", 8, -6)
    sf:SetPoint("BOTTOMRIGHT", -28, 40)
    local copy = CreateFrame("EditBox", nil, sf)
    copy:SetMultiLine(true)
    copy:SetAutoFocus(false)
    copy:SetFontObject(ns.UI.ChatFont())
    copy:SetMaxLetters(0)
    if copy.SetMaxBytes then copy:SetMaxBytes(0) end
    copy:SetWidth(400)
    copy:SetTextInsets(2, 2, 2, 2)
    sf:SetScrollChild(copy)
    sf:SetScript("OnSizeChanged", function(_, w) if w and w > 0 then copy:SetWidth(w) end end)
    -- read only: typing puts the text back
    copy:SetScript("OnTextChanged", function(self, userInput)
        if userInput and self.orig then self:SetText(self.orig) end
    end)
    sf:Hide()
    p.copyFrame, p.copyBox = sf, copy

    local copyBtn = ns.UI.Button(p)
    copyBtn:SetSize(130, 22)
    copyBtn:SetPoint("LEFT", btn, "RIGHT", 6, 0)
    copyBtn:SetText("Виділити текст")
    copyBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Показати чат як текст: виділи мишкою й натисни Ctrl+C", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    copyBtn:SetScript("OnLeave", GameTooltip_Hide)
    copyBtn:SetScript("OnClick", function() C.SetCopyMode(not p.copyFrame:IsShown()) end)
    p.copyBtn = copyBtn
    copy:SetScript("OnEscapePressed", function() C.SetCopyMode(false) end)

    replay()
end

-- chat text without colours, links and icons
local function plain(s)
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("||", "|")
    return s
end

local function historyText()
    local h = history()
    if not h or #h == 0 then return "" end
    local lines, day = {}, nil
    for _, e in ipairs(h) do
        local d = date("%d.%m.%Y", e.t)
        if d ~= day then
            lines[#lines + 1] = "— " .. d .. " —"
            day = d
        end
        lines[#lines + 1] = plain((formatEntry(e)))
    end
    return table.concat(lines, "\n")
end

function C.SetCopyMode(on)
    if not page then return end
    if on then
        local text = historyText()
        page.copyBox.orig = text
        page.copyBox:SetText(text)
        page.messages:Hide()
        page.copyFrame:Show()
        page.copyBtn:SetText("Назад до чату")
        page.copyBox:SetFocus()
        page.copyBox:SetCursorPosition(#text)
        C_Timer.After(0, function()
            page.copyFrame:SetVerticalScroll(page.copyFrame:GetVerticalScrollRange())
        end)
    else
        page.copyBox:ClearFocus()
        page.copyFrame:Hide()
        page.messages:Show()
        page.copyBtn:SetText("Виділити текст")
        page.messages:ScrollToBottom()
    end
end

ns.RegisterPage(3, {
    build = build,
    onShow = function()
        unread = 0
        ns.SetTabBadge("chat", 0)
        page.messages:ScrollToBottom()
    end,
    onHide = function()
        if page and page.copyFrame:IsShown() then C.SetCopyMode(false) end
    end,
})
