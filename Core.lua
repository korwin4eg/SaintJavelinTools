local ADDON, ns = ...

-- fallback icon, in case the emblem picture (Textures\Emblem.tga) is missing
ns.ICON = "Interface\\Icons\\INV_Spear_04"
ns.TITLE = "|cff4da6ffSaint Javelin|r Tools"

-- The addon works only inside this guild; everyone else sees a "join the guild" button
-- that whispers the guild master.
ns.GUILD_NAME = "Saint Javelin"
ns.RECRUITER = "Korwin Dru"
ns.DISCORD_URL = "https://discord.gg/Hhj7mWJMK9"

BINDING_HEADER_SAINTJAVELINTOOLS = "Saint Javelin Tools"
BINDING_NAME_SAINTJAVELINTOOLS_TOGGLE = "Відкрити / закрити вікно гільдії"

local DEFAULTS = {
    pos = nil,               -- { point, relPoint, x, y }
    tab = 1,
    showOffline = false,
    sortKey = "online",
    sortAsc = false,
    chat = {},               -- [guildKey] = { entries }
    chatMax = 300,
    lastGuildKey = {},       -- [character] = guildKey
    minimap = { angle = 200, hide = false },
    showMap = true,          -- guild members on the world map
    shareMap = true,         -- send my position to the guild
    remind = true,           -- event reminders an hour before
}

-- ---------------------------------------------------------------------------
-- helpers
-- ---------------------------------------------------------------------------

-- In the modern client some values (chat in encounters, etc.) can be "secret"
-- and must not be compared or stored.
function ns.Secret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

-- How a character is called: "Name Surname" on WoW Forever, plus "-Realm" only when the
-- game actually gives a realm. All guild data (signups, chat, officers) is keyed by this.
function ns.Canon(name)
    if type(name) ~= "string" or ns.Secret(name) or name == "" then return nil end
    local base = name:match("^(.-)%-[^%-]*$")
    if base and base ~= "" then name = base end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    return name
end

function ns.Short(name)
    return ns.Canon(name) or "?"
end

function ns.FirstName(name)
    name = ns.Canon(name)
    return name and (name:match("^(%S+)") or name)
end

-- the same character, even if one side only knows the first name
function ns.SameChar(a, b)
    a, b = ns.Canon(a), ns.Canon(b)
    if not a or not b then return false end
    if a == b then return true end
    local aOne, bOne = not a:find(" ", 1, true), not b:find(" ", 1, true)
    if aOne ~= bOne then return ns.FirstName(a) == ns.FirstName(b) end
    return false
end

-- a plain (not secret) string, or nil: the game hides some values in combat and instances,
-- and such a value can't be joined into text
function ns.Plain(v)
    if type(v) ~= "string" or ns.Secret(v) then return nil end
    return v
end

function ns.ClassColor(classFile)
    if not ns.Plain(classFile) then return nil end
    if C_ClassColor and C_ClassColor.GetClassColor then
        local ok, c = pcall(C_ClassColor.GetClassColor, classFile)
        if ok and c then return c end
    end
    return RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
end

local function hex(c)
    local function b(v) return math.floor((v or 1) * 255 + 0.5) end
    return ("%02x%02x%02x"):format(b(c.r), b(c.g), b(c.b))
end

function ns.ColorName(name, classFile)
    name = ns.Plain(name) or "?"
    local c = ns.ClassColor(classFile)
    if c and not (ns.Secret(c.r) or ns.Secret(c.g) or ns.Secret(c.b)) then
        return "|cff" .. hex(c) .. name .. "|r"
    end
    return name
end

-- open a whisper to this player in the chat box; text, if given, is typed in ready to send
function ns.Whisper(name, text)
    if not name then return end
    if ChatFrameUtil and ChatFrameUtil.SendTell then
        ChatFrameUtil.SendTell(name, DEFAULT_CHAT_FRAME)
    elseif ChatFrame_SendTell then
        ChatFrame_SendTell(name, DEFAULT_CHAT_FRAME)
    end
    if text and text ~= "" then
        -- the chat box opens a moment later in some clients: type the text in on the next frame
        C_Timer.After(0, function() ns.TypeInChat(text) end)
    end
end

-- the chat edit box that is open now (the names of these helpers differ between clients)
local function activeChatBox()
    local candidates = {
        ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow(),
        ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow(),
        ChatFrameUtil and ChatFrameUtil.GetActiveChatEditBox and ChatFrameUtil.GetActiveChatEditBox(),
        LAST_ACTIVE_CHAT_EDIT_BOX,
        DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox,
        ChatFrame1EditBox,
    }
    for i = 1, 6 do
        local eb = candidates[i]
        if type(eb) == "table" and eb.Insert and eb.IsShown and eb:IsShown() then return eb end
    end
    return nil
end

function ns.TypeInChat(text)
    local eb = activeChatBox()
    if eb then
        eb:Insert(text)
        if eb.SetFocus then eb:SetFocus() end
        return true
    end
    -- last resort: the game's own link insertion types into the open chat box too
    if ChatEdit_InsertLink then return ChatEdit_InsertLink(text) end
    if ChatFrameUtil and ChatFrameUtil.InsertLink then return ChatFrameUtil.InsertLink(text) end
    return false
end

function ns.Invite(name)
    if not name then return end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then
        InviteUnit(name)
    end
end

-- is this character in my party or raid?
function ns.InMyGroup(name)
    if not name or not IsInGroup or not IsInGroup() then return false end
    local prefix, n = "party", GetNumSubgroupMembers and GetNumSubgroupMembers() or 0
    if IsInRaid and IsInRaid() then prefix, n = "raid", GetNumGroupMembers() end
    for i = 1, n do
        local a, b = UnitName(prefix .. i)
        if type(a) == "string" and not ns.Secret(a) then
            local full = (type(b) == "string" and b ~= "" and not ns.Secret(b)) and (a .. " " .. b) or a
            if ns.SameChar(full, name) or ns.SameChar(a, name) then return true end
        end
    end
    return false
end

-- invite to the group; a full party becomes a raid first when I lead it
function ns.InviteToGroup(name)
    if not name then return end
    if IsInGroup and IsInGroup() and not (IsInRaid and IsInRaid())
        and (GetNumGroupMembers and GetNumGroupMembers() or 0) >= 5
        and UnitIsGroupLeader and UnitIsGroupLeader("player") then
        if C_PartyInfo and C_PartyInfo.ConvertToRaid then C_PartyInfo.ConvertToRaid()
        elseif ConvertToRaid then ConvertToRaid() end
    end
    ns.Invite(name)
end

-- auto-invite: whoever writes the keyword ("+++" unless changed) to me in a whisper or in guild
-- chat is invited, when I may invite (not in a group, or leading / assisting it)
ns.AUTO_INVITE_WORD = "+++"
function ns.AutoInviteWord()
    local w = ns.db and ns.db.autoInviteWord
    if type(w) ~= "string" or w:match("^%s*$") then return ns.AUTO_INVITE_WORD end
    return w
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function autoInvite(_, msg, sender)
    if not (ns.db and ns.db.autoInvite ~= false) then return end
    if not ns.Plain(msg) or not ns.Plain(sender) then return end
    if trim(msg):lower() ~= trim(ns.AutoInviteWord()):lower() then return end
    local name = ns.Canon and ns.Canon(sender) or sender
    if ns.SameChar(name, ns.Me()) or ns.InMyGroup(name) then return end
    if IsInGroup() then
        local lead = UnitIsGroupLeader("player") or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
        if not lead then return end
        if IsInRaid() and (GetNumGroupMembers() or 0) >= 40 then
            ns.Print(ns.Short(name) .. " просить інвайт, але рейд повний")
            return
        end
    end
    ns.InviteToGroup(name)
end
ns.AutoInviteHandler = autoInvite   -- registered once ns.On exists, at the end of this file

function ns.SendChat(text, chatType)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then send(text, chatType or "GUILD") end
end

function ns.RequestRoster()
    if not IsInGuild() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

function ns.Print(msg)
    print("|cff4da6ffSJT|r: " .. tostring(msg))
end

function ns.Realm()
    local r = (GetNormalizedRealmName and GetNormalizedRealmName()) or GetRealmName() or ""
    if ns.Secret(r) then return "" end
    return (r:gsub("[%s%-]", ""))
end

local SURNAME_SEP = (Constants and Constants.CharacterNameSeparatorConsts
    and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR) or " "

-- my own name: "Name Surname" on Forever (UnitName gives the surname as its second value)
function ns.Me()
    local get = UnitNameUnmodified or UnitName
    local first, second = get("player")
    if type(first) ~= "string" or ns.Secret(first) or first == "" then return nil end
    if type(second) == "string" and not ns.Secret(second) and second ~= "" then
        local realm = GetRealmName and GetRealmName() or ""
        local isRealm = second:gsub("%s", "") == realm:gsub("%s", "") or second:gsub("%s", "") == ns.Realm()
        if not isRealm then return first .. SURNAME_SEP .. second end
    end
    return first
end

function ns.FullName(name)
    return ns.Canon(name)
end

-- key for per-guild data (chat history, events), shared by all characters in the guild
function ns.GuildKey()
    ns.db.lastGuildKey = ns.db.lastGuildKey or {}
    local me = ns.Me()
    if IsInGuild() then
        local g = GetGuildInfo("player")
        if type(g) == "string" and not ns.Secret(g) and g ~= "" then
            local key = g .. "-" .. ns.Realm()   -- (kept as is so saved history stays found)
            if me then ns.db.lastGuildKey[me] = key end
            return key
        end
        -- guild info is not loaded yet right after login
        return me and ns.db.lastGuildKey[me] or nil
    end
    return nil
end

-- cut a UTF-8 string to at most `max` bytes without breaking a character
function ns.Truncate(s, max)
    if #s <= max then return s end
    s = s:sub(1, max)
    local i = #s
    while i > 0 and s:byte(i) >= 0x80 and s:byte(i) < 0xC0 do i = i - 1 end
    if i > 0 then
        local lead = s:byte(i)
        local need = (lead >= 0xF0 and 4) or (lead >= 0xE0 and 3) or (lead >= 0xC0 and 2) or 1
        if #s - i + 1 < need then s = s:sub(1, i - 1) end
    end
    return s
end

-- user text that travels in addon messages: no separators, escapes or control characters
function ns.Clean(s, max)
    if type(s) ~= "string" or ns.Secret(s) then return "" end
    s = s:gsub("[%^|,;~]", " "):gsub("%c", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return ns.Truncate(s, max or 100)
end

function ns.Hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 1073741824 end
    return ("%08x"):format(h)
end

function ns.Split(s, sep)
    local t = {}
    sep = sep or "^"
    local pattern = "([^" .. sep:gsub("%p", "%%%0") .. "]*)" .. sep:gsub("%p", "%%%0")
    for part in (s .. sep):gmatch(pattern) do t[#t + 1] = part end
    return t
end

function ns.Now()
    return (GetServerTime and GetServerTime()) or time()
end

-- everything the window shows, fetched again (the refresh button; also /sjt refresh)
local lastRefresh = -100
function ns.RefreshAll()
    if not ns.IsMember() then return false end
    local now = GetTime()
    if now - lastRefresh < 10 then
        ns.Print(("оновлення щойно було, спробуй за %d с"):format(math.ceil(10 - (now - lastRefresh))))
        return false
    end
    lastRefresh = now
    ns.RequestRoster()
    if ns.EventsData and ns.EventsData.Sync then ns.EventsData.Sync() end
    if ns.RecipesData and ns.RecipesData.Sync then ns.RecipesData.Sync() end
    if ns.Map and ns.Map.Share then ns.Map.Share(true) end
    if ns.Roster and ns.Roster.QueueRefresh then ns.Roster.QueueRefresh() end
    ns.Print("оновлюю дані гільдії — нове підтягнеться за кілька секунд")
    return true
end

-- ---------------------------------------------------------------------------
-- guild membership: everything except the join panel needs it
-- ---------------------------------------------------------------------------

local function norm(s) return (tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")) end

-- the name of my guild, or nil when not in one (or the client has not told us yet)
function ns.MyGuildName()
    if not IsInGuild() then return nil end
    local name = GetGuildInfo("player")
    if type(name) ~= "string" or ns.Secret(name) or name == "" then return nil end
    return name
end

function ns.IsMember()
    local g = ns.MyGuildName()
    return g ~= nil and norm(g) == norm(ns.GUILD_NAME)
end

local wasMember
local function checkMembership()
    local now = ns.IsMember()
    if now ~= wasMember then
        local joined = now and wasMember == false      -- joined the guild during this session
        wasMember = now
        ns.Fire("MEMBERSHIP_CHANGED", now)
        -- the start-up sync ran while the addon was still off for this player: run it now
        if joined then
            C_Timer.After(3, function()
                if not ns.IsMember() then return end
                if ns.Comm and ns.Comm.Hello then ns.Comm.Hello() end
                if ns.EventsData and ns.EventsData.Sync then ns.EventsData.Sync() end
                if ns.RecipesData and ns.RecipesData.Sync then ns.RecipesData.Sync() end
                if ns.Map and ns.Map.Share then ns.Map.Share(true) end
            end)
        end
    end
end
ns.CheckMembership = checkMembership

-- tiny internal callbacks between modules
local listeners = {}
function ns.Listen(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end
function ns.Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do fn(...) end
end

-- ---------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
    if not handlers[event] then
        -- an event this client does not know would throw; just skip it
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do list[i](event, ...) end
end)

local loaders = {}
function ns.OnLoad(fn) table.insert(loaders, fn) end

local function applyDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            if type(v) == "table" then
                dst[k] = {}
                applyDefaults(dst[k], v)
            else
                dst[k] = v
            end
        elseif type(v) == "table" and type(dst[k]) == "table" then
            applyDefaults(dst[k], v)
        end
    end
end

ns.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    SaintJavelinToolsDB = SaintJavelinToolsDB or {}
    applyDefaults(SaintJavelinToolsDB, DEFAULTS)
    ns.db = SaintJavelinToolsDB
    for _, fn in ipairs(loaders) do fn() end
end)

-- ---------------------------------------------------------------------------
-- public entry points (keybinding, addon compartment, slash)
-- ---------------------------------------------------------------------------

function SaintJavelinTools_Toggle()
    ns.Toggle()
end

function SaintJavelinTools_OnCompartmentEnter(_, button)
    GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
    GameTooltip:AddLine(ns.TITLE)
    GameTooltip:AddLine("Клік — відкрити вікно гільдії", 1, 1, 1)
    GameTooltip:Show()
end

function SaintJavelinTools_OnCompartmentLeave()
    GameTooltip:Hide()
end

SLASH_SAINTJAVELINTOOLS1 = "/sjt"
SLASH_SAINTJAVELINTOOLS2 = "/saintjavelin"
SlashCmdList.SAINTJAVELINTOOLS = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "" then
        ns.Toggle()
    elseif msg == "raid" or msg == "рейд" then
        if ns.RaidCheck then ns.RaidCheck.Toggle() end
    elseif msg == "loot" or msg == "лут" or msg == "рол" then
        if ns.LootRoll then ns.LootRoll.Toggle() end
    elseif msg == "home" or msg == "головна" then
        ns.Show(1)
    elseif msg == "roster" or msg == "склад" then
        ns.Show(2)
    elseif msg == "chat" or msg == "чат" then
        ns.Show(3)
    elseif msg == "events" or msg == "події" then
        ns.Show(4)
    elseif msg == "recipes" or msg == "рецепти" then
        ns.Show(5)
    elseif msg == "settings" or msg == "налаштування" then
        ns.Show(6)
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        ns.Print(ns.db.minimap.hide and "кнопку біля мінікарти сховано" or "кнопку біля мінікарти показано")
    elseif msg == "refresh" or msg == "оновити" then
        ns.RefreshAll()
    elseif msg == "status" or msg == "стан" then
        if ns.Comm and ns.Comm.Status then ns.Comm.Status() end
    elseif msg == "reset" then
        ns.db.pos, ns.db.size = nil, nil
        if ns.UI and ns.UI.SetScale then ns.UI.SetScale(1) end
        if ns.frame then
            ns.frame:ClearAllPoints()
            ns.frame:SetPoint("CENTER")
            ns.frame:SetSize(1000, 600)
        end
        ns.Print("позицію, розмір і масштаб вікна скинуто")
    else
        ns.Print("/sjt — вікно гільдії; /sjt home — головна; /sjt raid — рейд-чек; /sjt loot — розролювання луту; /sjt chat — гільд-чат; /sjt events — події; /sjt recipes — рецепти; /sjt refresh — оновити дані; /sjt minimap — кнопка біля мінікарти; /sjt status — стан зв'язку з гільдією; /sjt reset — скинути позицію, розмір і масштаб")
    end
end

for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    ns.On(ev, function() C_Timer.After(0.5, ns.CheckMembership) end)
end

ns.On("CHAT_MSG_WHISPER", ns.AutoInviteHandler)
ns.On("CHAT_MSG_GUILD", ns.AutoInviteHandler)
