local _, ns = ...

-- Guild events: storage, permissions, sync between players, reminders.
--
-- An event:   { id, rev, start, kind, creator, title, desc, deleted, signups = { [name] = signup } }
-- A signup:   { role = "T"|"H"|"D", class = classID, spec = specID, status = "Y"|"L"|"T"|"B"|"N", ts = time }
-- `rev` and `ts` are server times of the last change; the newer one wins everywhere.
--
-- Messages on the guild addon channel:
--   E^id^rev^start^kind^creator^title^desc    an event (only officers create or edit)
--   X^id^rev^by                               an event was deleted
--   S^id^name^role^class^spec^status^ts       one signup (live change)
--   L^id^rec;rec;...                          signups in bulk, rec = name,role,class,spec,status,ts
--                                             (a name without realm is on the sender's realm)
--   F^id^hash                                 end of a full event: hash of the sender's signups
--   Q^digest                                  "I just logged in, this is what I have"
--   I^digest^id.rev.hash,...                  "this is what I have"
--   R^id^target                               "target, send the full event"

local D = {}
ns.EventsData = D

D.STATUSES = {
    { key = "Y", label = "Іду",           color = { 0.25, 1, 0.25 } },
    { key = "L", label = "Запізнюся",     color = { 1, 0.85, 0.1 } },
    { key = "T", label = "Під питанням",  color = { 1, 0.55, 0.15 } },
    { key = "B", label = "Запас",         color = { 0.45, 0.7, 1 } },
    { key = "N", label = "Не можу",       color = { 1, 0.3, 0.3 } },
}
D.ROLES = {
    { key = "T", label = "Tanks",   one = "Tank" },
    { key = "H", label = "Healers", one = "Healer" },
    { key = "D", label = "DPS",     one = "DPS" },
}
D.KINDS = {
    { key = "R", label = "Raid",       icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01", color = { 1, 0.5, 0.1 } },
    { key = "D", label = "Dungeon",    icon = "Interface\\Icons\\INV_Misc_Key_03",         color = { 0.3, 0.6, 1 } },
    { key = "P", label = "PvP",        icon = "Interface\\Icons\\INV_BannerPVP_02",        color = { 1, 0.25, 0.25 } },
    { key = "O", label = "Other",      icon = "Interface\\Icons\\INV_Misc_Note_06",        color = { 0.45, 0.9, 0.45 } },
}
local function index(list)
    local t = {}
    for i, v in ipairs(list) do v.order = i t[v.key] = v end
    return t
end
D.STATUS = index(D.STATUSES)
D.ROLE = index(D.ROLES)
D.KIND = index(D.KINDS)

-- Main / second spec of every member lives in one hidden "event" with this id: each member is a
-- signup (class = main spec id, spec = second spec id, role = role of the main spec or "X").
-- So it syncs exactly like signups, with the same rule: you change your own, officers anyone's.
local ROLES_ID = "@roles"
D.ROLES_ID = ROLES_ID

-- history: events of this month and the one before are kept, shown (in the calendar) and synced;
-- December's go in February, January's in March
local function keepFrom(now)
    local d = date("*t", now)
    local y, m = d.year, d.month - 1
    if m < 1 then y, m = y - 1, 12 end
    return time({ year = y, month = m, day = 1, hour = 0, min = 0, sec = 0 })
end
D.KeepFrom = keepFrom
local FORGET_DELETED = 14 * 86400
local REMIND_BEFORE = 3600

-- ---------------------------------------------------------------------------
-- storage
-- ---------------------------------------------------------------------------

function D.Store()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.events = ns.db.events or {}
    ns.db.events[key] = ns.db.events[key] or {}
    return ns.db.events[key]
end

local function changed()
    ns.Fire("EVENTS_CHANGED")
end

-- visible events (no deleted ones, no placeholders for events we have only heard signups of)
function D.List()
    local out, store = {}, D.Store()
    if not store then return out end
    local cutoff = keepFrom(ns.Now())
    for _, ev in pairs(store) do
        if not ev.deleted and (ev.rev or 0) > 0 and ev.start and ev.start >= cutoff and ev.id ~= ROLES_ID then
            out[#out + 1] = ev
        end
    end
    table.sort(out, function(a, b)
        if a.start ~= b.start then return a.start < b.start end
        return a.id < b.id
    end)
    return out
end

function D.Get(id)
    local store = D.Store()
    local ev = store and store[id]
    if ev and not ev.deleted and (ev.rev or 0) > 0 then return ev end
end

local function prune()
    local store = D.Store()
    if not store then return end
    local now = ns.Now()
    for id, ev in pairs(store) do
        if id == ROLES_ID then
            -- kept for good
        elseif (ev.rev or 0) == 0 then
            if (ev.seen or 0) < now - 86400 then store[id] = nil end
        elseif ev.deleted then
            if ev.rev < now - FORGET_DELETED then store[id] = nil end
        elseif (ev.start or 0) < keepFrom(now) then
            store[id] = nil
        end
    end
end

-- ---------------------------------------------------------------------------
-- guild members, officers
-- ---------------------------------------------------------------------------

local members, membersAt = {}, -100   -- [full name] = { rank = rankIndex, class = classFile }

local function members_()
    if GetTime() - membersAt < 5 then return members end
    membersAt = GetTime()
    local t = {}
    if IsInGuild() and GetNumGuildMembers then
        for i = 1, GetNumGuildMembers() or 0 do
            local name, _, rankIndex, _, _, _, _, _, online, _, classFile, _, _, mobile = GetGuildRosterInfo(i)
            if type(name) == "string" and not ns.Secret(name) then
                local key = ns.Canon(name)
                if key then t[key] = { full = name, rank = rankIndex, class = ns.Plain(classFile), online = (online and not mobile) and true or false } end
            end
        end
    end
    members = t
    return t
end
ns.On("GUILD_ROSTER_UPDATE", function() membersAt = -100 end)

function D.Member(name)
    local all = members_()
    name = ns.Canon(name)
    if not name then return nil end
    if all[name] then return all[name] end
    -- only a first name known: fine if exactly one member has it
    if not name:find(" ", 1, true) then
        local hit
        for full, m in pairs(all) do
            if ns.FirstName(full) == name then
                if hit then return nil end
                hit = m
            end
        end
        return hit
    end
end

local officerRanks = {}
ns.On("GUILD_RANKS_UPDATE", function() wipe(officerRanks) end)

-- an officer rank is one that may speak in officer chat (rank 0 is the guild master)
function D.RankIsOfficer(rankIndex)
    if type(rankIndex) ~= "number" then return false end
    if rankIndex == 0 then return true end
    if officerRanks[rankIndex] ~= nil then return officerRanks[rankIndex] end
    local res
    if C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags then
        local ok, flags = pcall(C_GuildInfo.GuildControlGetRankFlags, rankIndex + 1)
        if ok and type(flags) == "table" and flags[4] ~= nil then res = flags[4] and true or false end
    end
    if res == nil then res = rankIndex <= 1 end
    officerRanks[rankIndex] = res
    return res
end

-- ---------------------------------------------------------------------------
-- who may create, edit, delete and announce events: ranks the guild master ticks in Settings;
-- until he does, the officer ranks. The guild master always may.
--   ER^ranks^rev^by   ranks as "0,1,3" (rank indexes, 0 = guild master)
--   ERQ               "who has the event ranks?" (on login)
-- ---------------------------------------------------------------------------

local function rankStore()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.eventRanks = ns.db.eventRanks or {}
    return ns.db.eventRanks, key
end

-- the set of rank indexes that may manage events, or nil while the guild master has not chosen
function D.EventRanks()
    local st, key = rankStore()
    local e = st and st[key]
    if not e or not e.ranks then return nil end
    local set = {}
    for r in e.ranks:gmatch("%d+") do set[tonumber(r)] = true end
    return set, e
end

function D.RankCanManage(rankIndex)
    if type(rankIndex) ~= "number" then return false end
    if rankIndex == 0 then return true end
    local set = D.EventRanks()
    if set then return set[rankIndex] == true end
    return D.RankIsOfficer(rankIndex)
end

function D.ICanManageEvents()
    if not IsInGuild() then return false end
    local _, _, rankIndex = GetGuildInfo("player")
    if rankIndex == 0 then return true end
    if not D.EventRanks() and D.IAmOfficer() then return true end
    return D.RankCanManage(rankIndex)
end

function D.CanManageEvents(name)
    if ns.SameChar(name, ns.Me()) then return D.ICanManageEvents() end
    local m = D.Member(name)
    return m ~= nil and D.RankCanManage(m.rank)
end

local function amGM()
    local _, _, rankIndex = GetGuildInfo("player")
    return rankIndex == 0
end

local function shareRanks()
    local _, e = D.EventRanks()
    if e and e.rev and e.by then ns.Comm.Send(("ER^%s^%d^%s"):format(e.ranks, e.rev, e.by), "ER") end
end

-- the guild master saves the ticked ranks (a list of rank indexes)
function D.SetEventRanks(list)
    if not amGM() then return false end
    local st, key = rankStore()
    if not st then return false end
    local ranks, seen = {}, { [0] = true }
    ranks[1] = "0"
    for _, r in ipairs(list) do
        r = tonumber(r)
        if r and not seen[r] then seen[r] = true ranks[#ranks + 1] = tostring(r) end
    end
    st[key] = { ranks = table.concat(ranks, ","), rev = ns.Now(), by = ns.Me() }
    shareRanks()
    changed()
    return true
end

local rankAnswer
ns.Comm.On("ER", function(sender, p)
    -- someone answered an ERQ: no need for us to
    if rankAnswer then rankAnswer:Cancel() rankAnswer = nil end
    local ranks, rev, by = p[2], tonumber(p[3]), p[4]
    if not ranks or not ranks:match("^[%d,]+$") or not rev or not by or by == "" then return end
    -- set by the guild master; passed on by him or by anyone who may manage events
    local m = D.Member(by)
    if not (m and m.rank == 0) and not ns.SameChar(by, ns.Me()) then return end
    if not ns.SameChar(sender, by) and not D.CanManageEvents(sender) and not D.IsOfficer(sender) then
        -- a newcomer knows no ticked ranks yet: the sender is fine if the list he passes on includes his rank
        local sm = D.Member(sender)
        local ok = false
        if sm then
            for r in ranks:gmatch("%d+") do if tonumber(r) == sm.rank then ok = true end end
        end
        if not ok then return end
    end
    local st, key = rankStore()
    if not st then return end
    local cur = st[key]
    if cur and (cur.rev or 0) >= rev then return end
    st[key] = { ranks = ranks, rev = rev, by = ns.Canon(by) }
    changed()
end)

ns.Comm.On("ERQ", function()
    -- answered by someone whose word the asker accepts: the guild master or a rank that may manage events
    if not D.EventRanks() or rankAnswer or not D.ICanManageEvents() then return end
    rankAnswer = C_Timer.NewTimer(1 + math.random() * 4, function()
        rankAnswer = nil
        shareRanks()
    end)
end)

ns.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(25, function()
        if not ns.IsMember() then return end
        if amGM() then shareRanks() else ns.Comm.Send("ERQ", "ERQ") end
    end)
end)

function D.IAmOfficer()
    if not IsInGuild() then return false end
    if C_GuildInfo and C_GuildInfo.IsGuildOfficer then
        local ok, r = pcall(C_GuildInfo.IsGuildOfficer)
        if ok and r then return true end
    end
    local _, _, rankIndex = GetGuildInfo("player")
    return D.RankIsOfficer(rankIndex)
end

-- the guild master and officers who are online now (roster names, for whispers)
function D.OnlineOfficers()
    local out = {}
    for name, m in pairs(members_()) do
        if m.online and D.RankIsOfficer(m.rank) then out[#out + 1] = { name = m.full or name, rank = m.rank } end
    end
    table.sort(out, function(a, b) return (a.rank or 9) < (b.rank or 9) end)
    local names = {}
    for i, e in ipairs(out) do names[i] = e.name end
    return names
end

function D.IsOfficer(name)
    if ns.SameChar(name, ns.Me()) then return D.IAmOfficer() end
    local m = D.Member(name)
    return m ~= nil and D.RankIsOfficer(m.rank)
end

-- ---------------------------------------------------------------------------
-- classes and specs
-- ---------------------------------------------------------------------------

local ROLE_OF = { TANK = "T", HEALER = "H", DAMAGER = "D" }

function D.ClassInfo(classID)
    if not (GetClassInfo and classID) then return nil end
    local name, file = GetClassInfo(classID)
    if not name then return nil end
    return name, file
end


-- WoW Forever: the game gives one class-wide "spec"; the real three specs are talent trees.
-- Our own list, with ids 9000 + classID * 10 + tree. `marks`: key talents of that tree
-- (the first one is the deepest), used to guess the spec from what the character knows.
local FOREVER_SPECS = {
    WARRIOR = {
        { "Arms",       "Ability_Warrior_SavageBlow",      "D", { 12294, 12289, 12862 } },
        { "Fury",       "Ability_Warrior_InnerRage",       "D", { 23881, 12319, 20500 } },
        { "Protection", "Ability_Warrior_DefensiveStance", "T", { 23922, 29787 } },
    },
    PALADIN = {
        { "Holy",         "Spell_Holy_HolyBolt",     "H", { 1310911, 5923 } },
        { "Protection",   "Spell_Holy_DevotionAura", "T", { 20925, 1311034 } },
        { "Retribution",  "Spell_Holy_AuraOfLight",  "D", { 1310735, 1311084, 1311085 } },
    },
    HUNTER = {
        { "Beast Mastery", "Ability_Hunter_BeastTaming", "D", { 19574, 19621 } },
        { "Marksmanship",  "Ability_Marksmanship",       "D", { 1310687, 19507 } },
        { "Survival",      "Ability_Hunter_SwiftStrike", "D", { 1310533, 19168 } },
    },
    ROGUE = {
        { "Assassination", "Ability_Rogue_Eviscerate", "D", { 1310703, 14186 } },
        { "Combat",        "Ability_BackStab",         "D", { 13750, 18427, 30919 } },
        { "Subtlety",      "Ability_Stealth",          "D", { 1310721, 462708, 1310728 } },
    },
    PRIEST = {
        { "Discipline", "Spell_Holy_WordFortitude",    "H", { 10060, 431622 } },
        { "Holy",       "Spell_Holy_Renew",            "H", { 401859, 14898 } },
        { "Shadow",     "Spell_Shadow_ShadowWordPain", "D", { 15473, 15259, 1310076 } },
    },
    SHAMAN = {
        { "Elemental",   "Spell_Nature_Lightning",       "D", { 408490, 16578 } },
        { "Enhancement", "Spell_Nature_LightningShield", "D", { 425336, 408498 } },
        { "Restoration", "Spell_Nature_MagicImmunity",   "H", { 408521, 16178 } },
    },
    MAGE = {
        { "Arcane", "Spell_Holy_MagicalSentry", "D", { 12042, 15058 } },
        { "Fire",   "Spell_Fire_FireBolt02",    "D", { 11129, 11124 } },
        { "Frost",  "Spell_Frost_FrostBolt02",  "D", { 11426, 11180 } },
    },
    WARLOCK = {
        { "Affliction",  "Spell_Shadow_DeathCoil",     "D", { 1316697, 18271 } },
        { "Demonology",  "Spell_Shadow_Metamorphosis", "D", { 425464, 23785 } },
        { "Destruction", "Spell_Shadow_RainOfFire",    "D", { 412758, 426316 } },
    },
    -- the Feral Combat tree is played two ways: cat (damage) and bear (tank).
    -- tree = talent tree, idx = number in the spec id (kept stable for saved choices)
    DRUID = {
        { "Balance",      "Spell_Nature_StarFall",     "D", { 24858, 16896 },               tree = 1, idx = 1 },
        { "Feral (Cat)",  "Ability_Druid_CatForm",     "D", { 417141, 417051, 1223246 },    tree = 2, idx = 2 },
        { "Feral (Bear)", "Ability_Racial_BearForm",   "T", {},                             tree = 2, idx = 4 },
        { "Restoration",  "Spell_Nature_HealingTouch", "H", { 408120, 17074 },              tree = 3, idx = 3 },
    },
}
local CLASS_IDS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local ownSpecs, ownByID = {}, {}
for file, list in pairs(FOREVER_SPECS) do
    local cid = CLASS_IDS[file]
    ownSpecs[cid] = {}
    for i, s in ipairs(list) do
        local sp = { id = 9000 + cid * 10 + (s.idx or i), name = s[1], icon = "Interface\\Icons\\" .. s[2],
            role = s[3], marks = s[4], tree = s.tree or i }
        ownSpecs[cid][i] = sp
        ownByID[sp.id] = sp
    end
end

-- the roles a class can play, from its specs: a warlock, mage, rogue or hunter only deals
-- damage, a druid can be anything. An unknown class may take any role.
function D.ClassRoles(classID)
    local list = ownSpecs[classID]
    if not list then return { T = true, H = true, D = true } end
    local roles = {}
    for _, sp in ipairs(list) do roles[sp.role] = true end
    return roles
end

function D.RoleAllowed(classID, role)
    if not classID or classID == 0 then return true end
    return D.ClassRoles(classID)[role] == true
end

-- a role the class can play, keeping the asked one when it can
function D.FitRole(classID, role)
    if D.RoleAllowed(classID, role) then return role end
    local roles = D.ClassRoles(classID)
    if roles.D then return "D" end
    if roles.H then return "H" end
    return "T"
end

local function knows(spellID)
    local api = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
    if not api then return false end
    local ok, known = pcall(api, spellID)
    return ok and known == true
end

local specCache = {}
function D.SpecInfo(specID)
    if not specID or specID == 0 then return nil end
    if ownByID[specID] then return ownByID[specID] end
    local c = specCache[specID]
    if c == nil then
        c = false
        local get = GetSpecializationInfoByID
        if get then
            local ok, id, name, _, icon, role = pcall(get, specID)
            if ok and id then c = { id = id, name = name, icon = icon, role = ROLE_OF[role] } end
        end
        specCache[specID] = c
    end
    return c or nil
end

function D.MyClass()
    local _, file, id = UnitClass("player")
    return id, file
end

function D.SpecsOfClass(classID)
    local out = {}
    if not classID then return out end
    local num = (C_SpecializationInfo and C_SpecializationInfo.GetNumSpecializationsForClassID) or GetNumSpecializationsForClassID
    local get = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfoForClassID) or GetSpecializationInfoForClassID
    if not (num and get and classID) then return out end
    local ok, n = pcall(num, classID)
    for i = 1, (ok and n) or 0 do
        local ok2, id, name, _, icon, role = pcall(get, classID, i)
        if ok2 and id then
            out[#out + 1] = { id = id, name = name, icon = icon, role = ROLE_OF[role] }
            specCache[id] = specCache[id] or out[#out]
        end
    end
    -- fewer than two real specs from the game (WoW Forever): use our own list
    if #out < 2 and ownSpecs[classID] then return ownSpecs[classID] end
    return out
end

local mySpecs
function D.MySpecs()
    if not mySpecs or #mySpecs == 0 then mySpecs = D.SpecsOfClass((D.MyClass())) end
    return mySpecs
end

-- my current spec, but only a real spec of my class (never the class-wide "starter" one)
function D.MyCurrentSpec()
    local specs = D.MySpecs()
    local valid = {}
    for _, sp in ipairs(specs) do valid[sp.id] = sp end

    local id
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecialization then
        local idx = C_SpecializationInfo.GetSpecialization()
        if idx then
            local ok, sid = pcall(C_SpecializationInfo.GetSpecializationInfo, idx)
            if ok then id = sid end
        end
    elseif GetSpecialization and GetSpecializationInfo then
        local idx = GetSpecialization()
        if idx then id = GetSpecializationInfo(idx) end
    end
    if id and valid[id] then return valid[id] end

    local me = ns.Me()
    local saved = me and ns.db.mySpec and ns.db.mySpec[me]
    saved = saved and valid[saved]

    -- the spec picked last time wins when it is on the same tree as the guess
    -- (a feral druid picks cat or bear: the talents can't tell)
    local function choose(sp)
        if saved and saved.tree == sp.tree then return saved end
        return sp
    end

    -- our own Forever specs: by key talents the character has learned
    if specs[1] and specs[1].marks then
        local best, bestScore = nil, 0
        for _, sp in ipairs(specs) do
            for n, spellID in ipairs(sp.marks) do
                local score = n == 1 and 30 or 25
                if score > bestScore and knows(spellID) then best, bestScore = sp, score end
            end
        end
        if best then return choose(best) end
    end

    if saved then return saved end

    -- otherwise: the talent tree with the most points
    if GetTalentTabInfo and #specs > 0 then
        local best, bestPts = nil, 0
        for i = 1, #specs do
            local r = { pcall(GetTalentTabInfo, i) }
            if r[1] then
                local pts = (type(r[2]) == "number") and r[6] or r[4]
                if type(pts) == "number" and pts > bestPts then best, bestPts = i, pts end
            end
        end
        if best then
            for _, sp in ipairs(specs) do
                if sp.tree == best then return choose(sp) end
            end
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- serialisation
-- ---------------------------------------------------------------------------

local function num(v) return tonumber(v) or 0 end

local function serSignup(s)
    return ("%s,%d,%d,%s,%d"):format(s.role or "D", s.class or 0, s.spec or 0, s.status or "Y", s.ts or 0)
end

-- descriptions: up to DESC_MAX bytes. The event message carries the first DESC_HEAD bytes
-- (all that older addons know), the rest follows in "ED" parts. Events are compared on the head
-- only: an edit always raises the revision, and a head from an older addon is no change.
D.DESC_MAX, D.DESC_HEAD = 600, 100

-- like ns.Clean, but commas and semicolons are fine in a description
function D.CleanDesc(s, max)
    if type(s) ~= "string" or ns.Secret(s) then return "" end
    s = s:gsub("[%^|~]", " "):gsub("%c", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return ns.Truncate(s, max or D.DESC_MAX)
end

local function serEvent(ev)
    return table.concat({ ev.start or 0, ev.kind or "O", ev.creator or "", ev.title or "",
        ns.Truncate(ev.desc or "", D.DESC_HEAD), ev.deleted and 1 or 0 }, "^")
end

function D.SignupHash(ev)
    local names = {}
    for n in pairs(ev.signups or {}) do names[#names + 1] = n end
    table.sort(names)
    local parts = {}
    for i, n in ipairs(names) do parts[i] = n .. ":" .. serSignup(ev.signups[n]) end
    return ns.Hash(table.concat(parts, ";"))
end

local function validSignup(s)
    return (D.ROLE[s.role] or s.role == "X") and D.STATUS[s.status] and s.ts > 0
end

-- newer change wins; ties are broken by content so everybody ends up with the same
local function newer(aTime, aSer, bTime, bSer)
    if aTime ~= bTime then return aTime > bTime end
    return aSer > bSer
end

local function stub(store, id)
    local ev = store[id]
    if not ev then
        ev = { id = id, rev = 0, signups = {}, seen = ns.Now() }
        store[id] = ev
    end
    ev.signups = ev.signups or {}
    return ev
end

-- returns true when something changed
function D.ApplyEvent(e)
    local store = D.Store()
    if not store or not e.id or e.id == "" then return false end
    local cur = store[e.id]
    if cur and (cur.rev or 0) > 0 and not newer(e.rev, serEvent(e), cur.rev, serEvent(cur)) then return false end
    cur = stub(store, e.id)
    cur.rev, cur.start, cur.kind, cur.creator = e.rev, e.start, e.kind, e.creator
    cur.title, cur.desc, cur.deleted, cur.seen = e.title, e.desc, e.deleted, nil
    return true
end

function D.ApplySignup(id, name, s)
    if id == ROLES_ID then D.RolesDoc() end
    local store = D.Store()
    if not store or not validSignup(s) then return false end
    local ev = stub(store, id)
    local cur = ev.signups[name]
    if cur and not newer(s.ts, serSignup(s), cur.ts, serSignup(cur)) then return false end
    ev.signups[name] = s
    return true
end

-- ---------------------------------------------------------------------------
-- sending
-- ---------------------------------------------------------------------------

local Comm = ns.Comm

local function eventLine(ev)
    if ev.deleted then
        return ("X^%s^%d^%s"):format(ev.id, ev.rev, ev.creator or "")
    end
    local desc = ev.desc or ""
    local head = ns.Truncate(desc, D.DESC_HEAD)
    local line = ("E^%s^%d^%d^%s^%s^%s^%s"):format(ev.id, ev.rev, ev.start, ev.kind, ev.creator or "", ev.title or "", head)
    if #head < #desc then line = line .. "^" .. #D.DescParts(desc) end
    return line
end

-- the whole description in parts that fit a message, cut between letters
local PART = 180
function D.DescParts(desc)
    local parts, rest = {}, desc or ""
    while #rest > 0 do
        local p = ns.Truncate(rest, PART)
        if p == "" then break end
        parts[#parts + 1] = p
        rest = rest:sub(#p + 1)
    end
    return parts
end

local function shortFor(name)
    return ns.Canon(name) or name
end

local lastFull = {}
function D.SendFull(id, force, minGap)
    local store = D.Store()
    local ev = store and store[id]
    if not ev or (ev.rev or 0) == 0 then return end
    local now = GetTime()
    if not force and lastFull[id] and now - lastFull[id] < (minGap or 20) then return end
    lastFull[id] = now

    if id ~= ROLES_ID then
        Comm.Send(eventLine(ev))
        local desc = ev.desc or ""
        if not ev.deleted and #desc > D.DESC_HEAD then
            local parts = D.DescParts(desc)
            for i, p in ipairs(parts) do
                Comm.Send(("ED^%s^%d^%d^%d^%s"):format(id, ev.rev, i, #parts, p))
            end
        end
    end
    if not ev.deleted then
        local head = "L^" .. id .. "^"
        local recs = {}
        local size = #head
        local function flush()
            if #recs > 0 then Comm.Send(head .. table.concat(recs, ";")) end
            recs, size = {}, #head
        end
        for name, s in pairs(ev.signups) do
            local rec = shortFor(name) .. "," .. serSignup(s)
            if size + #rec + 1 > 245 then flush() end
            recs[#recs + 1] = rec
            size = size + #rec + 1
        end
        flush()
    end
    Comm.Send(("F^%s^%s"):format(id, D.SignupHash(ev)))
end

local function newID()
    local me = ns.Me() or "?"
    return ("%x%s"):format(ns.Now(), ns.Hash(me .. GetTime() .. math.random()):sub(1, 4))
end

-- create (fields.id == nil) or edit an event; officers only
function D.Save(fields)
    if not D.ICanManageEvents() then return nil, "Твоє звання не може створювати події" end
    local store = D.Store()
    if not store then return nil, "Ти не в гільдії" end
    local old = fields.id and store[fields.id]
    local ev = {
        id = fields.id or newID(),
        rev = math.max(ns.Now(), old and (old.rev or 0) + 1 or 0),
        start = fields.start,
        kind = D.KIND[fields.kind] and fields.kind or "O",
        creator = old and old.creator or ns.Me(),
        title = ns.Clean(fields.title, 48),
        desc = D.CleanDesc(fields.desc, D.DESC_MAX),
    }
    if ev.title == "" then return nil, "Вкажи назву" end
    D.ApplyEvent(ev)
    D.SendFull(ev.id, true)
    changed()
    return ev.id
end

function D.Delete(id)
    if not D.ICanManageEvents() then return end
    local store = D.Store()
    local ev = store and store[id]
    if not ev then return end
    local e = { id = id, rev = math.max(ns.Now(), (ev.rev or 0) + 1), start = ev.start, kind = ev.kind,
        creator = ns.Me(), title = ev.title, desc = ev.desc, deleted = true }
    D.ApplyEvent(e)
    D.SendFull(id, true)
    changed()
end

-- sign someone up (yourself, or anyone when you are an officer)
function D.SetSignup(id, name, role, classID, specID, status)
    if name ~= ns.Me() and not D.IAmOfficer() then return end
    if role ~= "X" and not D.RoleAllowed(classID, role) then return end     -- no tank warlocks
    local ev = D.Get(id)
    if not ev then return end
    local cur = ev.signups[name]
    local s = { role = role, class = classID or 0, spec = specID or 0, status = status,
        ts = math.max(ns.Now(), cur and cur.ts + 1 or 0) }
    if not D.ApplySignup(id, name, s) then return end
    Comm.Send(("S^%s^%s^%s^%d^%d^%s^%d"):format(id, name, s.role, s.class, s.spec, s.status, s.ts), "S" .. id .. name)
    changed()
end

-- ---------------------------------------------------------------------------
-- receiving
-- ---------------------------------------------------------------------------

local function senderMayWriteEvent(sender, creator)
    -- someone who may manage events, or anybody passing on an event such a person made
    -- (officers too, so events from clients that don't know the ticked ranks yet still pass)
    return D.CanManageEvents(sender) or D.IsOfficer(sender)
        or (creator ~= "" and (D.CanManageEvents(creator) or D.IsOfficer(creator)))
end

Comm.On("E", function(sender, p)
    local e = { id = p[2], rev = num(p[3]), start = num(p[4]), kind = p[5], creator = p[6],
        title = ns.Clean(p[7], 48), desc = D.CleanDesc(p[8], D.DESC_HEAD) }
    if e.rev <= 0 or e.start <= 0 or not D.KIND[e.kind] or e.title == "" then return end
    if not senderMayWriteEvent(sender, e.creator) then return end
    -- the same revision can only differ in a cut description (older addons): keep ours
    local cur = D.Store() and D.Store()[e.id]
    if cur and cur.rev == e.rev and not cur.deleted and cur.start == e.start and cur.kind == e.kind
        and cur.title == e.title then
        return
    end
    if D.ApplyEvent(e) then changed() end
end)

-- the rest of a long description: ED^id^rev^part^parts^text
local descParts = {}        -- [id] = { rev, n, got = { [i] = text } }
Comm.On("ED", function(sender, p)
    local id, rev, i, n = p[2], num(p[3]), num(p[4]), num(p[5])
    if not id or rev <= 0 or i < 1 or n < 1 or i > n or n > 8 then return end
    local ev = D.Get(id)
    if not ev or ev.rev ~= rev or ev.deleted then return end
    if not senderMayWriteEvent(sender, ev.creator or "") then return end
    local d = descParts[id]
    if not d or d.rev ~= rev or d.n ~= n then
        d = { rev = rev, n = n, got = {} }
        descParts[id] = d
    end
    d.got[i] = (p[6] or ""):gsub("[%^|~]", " "):gsub("%c", " ")
    for k = 1, n do if not d.got[k] then return end end
    descParts[id] = nil
    local full = D.CleanDesc(table.concat(d.got), D.DESC_MAX)
    if full ~= ev.desc and #full >= #(ev.desc or "") then
        ev.desc = full
        changed()
    end
end)

Comm.On("X", function(sender, p)
    local store = D.Store()
    if not store then return end
    local by = p[4] or ""
    if not senderMayWriteEvent(sender, by) then return end
    local cur = store[p[2]]
    local e = { id = p[2], rev = num(p[3]), start = cur and cur.start or 0, kind = cur and cur.kind or "O",
        creator = by, title = cur and cur.title or "", desc = cur and cur.desc or "", deleted = true }
    if e.rev > 0 and D.ApplyEvent(e) then changed() end
end)

local function parseSignup(role, class, spec, status, ts)
    return { role = role, class = num(class), spec = num(spec), status = status, ts = num(ts) }
end

Comm.On("S", function(sender, p)
    local name = ns.Canon(p[3])
    if not name then return end
    if not ns.SameChar(name, sender) and not D.IsOfficer(sender) then return end
    if D.ApplySignup(p[2], name, parseSignup(p[4], p[5], p[6], p[7], p[8])) then changed() end
end)

Comm.On("L", function(sender, p)
    local any = false
    for rec in (p[3] or ""):gmatch("[^;]+") do
        local f = ns.Split(rec, ",")
        local name = ns.Canon(f[1])
        if name and D.ApplySignup(p[2], name, parseSignup(f[2], f[3], f[4], f[5], f[6])) then any = true end
    end
    if any then changed() end
end)

-- ---------------------------------------------------------------------------
-- catching up after being offline
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- member roles
-- ---------------------------------------------------------------------------

function D.RolesDoc()
    local store = D.Store()
    if not store then return nil end
    local doc = store[ROLES_ID]
    if not doc or (doc.rev or 0) == 0 then
        doc = doc or {}
        doc.id, doc.rev, doc.start, doc.kind = ROLES_ID, 1, 0, "O"
        doc.title, doc.desc, doc.creator, doc.seen = "", "", "", nil
        doc.signups = doc.signups or {}
        store[ROLES_ID] = doc
    end
    return doc
end

local function realSpec(id)
    return (id and id ~= 0 and D.SpecInfo(id)) and id or nil
end

-- main spec id, second spec id (or nil)
function D.GetMemberSpecs(name)
    local doc = D.RolesDoc()
    name = ns.Canon(name)
    local s = doc and name and doc.signups[name]
    if not s then return nil, nil end
    return realSpec(s.class), realSpec(s.spec)
end

-- role of the main spec ("T", "H", "D" or nil)
function D.GetMainRole(name)
    local main = D.GetMemberSpecs(name)
    local sp = main and D.SpecInfo(main)
    return sp and sp.role or nil
end

function D.ClassIDOf(classFile)
    if CLASS_IDS[classFile] then return CLASS_IDS[classFile] end
    if GetClassInfo then
        for id = 1, 13 do
            local _, file = GetClassInfo(id)
            if file == classFile then return id end
        end
    end
end

function D.CanEditRoles(name)
    return ns.SameChar(name, ns.Me()) or D.IAmOfficer()
end

function D.SetMemberSpecs(name, main, second)
    name = ns.Canon(name)
    if not name or not D.CanEditRoles(name) then return end
    if not D.RolesDoc() then return end
    if ns.SameChar(name, ns.Me()) then name = ns.Me() end
    local sp = main and D.SpecInfo(main)
    D.SetSignup(ROLES_ID, name, (sp and sp.role) or "X", main or 0, second or 0, "Y")
end

local function syncList()
    local out, store = {}, D.Store()
    if not store then return out end
    local now = ns.Now()
    for id, ev in pairs(store) do
        if (ev.rev or 0) > 0 and (id == ROLES_ID or (ev.deleted and ev.rev >= now - FORGET_DELETED)
            or (not ev.deleted and (ev.start or 0) >= keepFrom(now))) then
            out[#out + 1] = ev
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function entry(ev)
    return ("%s.%d.%s"):format(ev.id, ev.rev, ev.deleted and "x" or D.SignupHash(ev))
end

function D.Digest()
    local parts = {}
    for i, ev in ipairs(syncList()) do parts[i] = entry(ev) end
    return ns.Hash(table.concat(parts, ","))
end

local summaryTimer
local function sendSummary()
    summaryTimer = nil
    local dig = D.Digest()
    local head = "I^" .. dig .. "^"
    local chunk, size = {}, #head
    local list = syncList()
    if #list == 0 then Comm.Send(head, "I") return end
    for _, ev in ipairs(list) do
        local e = entry(ev)
        if size + #e + 1 > 245 then
            Comm.Send(head .. table.concat(chunk, ","))
            chunk, size = {}, #head
        end
        chunk[#chunk + 1] = e
        size = size + #e + 1
    end
    if #chunk > 0 then Comm.Send(head .. table.concat(chunk, ",")) end
end

-- answer after a short random wait, unless someone with the same data answers first
local function scheduleSummary()
    if summaryTimer then return end
    local officer = D.IAmOfficer()
    local delay = officer and (1 + math.random() * 2) or (3 + math.random() * 5)
    summaryTimer = C_Timer.NewTimer(delay, sendSummary)
end
local function cancelSummary()
    if summaryTimer then summaryTimer:Cancel() summaryTimer = nil end
end

local asked = {}   -- [id] = GetTime() of the last request anybody made
local function requestFull(id, target)
    if asked[id] and GetTime() - asked[id] < 15 then return end
    asked[id] = GetTime()
    Comm.Send(("R^%s^%s"):format(id, target))
end

Comm.On("Q", function(_, p)
    if p[2] ~= D.Digest() then scheduleSummary() end
end)

local heard = {}   -- [sender] = { dig, set } for a summary arriving in several parts
Comm.On("I", function(sender, p)
    local dig = p[2]
    local mine = D.Digest()
    if dig == mine then cancelSummary() return end
    local store = D.Store()
    if not store then return end

    local h = heard[sender]
    if not h or h.dig ~= dig then
        h = { dig = dig, set = {} }
        heard[sender] = h
        -- once the whole summary is in: do they lack anything I have?
        C_Timer.After(3, function()
            heard[sender] = nil
            for _, ev in ipairs(syncList()) do
                local theirs = h.set[ev.id]
                if not theirs or theirs < ev.rev then scheduleSummary() return end
            end
        end)
    end

    for e in (p[3] or ""):gmatch("[^,]+") do
        local id, rev, hash = e:match("^([^%.]+)%.(%d+)%.(%w+)$")
        if id then
            rev = tonumber(rev)
            h.set[id] = rev
            local cur = store[id]
            if not cur or (cur.rev or 0) < rev then
                requestFull(id, sender)
            elseif cur.rev == rev and not cur.deleted and hash ~= "x" and hash ~= D.SignupHash(cur) then
                requestFull(id, sender)
            end
        end
    end
end)

Comm.On("R", function(sender, p)
    local id, target = p[2], p[3]
    asked[id] = GetTime()
    if ns.SameChar(target, ns.Me()) then D.SendFull(id, false, 3) end
end)

-- after their full event: if I still know signups they don't, send mine back
Comm.On("F", function(_, p)
    local ev = D.Get(p[2])
    if ev and D.SignupHash(ev) ~= p[3] then
        C_Timer.After(1 + math.random() * 3, function() D.SendFull(p[2]) end)
    end
end)

-- ---------------------------------------------------------------------------
-- reminders
-- ---------------------------------------------------------------------------

local function remind(ev, mine)
    local mins = math.max(1, math.floor((ev.start - ns.Now()) / 60 + 0.5))
    local text
    if mine then
        text = ("Через %d хв: %s"):format(mins, ev.title)
    else
        text = ("Через %d хв: %s — ти ще не записався"):format(mins, ev.title)
    end
    if RaidNotice_AddMessage and RaidWarningFrame then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.5, b = 0 })
    end
    PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
    ns.Print(text .. "  |cff8c8c8c(/sjt events)|r")
end

local function checkReminders()
    if ns.db.remind == false or not ns.IsMember() then return end
    local me = ns.Me()
    if not me then return end
    ns.db.reminded = ns.db.reminded or {}
    local done = ns.db.reminded[me] or {}
    ns.db.reminded[me] = done
    local now = ns.Now()
    for id, t in pairs(done) do
        if t < now - 86400 then done[id] = nil end
    end
    for _, ev in ipairs(D.List()) do
        if not done[ev.id] and ev.start > now and ev.start - now <= REMIND_BEFORE then
            done[ev.id] = ev.start
            local s = ev.signups[me]
            if not (s and s.status == "N") then remind(ev, s) end
        end
    end
end

-- ---------------------------------------------------------------------------
-- start-up
-- ---------------------------------------------------------------------------

-- ask the others for what changed (the refresh button)
function D.Sync()
    if not IsInGuild() then return end
    prune()
    Comm.Send("Q^" .. D.Digest(), "Q")
    changed()
end

local started = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if started then return end
    started = true
    C_Timer.After(12, function()
        if not IsInGuild() then return end
        prune()
        Comm.Send("Q^" .. D.Digest(), "Q")
        checkReminders()
    end)
    C_Timer.NewTicker(20, checkReminders)
end)

-- events I joined while their data was still loading show up once the guild is known
ns.On("PLAYER_GUILD_UPDATE", function() changed() end)
