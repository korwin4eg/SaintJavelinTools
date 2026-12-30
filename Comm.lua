local _, ns = ...

-- Hidden guild channel between copies of the addon.
-- A message is "<tag>^field^field..." and never longer than 250 bytes.
local PREFIX = "SJT"
local GAP = 0.35          -- seconds between two sends; the game throttles addon messages
local MAX_QUEUE = 300

local Comm = {}
ns.Comm = Comm

local queue, pumping = {}, false
local handlers = {}

local function inBattleground()
    if not IsInInstance then return false end
    local ok, inside, kind = pcall(IsInInstance)
    return ok and inside and kind == "pvp" or false   -- Forever blocks addon messages there
end

local function locked()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() == true or false
end

-- for /sjt status: what the game says to our messages, and what we hear
Comm.stats = { sent = 0, failed = 0, heard = 0 }

local function resultName(result)
    if type(result) == "number" and Enum and Enum.SendAddonMessageResult then
        for k, v in pairs(Enum.SendAddonMessageResult) do
            if v == result then return k end
        end
    end
    return tostring(result)
end

local function sendOne(text)
    local result = C_ChatInfo.SendAddonMessage(PREFIX, text, "GUILD")
    local st = Comm.stats
    st.last = resultName(result)
    if result == nil or result == true or result == 0 then st.sent = st.sent + 1 else st.failed = st.failed + 1 end
    if result == false then return false end
    if type(result) == "number" and Enum and Enum.SendAddonMessageResult then
        local r = Enum.SendAddonMessageResult
        if result == r.AddonMessageThrottle or result == r.ChannelThrottle or result == r.GeneralError then
            return false
        end
    end
    return true
end

local function pump()
    if #queue == 0 then pumping = false return end
    if inBattleground() or not IsInGuild() then
        wipe(queue)
        pumping = false
        return
    end
    if not locked() then
        local item = queue[1]
        item.tries = (item.tries or 0) + 1
        local ok, sent = pcall(sendOne, item.text)
        if (ok and sent) or not ok or item.tries >= 15 then
            table.remove(queue, 1)
        end
    end
    C_Timer.After(GAP, pump)
end

-- key: a message with the same key still waiting in the queue is replaced
-- front: goes before everything waiting (time-critical, such as loot rolls)
function Comm.Send(text, key, front)
    if type(text) ~= "string" or #text > 250 then return false end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not ns.IsMember() or inBattleground() then return false end
    if key then
        for i = #queue, 1, -1 do
            if queue[i].key == key then table.remove(queue, i) end
        end
    end
    if #queue >= MAX_QUEUE then return false end
    if front then
        table.insert(queue, 1, { text = text, key = key })
    else
        queue[#queue + 1] = { text = text, key = key }
    end
    if not pumping then
        pumping = true
        C_Timer.After(0, pump)
    end
    return true
end

function Comm.On(tag, fn) handlers[tag] = fn end

ns.OnLoad(function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    end
end)

ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    -- hidden values (boss fights, some instances) can be neither compared nor read: skip them
    if ns.Secret(prefix) or ns.Secret(text) or ns.Secret(channel) or ns.Secret(sender) then return end
    if prefix == PREFIX and channel == "WHISPER" then
        if Comm.OnWhisper then
            local ok, err = pcall(Comm.OnWhisper, text, sender)
            if not ok then geterrorhandler()(err) end
        end
        return
    end
    if prefix ~= PREFIX or channel ~= "GUILD" or not ns.IsMember() then return end
    if ns.Secret(text) or ns.Secret(sender) or type(text) ~= "string" or type(sender) ~= "string" then return end
    sender = ns.Canon(sender)
    if not sender or ns.SameChar(sender, ns.Me()) then return end    -- our own messages come back too
    local tag = text:match("^(%a+)%^") or text:match("^(%a+)$")
    Comm.stats.heard = Comm.stats.heard + 1
    Comm.stats.lastFrom = sender
    Comm.Seen(sender)
    local fn = tag and handlers[tag]
    if not fn then return end
    local ok, err = pcall(fn, sender, ns.Split(text, "^"))
    if not ok then geterrorhandler()(err) end
end)

-- ---------------------------------------------------------------------------
-- who has the addon: every copy says hello with its version ("V^version^ask").
-- Any message from a member marks them; the version comes from V messages only.
-- Known users are kept between sessions, so offline members still show the mark.
-- ---------------------------------------------------------------------------

local KEEP = 60 * 86400          -- forget a member not heard from in 60 days
local seenNow = {}               -- [name] = true: heard from this session
local announced = 0
local newerTold = false

local function users()
    ns.db.sjUsers = ns.db.sjUsers or {}
    return ns.db.sjUsers
end

function Comm.Version()
    local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ns.ADDON or "SaintJavelinTools", "Version"))
        or (GetAddOnMetadata and GetAddOnMetadata("SaintJavelinTools", "Version"))
    if type(v) ~= "string" or v == "" or v:find("@", 1, true) then return "dev" end
    return (v:gsub("^v", ""))
end

local function parts(v)
    local t = {}
    for n in tostring(v or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

-- true when version a is newer than b (both like 0.6.3)
local function newer(a, b)
    local x, y = parts(a), parts(b)
    if #x == 0 or #y == 0 then return false end
    for i = 1, math.max(#x, #y) do
        local p, q = x[i] or 0, y[i] or 0
        if p ~= q then return p > q end
    end
    return false
end

function Comm.Seen(name, version)
    if not (ns.db and name) then return end
    local key = ns.Canon(name)
    local u = users()
    local e = u[key] or {}
    e.t = time()
    if version and version ~= "" then e.v = version end
    u[key] = e
    local first = not seenNow[key]
    seenNow[key] = true
    if first and ns.Roster and ns.Roster.QueueRefresh then ns.Roster.QueueRefresh() end
end

-- 2 = heard from this session (online with the addon), 1 = has had it, 0 = never seen it
function Comm.AddonState(name)
    if not name then return 0 end
    local key = ns.Canon(name)
    if ns.SameChar(key, ns.Me()) then return 2 end
    if seenNow[key] then return 2 end
    local e = ns.db and ns.db.sjUsers and ns.db.sjUsers[key]
    if e and time() - (e.t or 0) <= KEEP then return 1 end
    return 0
end

function Comm.AddonVersion(name)
    if not name then return nil end
    local key = ns.Canon(name)
    if ns.SameChar(key, ns.Me()) then return Comm.Version() end
    local e = ns.db and ns.db.sjUsers and ns.db.sjUsers[key]
    return e and e.v or nil
end

local function announce(ask)
    if GetTime() - announced < 20 and not ask then return end
    announced = GetTime()
    Comm.Send("V^" .. ns.Clean(Comm.Version(), 16) .. "^" .. (ask and "1" or "0"), "V")
end

Comm.On("V", function(sender, p)
    local version, ask = ns.Clean(p[2] or "", 16), p[3]
    Comm.Seen(sender, version)
    if not newerTold and newer(version, Comm.Version()) then
        newerTold = true
        ns.Print(("у гільдії є новіша версія Saint Javelin Tools: |cffffd100%s|r (у тебе %s). Онови аддон через CurseForge.")
            :format(version, Comm.Version()))
    end
    -- someone just logged in and asks who has the addon: answer after a random pause
    if ask == "1" then
        C_Timer.After(2 + math.random() * 8, function() announce(false) end)
    end
end)

local function prune()
    local u, now = users(), time()
    for k, e in pairs(u) do
        if now - (e.t or 0) > KEEP then u[k] = nil end
    end
end

local helloDone = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if helloDone then return end
    helloDone = true
    C_Timer.After(8, function()
        if not IsInGuild() then return end
        prune()
        announce(true)
    end)
    -- say it again now and then, so members who log in later see us too
    C_Timer.NewTicker(600, function() if IsInGuild() then announce(false) end end)
end)

-- say hello and ask who has the addon (after joining the guild mid-session)
function Comm.Hello() announce(true) end

-- ---------------------------------------------------------------------------
-- players outside the guild who want to join: they cannot see the roster, so they ask a
-- guild member's addon which officers are online ("WR"), and get the names back ("WO^a,b")
-- ---------------------------------------------------------------------------

local function whisper(text, target)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not target then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, text, "WHISPER", target)
end

local answered = {}        -- [asker] = GetTime() of my last answer
local recruitWaiting       -- { cb, names = {}, replies = n } while my own question is out

-- a short log of the last join requests, kept in the saved variables for troubleshooting
local function joinLog(line)
    if not ns.db then return end
    ns.db.joinLog = ns.db.joinLog or {}
    table.insert(ns.db.joinLog, date("%m-%d %H:%M:%S ") .. line)
    while #ns.db.joinLog > 40 do table.remove(ns.db.joinLog, 1) end
end
Comm.JoinLog = joinLog

function Comm.OnWhisper(text, sender)
    if type(text) ~= "string" or type(sender) ~= "string" or ns.Secret(text) or ns.Secret(sender) then return end
    if text == "WR" then
        -- a member answers with the guild master and officers online now, from a fresh roster
        if not ns.IsMember() or not (ns.EventsData and ns.EventsData.OnlineOfficers) then
            joinLog("WR from " .. sender .. ": not answered (not a member)")
            return
        end
        if answered[sender] and GetTime() - answered[sender] < 10 then return end
        answered[sender] = GetTime()
        if ns.RequestRoster then pcall(ns.RequestRoster) end
        C_Timer.After(1.5, function()
            local names, out, size = ns.EventsData.OnlineOfficers(), {}, 3
            for _, n in ipairs(names) do
                n = ns.Clean(n, 48)
                if size + #n + 1 > 240 then break end
                out[#out + 1] = n
                size = size + #n + 1
            end
            joinLog("WR from " .. sender .. ": answered " .. (#out > 0 and table.concat(out, ", ") or "(nobody)"))
            whisper("WO^" .. table.concat(out, ","), sender)
        end)
    elseif text:sub(1, 3) == "WO^" or text == "WO" then
        local w = recruitWaiting
        if not w then return end
        w.replies = w.replies + 1
        local got = {}
        for n in (text:sub(4) or ""):gmatch("[^,]+") do
            got[#got + 1] = n
            if not w.seen[ns.Canon(n)] then
                w.seen[ns.Canon(n)] = true
                w.names[#w.names + 1] = n
            end
        end
        joinLog("WO from " .. sender .. ": " .. (#got > 0 and table.concat(got, ", ") or "(nobody)"))
        -- everyone asked has answered: no need to wait longer
        if w.replies >= w.asked and Comm.FinishAsk then Comm.FinishAsk(w) end
    end
end

function Comm.FinishAsk(w)
    if recruitWaiting ~= w then return end
    recruitWaiting = nil
    if w.replies == 0 then w.cb(nil) else w.cb(w.names, w.replies) end
end

-- ask these guild members (online, found with /who) for the officers online; collects every
-- answer for a few seconds and calls cb(names, replies) — or cb(nil) when nobody answered
function Comm.AskOfficers(members, cb, timeout)
    local w = { cb = cb, names = {}, seen = {}, replies = 0, asked = math.min(#members, 5) }
    recruitWaiting = w
    local asked = {}
    for i = 1, w.asked do
        whisper("WR", members[i])
        asked[#asked + 1] = members[i]
    end
    joinLog("asked " .. table.concat(asked, ", "))
    C_Timer.After(timeout or 6, function() Comm.FinishAsk(w) end)
end

-- a short report for troubleshooting: "/sjt status"
function Comm.Status()
    local st = Comm.stats
    local u = 0
    for _ in pairs(users()) do u = u + 1 end
    local g = GetGuildInfo and GetGuildInfo("player")
    ns.Print(("версія %s; гільдія: %s; у гільдії: %s; аддон бачить тебе учасником: %s")
        :format(Comm.Version(), tostring(g), tostring(IsInGuild()), ns.IsMember() and "так" or "|cffff6060ні|r"))
    ns.Print(("надіслано: %d, не пройшло: %d, остання відповідь гри: %s; у черзі: %d")
        :format(st.sent, st.failed, tostring(st.last or "—"), #queue))
    ns.Print(("отримано від інших: %d (останнє від %s); відомих користувачів аддона: %d")
        :format(st.heard, tostring(st.lastFrom or "—"), u))
end
