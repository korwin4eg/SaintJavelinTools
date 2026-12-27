local _, ns = ...

-- Things for the dashboard that the guild shares through the addon:
--   * the guild announcement: written by officers, seen only by those with the addon;
--   * who reached level 60 and when.
--
-- Messages:
--   AN^rev^by^n           the announcement, in n parts (n = 0: no announcement)
--   AP^rev^i^text         part i
--   ANQ                   "send me the announcement" (on login)
--   LS^name^ts            this member reached level 60 at ts
--   LQ                    "send me the recent level 60s" (on login)
--   LR^requester          "I am answering him"

local N = {}
ns.News = N

local MAX_LEVEL = 60
local ANN_MAX = 600              -- bytes
local PART = 180
local DINGS_KEPT = 30

local function D() return ns.EventsData end
local function changed() ns.Fire("NEWS_CHANGED") end

local function gstore(field)
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db[field] = ns.db[field] or {}
    ns.db[field][key] = ns.db[field][key] or {}
    return ns.db[field][key]
end

local function isOfficer(name) return D() and D().IsOfficer(name) or false end

-- ---------------------------------------------------------------------------
-- the announcement
-- ---------------------------------------------------------------------------

-- { text, rev, by } or nil
function N.Announcement()
    local s = gstore("announce")
    if not s or not s.rev or not s.text or s.text == "" then return nil end
    return s
end

function N.CanEdit()
    return D() and D().IAmOfficer() or false
end

local function sendAnnouncement(s, key)
    local text = s.text or ""
    local parts = {}
    local i = 1
    while i <= #text do
        local j = math.min(#text, i + PART - 1)
        -- don't cut a letter in two (UTF-8 continuation bytes are 0x80..0xBF)
        while j < #text and j > i and text:byte(j + 1) and text:byte(j + 1) >= 0x80 and text:byte(j + 1) < 0xC0 do
            j = j - 1
        end
        parts[#parts + 1] = text:sub(i, j)
        i = j + 1
    end
    ns.Comm.Send(("AN^%d^%s^%d"):format(s.rev, s.by or "", #parts), key and "AN" or nil)
    for n, part in ipairs(parts) do
        ns.Comm.Send(("AP^%d^%d^%s"):format(s.rev, n, part), key and ("AP" .. n) or nil)
    end
end

local function cleanText(text)
    text = tostring(text or ""):gsub("\r", ""):gsub("|", "/")
    text = text:gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", "")
    if #text > ANN_MAX then
        text = text:sub(1, ANN_MAX)
        -- drop a half letter at the end
        while #text > 0 and text:byte(#text) >= 0x80 and text:byte(#text) < 0xC0 do text = text:sub(1, -2) end
        if #text > 0 and text:byte(#text) >= 0xC0 then text = text:sub(1, -2) end
    end
    return text
end
N.ANN_MAX = ANN_MAX

function N.SetAnnouncement(text)
    if not N.CanEdit() then return false end
    local s = gstore("announce")
    if not s then return false end
    s.text = cleanText(text)
    s.rev = math.max(ns.Now(), (s.rev or 0) + 1)
    s.by = ns.Canon(ns.Me())
    s.partsIn = nil
    sendAnnouncement(s, true)
    changed()
    return true
end

-- receiving: the head first, then its parts
local incoming = {}           -- [rev] = { by, n, parts = {} }

local function tryFinish(rev)
    local inc = incoming[rev]
    if not inc then return end
    for i = 1, inc.n do if not inc.parts[i] then return end end
    incoming[rev] = nil
    local s = gstore("announce")
    if not s or (s.rev or 0) >= rev then return end
    s.text, s.rev, s.by = table.concat(inc.parts), rev, inc.by
    changed()
end

ns.Comm.On("AN", function(sender, p)
    -- someone answered an ANQ with this or a newer one: no need for us to
    local rev, by, n = tonumber(p[2]), p[3], tonumber(p[4])
    if N.answerTimer and rev and rev >= ((N.Announcement() or {}).rev or 0) then
        N.answerTimer:Cancel()
        N.answerTimer = nil
    end
    if not rev or not n or n < 0 or n > 10 or not by or by == "" then return end
    if not isOfficer(by) then return end                 -- written by an officer, passed on by anyone
    local s = gstore("announce")
    if not s or (s.rev or 0) >= rev then return end
    incoming[rev] = { by = ns.Canon(by), n = n, parts = {} }
    tryFinish(rev)
end)

ns.Comm.On("AP", function(sender, p)
    local rev, i = tonumber(p[2]), tonumber(p[3])
    local inc = rev and incoming[rev]
    if not inc or not i or i < 1 or i > inc.n then return end
    inc.parts[i] = p[4] or ""
    tryFinish(rev)
end)

ns.Comm.On("ANQ", function()
    local s = N.Announcement()
    if not s or N.answerTimer then return end
    N.answerTimer = C_Timer.NewTimer(1 + math.random() * 5, function()
        N.answerTimer = nil
        sendAnnouncement(s)
    end)
end)

-- ---------------------------------------------------------------------------
-- level 60
-- ---------------------------------------------------------------------------

local function dings() return gstore("dings") end

local function addDing(name, ts)
    name, ts = ns.Canon(name), tonumber(ts)
    if not name or not ts or ts <= 0 or ts > ns.Now() + 3600 then return false end
    local s = dings()
    if not s then return false end
    -- the earliest time wins: the player's own addon knows it exactly, others see it later
    if s[name] and s[name] <= ts then return false end
    s[name] = ts
    -- keep the latest ones only
    local list = {}
    for n, t in pairs(s) do list[#list + 1] = { n, t } end
    if #list > DINGS_KEPT then
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for k = DINGS_KEPT + 1, #list do s[list[k][1]] = nil end
    end
    return true
end

local function shareDing(name, ts)
    ns.Comm.Send(("LS^%s^%d"):format(name, ts))
end

-- the latest level 60s still in the guild: { name, classFile, ts }, newest first
function N.RecentDings(limit)
    local s, out = dings(), {}
    if not s then return out end
    for name, ts in pairs(s) do
        local m = D() and D().Member(name)
        if m then out[#out + 1] = { name = m.full or name, classFile = m.class, ts = ts } end
    end
    table.sort(out, function(a, b) return a.ts > b.ts end)
    while #out > (limit or 5) do table.remove(out) end
    return out
end

-- the guild list: level 60s now, online ones, and new 60s we see happen
local seen = {}               -- [name] = level, from the previous look at the guild list
local looked = false

function N.LevelStats()
    local total, at60, online60 = 0, 0, 0
    if GetNumGuildMembers and GetGuildRosterInfo then
        total = GetNumGuildMembers() or 0
        for i = 1, total do
            local _, _, _, level, _, _, _, _, online = GetGuildRosterInfo(i)
            if type(level) == "number" and not ns.Secret(level) and level >= MAX_LEVEL then
                at60 = at60 + 1
                if online then online60 = online60 + 1 end
            end
        end
    end
    local week = 0
    local s = dings()
    local since = ns.Now() - 7 * 86400
    for _, ts in pairs(s or {}) do if ts >= since then week = week + 1 end end
    return { total = total, at60 = at60, online60 = online60, week = week }
end

local function scanRoster()
    if not (GetNumGuildMembers and GetGuildRosterInfo) or not ns.IsMember() then return end
    local n = GetNumGuildMembers() or 0
    if n == 0 then return end
    local any = false
    for i = 1, n do
        local name, _, _, level = GetGuildRosterInfo(i)
        if type(name) == "string" and not ns.Secret(name) and type(level) == "number" and not ns.Secret(level) then
            local key = ns.Canon(name)
            local before = seen[key]
            -- reached 60 while we were watching (not the first look, where everybody is "new")
            if looked and before and before < MAX_LEVEL and level >= MAX_LEVEL then
                local ts = ns.Now()
                if addDing(key, ts) then shareDing(key, ts) any = true end
            end
            seen[key] = level
        end
    end
    looked = true
    if any then changed() end
end

ns.On("GUILD_ROSTER_UPDATE", function() C_Timer.After(0.5, scanRoster) end)

ns.On("PLAYER_LEVEL_UP", function(_, level)
    if tonumber(level) == MAX_LEVEL then
        local me, ts = ns.Canon(ns.Me()), ns.Now()
        if me and addDing(me, ts) then
            shareDing(me, ts)
            changed()
        end
    end
end)

ns.Comm.On("LS", function(sender, p)
    if addDing(p[2], p[3]) then changed() end
end)

local answering, answered = {}, {}
ns.Comm.On("LR", function(sender, p)
    local who = ns.Canon(p[2])
    if who then answered[who] = GetTime() answering[who] = nil end
end)

ns.Comm.On("LQ", function(sender)
    local who = ns.Canon(sender)
    if not who or answering[who] or (answered[who] and GetTime() - answered[who] < 60) then return end
    local s = dings()
    if not s or not next(s) then return end
    answering[who] = true
    C_Timer.After(1 + math.random() * 6, function()
        if not answering[who] then return end
        answering[who] = nil
        answered[who] = GetTime()
        ns.Comm.Send("LR^" .. who)
        local list = {}
        for name, ts in pairs(s) do list[#list + 1] = { name, ts } end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for k = 1, math.min(10, #list) do shareDing(list[k][1], list[k][2]) end
    end)
end)

-- ---------------------------------------------------------------------------
-- on login: ask for what we missed
-- ---------------------------------------------------------------------------

local asked = false
local function ask()
    if asked or not ns.IsMember() then return end
    asked = true
    ns.Comm.Send("ANQ", "ANQ")
    ns.Comm.Send("LQ", "LQ")
end

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(18, ask) end)
ns.Listen("MEMBERSHIP_CHANGED", function() asked = false C_Timer.After(7, ask) end)
