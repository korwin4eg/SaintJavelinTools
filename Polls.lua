local _, ns = ...

-- Guild polls: officers ask a question with 2..5 answers, members vote (one answer each, can be
-- changed until the poll ends), everybody sees the counts.
--
-- Messages:
--   PL^id^rev^creator^ends^del^n^question   a poll (del "1" = deleted); n answers follow
--   PO^id^rev^i^text                       answer i of that revision
--   PV^id^voter^answer^ts                  a vote (answer 0 = vote taken back)
--   PB^id^name:answer:ts;name:answer:ts    votes in bulk (sync answers)
--   PQ                                     "send me the polls" (on login)
--   PR^requester                           "I am answering him"

local P = {}
ns.Polls = P

local MAX_ANSWERS = 5
local KEEP_ENDED = 14 * 86400        -- ended polls stay this long, then they are forgotten
local SHOW_ENDED = 3 * 86400         -- and are shown on the dashboard this long

local function now() return ns.Now() end
local function D() return ns.EventsData end

local function changed() ns.Fire("POLLS_CHANGED") end

local function store()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.polls = ns.db.polls or {}
    ns.db.polls[key] = ns.db.polls[key] or {}
    return ns.db.polls[key]
end

function P.CanCreate()
    return D() and D().IAmOfficer() or false
end

local function isOfficer(name)
    return D() and D().IsOfficer(name) or false
end

-- a poll with its question and all its answers (half-received ones are not shown)
local function complete(p)
    if not p or p.del or not p.q or p.q == "" or not p.n or p.n < 2 then return false end
    for i = 1, p.n do
        if not p.opts[i] or p.opts[i] == "" then return false end
    end
    return true
end

function P.Get(id)
    local s = store()
    local p = s and s[id]
    if complete(p) then return p end
end

-- polls to show: open ones first (ending soonest), then the recently ended
function P.List()
    local s, out = store(), {}
    if not s then return out end
    local t = now()
    for _, p in pairs(s) do
        if complete(p) and (p.ends > t or t - p.ends < SHOW_ENDED) then out[#out + 1] = p end
    end
    table.sort(out, function(a, b)
        local ao, bo = a.ends > t, b.ends > t
        if ao ~= bo then return ao end
        if ao then return a.ends < b.ends end
        return a.ends > b.ends
    end)
    return out
end

function P.IsOpen(p) return p.ends > now() end

-- counts per answer, the total and my answer
function P.Counts(p)
    local counts, total = {}, 0
    for i = 1, p.n do counts[i] = 0 end
    local me = ns.Canon(ns.Me())
    local mine
    for who, v in pairs(p.votes or {}) do
        if v.o and v.o >= 1 and v.o <= p.n then
            counts[v.o] = counts[v.o] + 1
            total = total + 1
            if who == me then mine = v.o end
        end
    end
    return counts, total, mine
end

-- who chose answer i (for the tooltip)
function P.Voters(p, i)
    local out = {}
    for who, v in pairs(p.votes or {}) do
        if v.o == i then out[#out + 1] = ns.Short(who) end
    end
    table.sort(out)
    return out
end

-- ---------------------------------------------------------------------------
-- sending
-- ---------------------------------------------------------------------------

local function sendPoll(p, key)
    ns.Comm.Send(("PL^%s^%d^%s^%d^%s^%d^%s"):format(p.id, p.rev, p.creator or "", p.ends, p.del and "1" or "",
        p.n or 0, p.q or ""), key and ("PL" .. p.id) or nil)
    if p.del then return end
    for i = 1, p.n do
        ns.Comm.Send(("PO^%s^%d^%d^%s"):format(p.id, p.rev, i, p.opts[i] or ""), key and ("PO" .. p.id .. i) or nil)
    end
end

local function sendVotes(p)
    local chunk = {}
    local head = "PB^" .. p.id .. "^"
    local size = #head
    for who, v in pairs(p.votes or {}) do
        local part = ("%s:%d:%d"):format(who, v.o or 0, v.ts or 0)
        if size + #part + 1 > 240 then
            ns.Comm.Send(head .. table.concat(chunk, ";"))
            chunk, size = {}, #head
        end
        chunk[#chunk + 1] = part
        size = size + #part + 1
    end
    if #chunk > 0 then ns.Comm.Send(head .. table.concat(chunk, ";")) end
end

-- ---------------------------------------------------------------------------
-- officers: create and delete; everybody: vote
-- ---------------------------------------------------------------------------

function P.Create(question, answers, days)
    if not P.CanCreate() then return nil, "Створювати опитування можуть лише офіцери" end
    local s = store()
    if not s then return nil, "Ти не в гільдії" end
    question = ns.Clean(question or "", 150)
    if question == "" then return nil, "Напиши питання" end
    local opts = {}
    for _, a in ipairs(answers or {}) do
        a = ns.Clean(a or "", 120)
        if a ~= "" and #opts < MAX_ANSWERS then opts[#opts + 1] = a end
    end
    if #opts < 2 then return nil, "Потрібно щонайменше два варіанти відповіді" end
    days = math.max(1, math.min(14, tonumber(days) or 3))
    local me = ns.Me() or "?"
    local id = ("%x%s"):format(now(), ns.Hash(me .. GetTime() .. math.random()):sub(1, 4))
    local p = { id = id, rev = now(), creator = ns.Canon(me), ends = now() + days * 86400,
        q = question, n = #opts, opts = opts, votes = {} }
    s[id] = p
    sendPoll(p, true)
    changed()
    return id
end

function P.CanDelete(p)
    return P.CanCreate() or ns.SameChar(p.creator, ns.Me())
end

function P.Delete(id)
    local s = store()
    local p = s and s[id]
    if not p or not P.CanDelete(p) then return end
    p.del, p.rev = true, math.max(now(), p.rev + 1)
    sendPoll(p, true)
    changed()
end

function P.Vote(id, answer)
    local p = P.Get(id)
    if not p or not P.IsOpen(p) then return end
    local me = ns.Canon(ns.Me())
    if not me then return end
    local cur = p.votes[me]
    local ts = math.max(now(), cur and (cur.ts or 0) + 1 or 0)
    -- clicking your own answer again takes the vote back
    if cur and cur.o == answer then answer = 0 end
    p.votes[me] = { o = answer, ts = ts }
    ns.Comm.Send(("PV^%s^%s^%d^%d"):format(id, me, answer, ts), "PV" .. id)
    changed()
end

-- ---------------------------------------------------------------------------
-- receiving
-- ---------------------------------------------------------------------------

local function poll(id)
    local s = store()
    if not s or not id or not id:match("^%x+%w*$") then return nil end
    local p = s[id]
    if not p then
        p = { id = id, rev = 0, ends = 0, n = 0, opts = {}, votes = {} }
        s[id] = p
    end
    return p
end

ns.Comm.On("PL", function(sender, f)
    local id, rev, creator, ends, del, n, q = f[2], tonumber(f[3]), f[4] or "", tonumber(f[5]), f[6], tonumber(f[7]), f[8]
    if not rev or not ends or not n then return end
    -- made by an officer (passed on by anyone), or sent by an officer
    if not isOfficer(sender) and not (creator ~= "" and isOfficer(creator)) then return end
    local p = poll(id)
    if not p or rev < p.rev then return end
    if rev > p.rev then p.opts = {} end
    p.rev, p.creator, p.ends, p.del = rev, ns.Canon(creator) or creator, ends, del == "1" or nil
    p.n = math.max(0, math.min(MAX_ANSWERS, n))
    p.q = ns.Clean(q or "", 150)
    changed()
end)

ns.Comm.On("PO", function(sender, f)
    local id, rev, i, text = f[2], tonumber(f[3]), tonumber(f[4]), f[5]
    if not rev or not i or i < 1 or i > MAX_ANSWERS then return end
    local p = poll(id)
    if not p then return end
    if not isOfficer(sender) and not (p.creator and isOfficer(p.creator)) then return end
    if rev < p.rev then return end
    if rev > p.rev then p.rev, p.opts = rev, {} end
    p.opts[i] = ns.Clean(text or "", 120)
    changed()
end)

local function applyVote(p, who, o, ts)
    who = ns.Canon(who)
    o, ts = tonumber(o), tonumber(ts)
    if not who or not o or not ts or o < 0 or o > MAX_ANSWERS then return false end
    local cur = p.votes[who]
    if cur and (cur.ts or 0) >= ts then return false end
    p.votes[who] = { o = o, ts = ts }
    return true
end

ns.Comm.On("PV", function(sender, f)
    local id, voter, o, ts = f[2], f[3], f[4], f[5]
    if not voter or not ns.SameChar(sender, voter) then return end    -- your own vote only
    local p = poll(id)
    if p and applyVote(p, voter, o, ts) then changed() end
end)

ns.Comm.On("PB", function(sender, f)
    if not isOfficer(sender) then return end                       -- officers pass on votes
    local p = poll(f[2])
    if not p then return end
    local any = false
    for part in (f[3] or ""):gmatch("[^;]+") do
        local who, o, ts = part:match("^(.+):(%d+):(%d+)$")
        if who and applyVote(p, who, o, ts) then any = true end
    end
    if any then changed() end
end)

-- sync on login: one officer answers with everything still shown
local answering, answered = {}, {}

ns.Comm.On("PR", function(sender, f)
    local who = ns.Canon(f[2])
    if who then answered[who] = GetTime() answering[who] = nil end
end)

ns.Comm.On("PQ", function(sender)
    if not P.CanCreate() then return end
    local who = ns.Canon(sender)
    if not who or answering[who] then return end
    if answered[who] and GetTime() - answered[who] < 60 then return end
    answering[who] = true
    C_Timer.After(1 + math.random() * 5, function()
        if not answering[who] then return end
        answering[who] = nil
        answered[who] = GetTime()
        ns.Comm.Send("PR^" .. who)
        local s = store()
        if not s then return end
        local t = now()
        for _, p in pairs(s) do
            if p.rev > 0 and (p.del or t - p.ends < KEEP_ENDED) then
                sendPoll(p)
                if not p.del then sendVotes(p) end
            end
        end
    end)
end)

local function prune()
    local s = store()
    if not s then return end
    local t = now()
    for id, p in pairs(s) do
        if (p.ends > 0 and t - p.ends > KEEP_ENDED) or (p.rev == 0 and not p.q) then s[id] = nil end
    end
end

local asked = false
local function ask()
    if asked or not ns.IsMember() then return end
    asked = true
    ns.Comm.Send("PQ", "PQ")
end

ns.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(22, function()
        prune()
        ask()
    end)
end)
ns.Listen("MEMBERSHIP_CHANGED", function() asked = false C_Timer.After(6, ask) end)
