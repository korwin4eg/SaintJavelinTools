local _, ns = ...

-- Raid check: who in the raid has a flask, which elixirs, which food buff, the class buffs
-- (priest, druid, mage, the paladin blessings Might, Wisdom, Kings), and how long each has left. A separate window; for the raid leader a button at the top of the screen, and
-- Ctrl+click on the minimap button.
--
-- Buffs are read from each raid member's auras. When the game hides another player's auras
-- (it can, in some places), members with the addon report their own:
--   BQ                      "raid members: tell me your buffs"
--   BF^name^list            list: kind:spellID:secondsLeft separated by ","  (kind f, e or w)

local RC = {}
ns.RaidCheck = RC

local UI = ns.UI
local C = UI.C

-- flasks and elixirs by the spell their buff has (game data: English names in comments).
-- Alchemy recipes in the guild catalog add more: an item's use spell is its buff.
local KNOWN = {
    [17626] = "f", -- Flask of the Titans
    [17627] = "f", -- Flask of Distilled Wisdom
    [17628] = "f", -- Flask of Supreme Power
    [17629] = "f", -- Flask of Chromatic Resistance
    [17624] = "f", -- Flask of Petrification
    [17538] = "e", -- Elixir of the Mongoose
    [11405] = "e", -- Elixir of the Giants
    [11334] = "e", -- Elixir of Greater Agility
    [11396] = "e", -- Elixir of Greater Intellect
    [3593]  = "e", -- Elixir of Fortitude
    [11348] = "e", -- Elixir of Superior Defense
    [17539] = "e", -- Greater Arcane Elixir
    [11474] = "e", -- Elixir of Shadow Power
    [26276] = "e", -- Elixir of Greater Firepower
    [21920] = "e", -- Elixir of Frost Power
    [7844]  = "e", -- Elixir of Firepower
    [11390] = "e", -- Arcane Elixir
    [24363] = "e", -- Mageblood Potion
    [17535] = "e", -- Elixir of the Sages
    [11371] = "e", -- Gift of Arthas
    [24361] = "e", -- Major Troll's Blood Potion
}
-- WoW Forever has nine raid flasks: the five above and four new Natural ones (Natural Accuracy,
-- Aggression, Precision, Swiftness), whose spell ids are not listed here. A flask is also known
-- by its English buff name, and every flask or elixir seen is learned for good (also from other
-- players' reports), so clients in other languages know it too.
local FLASK_AURAS = { ["Distilled Wisdom"] = true, ["Supreme Power"] = true,
    ["Chromatic Resistance"] = true, ["Petrification"] = true }
local function flaskByName(name)
    if type(name) ~= "string" then return false end
    return name:find("^Flask") ~= nil or FLASK_AURAS[name] or name:match("^Natural %a+$") ~= nil
end
local function learned()
    ns.db.consumableSpells = ns.db.consumableSpells or {}
    return ns.db.consumableSpells
end
local function learn(id, kind)
    if type(id) == "number" and id > 0 and (kind == "f" or kind == "e") and not KNOWN[id] then
        learned()[id] = kind
    end
end

-- a "Well Fed" buff: its name in this client's language comes from a spell that has it
local WELL_FED_SPELL = 19705

-- class raid buffs that run out (auras are not checked): recognised by name, every rank shares it;
-- the names come from this client, so any language works. class: who casts it (for "nobody can")
local RAID_BUFFS = {
    { key = "fort",   label = "Стійк.",  class = "PRIEST", spells = { 1243, 21562 } },   -- Power Word: Fortitude, Prayer of Fortitude
    { key = "spirit", label = "Дух",     class = "PRIEST", spells = { 14752, 27681 } },  -- Divine Spirit, Prayer of Spirit
    { key = "shadow", label = "Тінь",    class = "PRIEST", spells = { 976, 27683 } },    -- Shadow Protection, Prayer of Shadow Protection
    { key = "motw",   label = "Друїд",   class = "DRUID",  spells = { 1126, 21849 } },   -- Mark of the Wild, Gift of the Wild
    { key = "int",    label = "Інт.",    class = "MAGE",   spells = { 1459, 23028 } },   -- Arcane Intellect, Arcane Brilliance
    -- paladin blessings in Forever (Salvation and Sanctuary are gone, Light is not in its lists): one place each
    { key = "might",  label = "Might",   class = "PALADIN", spells = { 19740, 25782 } }, -- Blessing of Might, Greater Blessing of Might
    { key = "wisdom", label = "Wisdom",  class = "PALADIN", spells = { 19742, 25894 } }, -- Blessing of Wisdom, Greater Blessing of Wisdom
    { key = "kings",  label = "Kings",   class = "PALADIN", spells = { 20217, 25898 } }, -- Blessing of Kings, Greater Blessing of Kings
}
local buffByName                -- [localized name] = raid buff key

local frame, rows, button
local reports = {}            -- [name] = { at = GetTime(), list = { {kind, spell, left} } }
local wellFedName, catalogKinds, catalogBuilt

local function spellName(id)
    local get = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    local ok, n = pcall(get, id)
    return ok and type(n) == "string" and n or nil
end

local function spellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, t = pcall(C_Spell.GetSpellTexture, id)
        if ok and t then return t end
    end
    if GetSpellTexture then return GetSpellTexture(id) end
end

-- flask/elixir kinds from the guild's Alchemy recipes: their items' use spells
local catalogRetry = 0
local function buildCatalogKinds()
    catalogKinds = {}
    local missing = false
    local R = ns.RecipesData
    local s = R and R.Store()
    if not s then return end
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    for key, c in pairs(s.catalog or {}) do
        if c.prof == 171 and c.item and c.item > 0 and getSpell then
            local en = R.EnglishRecipeName(key) or ""
            local kind = en:find("Flask", 1, true) and "f" or (en:find("Elixir", 1, true) and "e") or nil
            if kind then
                local ok, _, id = pcall(getSpell, c.item)
                if ok and id then catalogKinds[id] = kind else missing = true end
            end
        end
    end
    catalogBuilt = true
    -- an item the game had not loaded yet: try again in a while
    if missing then catalogRetry = GetTime() + 30 end
end

local function buildBuffNames()
    buffByName = {}
    for _, b in ipairs(RAID_BUFFS) do
        for _, id in ipairs(b.spells) do
            local n = spellName(id)
            if n then buffByName[n] = b.key end
        end
    end
end

local function kindOf(spellID, name)
    if KNOWN[spellID] then return KNOWN[spellID] end
    if not buffByName then buildBuffNames() end
    local rb = name and buffByName[name]
    if rb then return rb end
    if not catalogBuilt or (catalogRetry > 0 and GetTime() > catalogRetry) then
        catalogRetry = 0
        buildCatalogKinds()
    end
    if catalogKinds[spellID] then return catalogKinds[spellID] end
    local l = learned()[spellID]
    if l then return l end
    if flaskByName(name) then
        learn(spellID, "f")
        return "f"
    end
    wellFedName = wellFedName or spellName(WELL_FED_SPELL)
    if wellFedName and name == wellFedName then return "w" end
    return nil
end

-- the buffs of one unit: { f = {spell, left, icon, name}, e = { ... }, w = {...} }, or nil when hidden
local function scanUnit(unit)
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
    local out = { e = {}, rb = {} }
    local now = GetTime()
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok or not a then break end
        local id, name = a.spellId, a.name
        if ns.Secret(id) or ns.Secret(name) then return nil end      -- hidden: ask the player instead
        local kind = kindOf(id, name)
        if kind then
            local exp = a.expirationTime
            local left = (type(exp) == "number" and not ns.Secret(exp) and exp > 0) and math.max(0, exp - now) or nil
            local b = { spell = id, left = left, icon = a.icon, name = name }
            if kind == "e" then table.insert(out.e, b)
            elseif kind == "f" or kind == "w" then out[kind] = b
            else out.rb[kind] = b end
        end
    end
    return out
end

-- a report from a player's own addon, as the same table
local function fromReport(name)
    local r = reports[ns.Canon(name)]
    if not r or GetTime() - r.at > 120 then return nil end
    local out = { e = {}, rb = {}, reported = true }
    local passed = GetTime() - r.at
    out.oilKnown = true                     -- the player's addon answered: no oil means none
    for _, b in ipairs(r.list) do
        if b[1] == "o" then
            out.oil = { enchant = b[2], left = b[3] and math.max(0, b[3] - passed) or nil, name = b[4] }
        end
        local x = { spell = b[2], left = b[3] and math.max(0, b[3] - passed) or nil, icon = spellIcon(b[2]), name = spellName(b[2]) }
        if b[1] == "f" or b[1] == "e" then learn(b[2], b[1]) end
        if b[1] == "o" then
            -- done above
        elseif b[1] == "e" then table.insert(out.e, x)
        elseif b[1] == "f" or b[1] == "w" then out[b[1]] = x
        else
            -- a class buff: which one, by its name here
            if not buffByName then buildBuffNames() end
            local k = x.name and buffByName[x.name]
            if k then out.rb[k] = x end
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- weapon oils and stones: a temporary enchant on the weapon, not a buff. The game tells it only
-- about yourself, so other players' come from their addons.
-- ---------------------------------------------------------------------------

-- WoW Forever weapon oils and stones: English name -> item (for the icon). Forever has three
-- ranks of Mana Oil (Minor 20, Lesser 40, Brilliant 45) and four of Wizard Oil, all 30 minutes.
local OILS = {
    ["Minor Mana Oil"] = 20745, ["Lesser Mana Oil"] = 20747, ["Brilliant Mana Oil"] = 20748,
    ["Minor Wizard Oil"] = 20744, ["Lesser Wizard Oil"] = 20746, ["Wizard Oil"] = 20750,
    ["Brilliant Wizard Oil"] = 20749,
    ["Shadow Oil"] = 3824, ["Frost Oil"] = 3829,
    ["Rough Sharpening Stone"] = 2862, ["Coarse Sharpening Stone"] = 2863,
    ["Heavy Sharpening Stone"] = 2871, ["Solid Sharpening Stone"] = 7964,
    ["Dense Sharpening Stone"] = 12404, ["Elemental Sharpening Stone"] = 18262,
    ["Rough Weightstone"] = 3239, ["Coarse Weightstone"] = 3240, ["Heavy Weightstone"] = 3241,
    ["Solid Weightstone"] = 7965, ["Dense Weightstone"] = 12643,
}
-- the oils' enchant ids: the English name on any client language
local OIL_ENCHANTS = {
    [2623] = "Minor Wizard Oil", [2624] = "Minor Mana Oil", [2625] = "Lesser Mana Oil",
    [2626] = "Lesser Wizard Oil", [2627] = "Wizard Oil", [2628] = "Brilliant Wizard Oil",
    [2629] = "Brilliant Mana Oil",
}
-- a name the table lacks: the icon by kind
local OIL_KINDS = { { "Mana Oil", 20747 }, { "Wizard Oil", 20750 }, { "Sharpening", 12404 },
    { "Weightstone", 12643 }, { "Oil", 20747 } }
local OIL_DEFAULT_ITEM = 20747

local function itemIcon(id)
    local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    local ok, t = pcall(get, id)
    return ok and t or nil
end

function RC.OilIcon(name)
    if name and OILS[name] then return itemIcon(OILS[name]) end
    for _, o in ipairs(OIL_KINDS) do
        if name and name:find(o[1], 1, true) then return itemIcon(o[2]) end
    end
    return itemIcon(OIL_DEFAULT_ITEM)
end

-- my main-hand temporary enchant: { enchant, left, name } or nil
local function myWeapon()
    if not GetWeaponEnchantInfo then return nil end
    local ok, has, expMs, _, enchantID = pcall(GetWeaponEnchantInfo)
    -- hidden values (some fights) can be neither tested nor read
    if not ok or ns.Secret(has) or ns.Secret(expMs) or ns.Secret(enchantID) then return nil end
    if not has then return nil end
    local name
    -- the enchant's name from the weapon's tooltip: "Brilliant Mana Oil (29 min)"
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", 16)
        if ok and type(data) == "table" and data.lines then
            for _, l in ipairs(data.lines) do
                local t = l.leftText
                if type(t) == "string" and not ns.Secret(t) then
                    local n = t:match("^(.-) %(%d+ [^%)]+%)$")
                    if n then name = n break end
                end
            end
        end
    end
    -- a known enchant: its English name, whatever the client language
    if enchantID and OIL_ENCHANTS[enchantID] then name = OIL_ENCHANTS[enchantID] end
    -- game data stays English: another language's name is not sent
    if name and name:find("[\128-\255]") then name = nil end
    return { enchant = enchantID or 0, left = (expMs or 0) / 1000, name = name }
end

-- ---------------------------------------------------------------------------
-- reports between addons
-- ---------------------------------------------------------------------------

local function myList()
    local s = scanUnit("player")
    if not s then return "" end
    local parts = {}
    local function add(kind, b)
        parts[#parts + 1] = ("%s:%d:%d"):format(kind, b.spell, math.floor(b.left or 0))
    end
    if s.f then add("f", s.f) end
    for _, b in ipairs(s.e) do add("e", b) end
    if s.w then add("w", s.w) end
    for _, b in pairs(s.rb) do add("b", b) end
    local w = myWeapon()
    if w then
        local name = (w.name or ""):gsub("[:,%^]", "")
        parts[#parts + 1] = ("o:%d:%d:%s"):format(w.enchant, math.floor(w.left), name)
    end
    return table.concat(parts, ",")
end

ns.Comm.On("BQ", function(sender)
    -- only to someone in my raid
    if not IsInRaid() or not UnitInRaid(ns.Short(sender) or "") and not UnitInRaid(sender) then return end
    C_Timer.After(math.random() * 2, function()
        ns.Comm.Send(("BF^%s^%s"):format(ns.Canon(ns.Me()) or "", myList()), "BF")
    end)
end)

ns.Comm.On("BF", function(sender, p)
    if not ns.SameChar(sender, p[2]) then return end
    local list = {}
    for part in (p[3] or ""):gmatch("[^,]+") do
        local kind, id, left = part:match("^([fewb]):(%d+):(%d+)$")
        if kind then
            list[#list + 1] = { kind, tonumber(id), tonumber(left) }
        else
            local eid, sec, name = part:match("^o:(%d+):(%d+):?(.*)$")
            if eid then list[#list + 1] = { "o", tonumber(eid), tonumber(sec), name ~= "" and name or nil } end
        end
    end
    reports[ns.Canon(sender)] = { at = GetTime(), list = list }
    if frame and frame:IsShown() then RC.Refresh() end
end)

-- ---------------------------------------------------------------------------
-- the window
-- ---------------------------------------------------------------------------

local ROW_H = 26
local CELL_W, SLOT_STEP = 46, 48       -- a buff: icon + time; slots side by side
-- hours as h:mm (1:59), then whole minutes rounded up as the game shows them, then seconds
local function fmtLeft(sec)
    if not sec then return "" end
    if sec >= 3600 then
        local m = math.floor(sec / 60)
        return ("%d:%02d"):format(math.floor(m / 60), m % 60)
    end
    if sec >= 60 then return ("%dхв"):format(math.ceil(sec / 60)) end
    return ("%dс"):format(math.floor(sec))
end
local function leftColor(sec)
    if not sec then return 1, 1, 1 end
    if sec < 300 then return 1, 0.35, 0.35 end
    if sec < 900 then return 1, 0.82, 0 end
    return 0.4, 1, 0.4
end

local function buffIcon(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(CELL_W, ROW_H - 4)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetSize(18, 18)
    b.tex:SetPoint("LEFT")
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.time = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.time:SetPoint("LEFT", b.tex, "RIGHT", 2, 0)
    b:EnableMouse(true)
    b:SetScript("OnEnter", function(self)
        if not self.spell and not self.label then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.spell then
            pcall(GameTooltip.SetSpellByID, GameTooltip, self.spell)
        else
            GameTooltip:AddLine(self.label, 1, 1, 1)
        end
        if self.left then GameTooltip:AddLine(("Лишилось: %s"):format(fmtLeft(self.left)), 1, 1, 1) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function setBuff(w, b)
    if not b then w:Hide() return end
    w.spell, w.left, w.label = b.spell, b.left, b.label
    w.tex:SetTexture(b.icon or (b.spell and spellIcon(b.spell)) or 134400)
    w.time:SetText(fmtLeft(b.left))
    w.time:SetTextColor(leftColor(b.left))
    w:Show()
end

local function missing(fs, text)
    fs:SetText(text)
    fs:Show()
end

local ELIXIR_SLOTS = 3
-- columns: x = where it starts (its left line), w = its width; cells are centred in it
local COLS = { ready = 4, name = 26 }
local COLDEF = {
    flask   = { x = 160, w = 64 },
    elixirs = { x = 224, w = 3 * SLOT_STEP + 6 },
    food    = { x = 374, w = 64 },
}
COLDEF.oil = { x = 438, w = 64 }
local x0 = 502
for k, b in ipairs(RAID_BUFFS) do
    COLDEF[b.key] = { x = x0 + (k - 1) * 62, w = 62 }
end
local TABLE_W = x0 + #RAID_BUFFS * 62 + 4
local function cellX(col, slots)
    local d = COLDEF[col]
    local used = (slots or 1) * SLOT_STEP - (SLOT_STEP - CELL_W)
    return d.x + math.floor((d.w - used) / 2)
end
local function missingText(r, col)
    local d = COLDEF[col]
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
    fs:SetPoint("LEFT", d.x, 0)
    fs:SetWidth(d.w)
    fs:SetJustifyH("CENTER")
    return fs
end

local function makeRow(parent, i)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT")
    -- stripes: one row darker, the next lighter, so a missing buff is easy to follow to its player
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if i % 2 == 1 then bg:SetColorTexture(1, 1, 1, 0.07) else bg:SetColorTexture(0, 0, 0, 0.35) end
    local hl = r:CreateTexture(nil, "BORDER")
    hl:SetAllPoints()
    hl:SetColorTexture(0.3, 0.6, 1, 0.15)
    hl:Hide()
    r:EnableMouse(true)
    r:SetScript("OnEnter", function() hl:Show() end)
    r:SetScript("OnLeave", function() hl:Hide() end)
    r.ready = r:CreateTexture(nil, "ARTWORK")
    r.ready:SetSize(16, 16)
    r.ready:SetPoint("LEFT", COLS.ready, 0)
    r.ready:Hide()
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.name:SetPoint("LEFT", COLS.name, 0)
    r.name:SetWidth(COLDEF.flask.x - COLS.name - 8)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.flask = buffIcon(r)
    r.flask:SetPoint("LEFT", cellX("flask"), 0)
    r.noFlask = missingText(r, "flask")
    r.elix = {}
    local ex = cellX("elixirs", ELIXIR_SLOTS)
    for k = 1, ELIXIR_SLOTS do
        r.elix[k] = buffIcon(r)
        r.elix[k]:SetPoint("LEFT", ex + (k - 1) * SLOT_STEP, 0)
    end
    r.noElix = missingText(r, "elixirs")
    r.food = buffIcon(r)
    r.food:SetPoint("LEFT", cellX("food"), 0)
    r.noFood = missingText(r, "food")
    r.oil = buffIcon(r)
    r.oil:SetPoint("LEFT", cellX("oil"), 0)
    r.noOil = missingText(r, "oil")
    -- class buffs and blessings: one column each
    r.rb, r.noRb = {}, {}
    for _, b in ipairs(RAID_BUFFS) do
        r.rb[b.key] = buffIcon(r)
        r.rb[b.key]:SetPoint("LEFT", cellX(b.key), 0)
        r.noRb[b.key] = missingText(r, b.key)
    end
    r.note = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.note:SetPoint("LEFT", COLDEF.flask.x + 8, 0)
    return r
end

-- raid members: { name, classFile, unit, online }
local function members()
    local out = {}
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do
            local name, _, subgroup, _, _, classFile, _, online = GetRaidRosterInfo(i)
            if type(name) == "string" and not ns.Secret(name) then
                out[#out + 1] = { name = name, classFile = ns.Plain(classFile), unit = "raid" .. i, online = online, group = subgroup or 9 }
            end
        end
    elseif IsInGroup() then
        out[1] = { name = ns.Me(), classFile = select(2, UnitClass("player")), unit = "player", online = true, group = 1 }
        for i = 1, (GetNumSubgroupMembers() or 0) do
            local u = "party" .. i
            local name = GetUnitName(u, true)
            if type(name) == "string" and not ns.Secret(name) then
                out[#out + 1] = { name = name, classFile = ns.Plain(select(2, UnitClass(u))), unit = u, online = UnitIsConnected(u), group = 1 }
            end
        end
    else
        out[1] = { name = ns.Me(), classFile = select(2, UnitClass("player")), unit = "player", online = true, group = 1 }
    end
    table.sort(out, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return a.name < b.name
    end)
    return out
end

local lastScan = {}

-- ready check: the game's own, and its answers next to each name until a while after it ends
local READY_ICON = {
    ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
    notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
local readyShown = false
local readyAnswers = {}          -- [name] = "ready" / "notready": answers as they come in
local readyOver = false          -- the check has ended: no answer means not ready
local readyToken = 0

local function plainStatus(unit)
    local ok, st = pcall(GetReadyCheckStatus or function() end, unit)
    if ok and type(st) == "string" and not ns.Secret(st) and READY_ICON[st] then return st end
end

local function unitKey(unit)
    local n = GetUnitName and GetUnitName(unit, true)
    return ns.Plain(n) and ns.Canon(n) or nil
end

local function readyState(unit)
    if not readyShown then return nil end
    local key = unitKey(unit)
    local answer = key and readyAnswers[key]
    if answer then return answer end
    local st = plainStatus(unit)
    if st and not (readyOver and st == "waiting") then return st end
    return readyOver and "notready" or "waiting"
end
ns.On("READY_CHECK", function(_, initiator)
    readyShown, readyOver, readyAnswers = true, false, {}
    readyToken = readyToken + 1
    -- whoever starts the check is ready by the game's rules
    if ns.Plain(initiator) and ns.Canon(initiator) then readyAnswers[ns.Canon(initiator)] = "ready" end
    if frame and frame:IsShown() then RC.Refresh() end
end)
ns.On("READY_CHECK_CONFIRM", function(_, unit, isReady)
    -- the answer as it comes: the game clears every status once the check is over
    if ns.Plain(unit) and not ns.Secret(isReady) then
        local key = unitKey(unit)
        if key then readyAnswers[key] = isReady and "ready" or "notready" end
    end
    if frame and frame:IsShown() then RC.Refresh() end
end)
ns.On("READY_CHECK_FINISHED", function()
    -- keep the answers for a minute; still waiting at the end counts as not ready
    for _, unit in ipairs(IsInRaid() and {} or { "player" }) do
        local key = unitKey(unit)
        local st = plainStatus(unit)
        if key and not readyAnswers[key] and st and st ~= "waiting" then readyAnswers[key] = st end
    end
    if IsInRaid() then
        for i = 1, (GetNumGroupMembers() or 0) do
            local unit = "raid" .. i
            local key = unitKey(unit)
            local st = plainStatus(unit)
            if key and not readyAnswers[key] and st and st ~= "waiting" then readyAnswers[key] = st end
        end
    end
    readyOver = true
    local token = readyToken
    C_Timer.After(60, function()
        if token ~= readyToken then return end      -- a newer check is on
        readyShown = false
        if frame and frame:IsShown() then RC.Refresh() end
    end)
    if frame and frame:IsShown() then RC.Refresh() end
end)

local function startReadyCheck()
    if not (IsInGroup() or IsInRaid()) then ns.Print("ти не в групі") return end
    if IsInRaid() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        ns.Print("ready check запускає лідер або помічник рейду")
        return
    end
    if DoReadyCheck then DoReadyCheck() end
end

-- pull timer: the game's countdown (boss mods show it too); DBM's /pull when there is no countdown
local function pull(sec)
    if not (IsInGroup() or IsInRaid()) then ns.Print("ти не в групі") return end
    if C_PartyInfo and C_PartyInfo.DoCountdown then
        C_PartyInfo.DoCountdown(sec)
        return
    end
    local dbm = SlashCmdList and SlashCmdList["DEADLYBOSSMODS"]
    if dbm then dbm("pull " .. sec) return end
    ns.Print("гра не дає запустити відлік, а DBM не знайдено")
end

function RC.Refresh()
    if not frame or not frame:IsShown() then return end
    local list = members()
    local nFlask, nFood, total = 0, 0, 0
    -- which classes are in the raid: a missing buff nobody can cast is grey, not red
    local present = {}
    for _, m in ipairs(list) do if m.classFile and m.online then present[m.classFile] = true end end
    lastScan = {}
    for i, m in ipairs(list) do
        local r = rows[i] or makeRow(frame.child, i)
        rows[i] = r
        local s = m.online and (scanUnit(m.unit) or fromReport(m.name)) or nil
        lastScan[#lastScan + 1] = { name = m.name, s = s, online = m.online }
        r.name:SetText(ns.ColorName(ns.Short(m.name), m.classFile))
        local rs = readyState(m.unit)
        if rs then
            r.ready:SetTexture(READY_ICON[rs])
            r.ready:Show()
        else
            r.ready:Hide()
        end
        r.flask:Hide() r.noFlask:Hide() r.food:Hide() r.noFood:Hide() r.noElix:Hide()
        r.oil:Hide() r.noOil:Hide()
        for _, e in ipairs(r.elix) do e:Hide() end
        for _, b in ipairs(RAID_BUFFS) do r.rb[b.key]:Hide() r.noRb[b.key]:Hide() end
        if not m.online then
            r.note:SetText("не в мережі")
        elseif not s then
            r.note:SetText("гра приховує бафи, аддона немає")
        else
            total = total + 1
            r.note:SetText(s.reported and "|cff4da6ffз аддона|r" or "")
            if s.f then setBuff(r.flask, s.f) nFlask = nFlask + 1 else missing(r.noFlask, "немає") end
            for _, b in ipairs(RAID_BUFFS) do
                local have = s.rb and s.rb[b.key]
                if have then
                    setBuff(r.rb[b.key], have)
                else
                    local fs = r.noRb[b.key]
                    fs:SetText("—")
                    if present[b.class] then fs:SetTextColor(1, 0.3, 0.3) else fs:SetTextColor(0.45, 0.45, 0.45) end
                    fs:Show()
                end
            end
            if #s.e > 0 then
                for k = 1, math.min(ELIXIR_SLOTS, #s.e) do setBuff(r.elix[k], s.e[k]) end
            elseif not s.f then
                missing(r.noElix, "немає")
            end
            if s.w then setBuff(r.food, s.w) nFood = nFood + 1 else missing(r.noFood, "немає") end
            -- weapon oil: mine from the game, others' from their addons
            local oil, known = s.oil, s.oilKnown
            if m.unit == "player" or (UnitIsUnit and UnitIsUnit(m.unit, "player")) then
                local w = myWeapon()
                oil, known = w, true
            elseif not oil and not s.reported then
                local rp = fromReport(m.name)
                if rp then oil, known = rp.oil, true end
            end
            if oil then
                setBuff(r.oil, { label = oil.name or "Олія / камінь на зброї", left = oil.left, icon = RC.OilIcon(oil.name) })
            else
                r.noOil:SetText(known and "—" or "?")
                r.noOil:SetTextColor(0.6, 0.6, 0.6)
                r.noOil:Show()
            end
        end
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    frame.child:SetHeight(math.max(1, #list * ROW_H))
    -- tall enough for everyone (at least 10 rows), as far as the screen allows; the rest scrolls
    local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local maxRows = math.floor(((UIParent:GetHeight() / scale) - 62 - 78 - 60) / ROW_H)
    local want = math.max(10, math.min(#list, math.max(10, maxRows)))
    local h = 62 + want * ROW_H + 78 + 4
    if math.abs(frame:GetHeight() - h) > 1 then frame:SetHeight(h) end
    frame.summary:SetText(("Перевірено: %d   Фласки: |cff40ff40%d|r   Їжа: |cff40ff40%d|r"):format(total, nFlask, nFood))
end

local function announce()
    local noFlask, noFood = {}, {}
    for _, x in ipairs(lastScan) do
        if x.online and x.s then
            if not x.s.f and #x.s.e == 0 then noFlask[#noFlask + 1] = ns.Short(x.name) end
            if not x.s.w then noFood[#noFood + 1] = ns.Short(x.name) end
        end
    end
    local channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY") or nil
    if not channel then ns.Print("ти не в групі") return end
    local function say(text)
        local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
        pcall(send, text, channel)
    end
    if #noFlask == 0 and #noFood == 0 then
        say("[SJT] Усі з фласками й їжею. Удачі!")
        return
    end
    if #noFlask > 0 then say("[SJT] Без фласки чи еліксирів: " .. table.concat(noFlask, ", ")) end
    if #noFood > 0 then say("[SJT] Без бафу їжі: " .. table.concat(noFood, ", ")) end
end

local function build()
    frame = UI.Window("SaintJavelinToolsRaidCheck", UIParent, TABLE_W + 24, 62 + 10 * ROW_H + 82, { title = "Рейд-чек: фласки, еліксири, їжа, бафи" })
    frame:SetPoint("TOP", UIParent, "TOP", 0, -90)   -- grows downwards as the raid fills
    frame:SetFrameStrata("HIGH")
    tinsert(UISpecialFrames, "SaintJavelinToolsRaidCheck")
    local head = CreateFrame("Frame", nil, frame)
    head:SetPoint("TOPLEFT", 12, -34)
    head:SetPoint("TOPRIGHT", -12, -34)
    head:SetHeight(20)
    head:SetHeight(26)
    local name = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("LEFT", COLS.name, 0)
    name:SetText("Гравець")
    -- the other columns: the icon of the buff they show, its name on hover
    local function col(key, spell, label)
        local d = COLDEF[key]
        local f = CreateFrame("Frame", nil, head)
        f:SetSize(22, 22)
        f:SetPoint("LEFT", d.x + math.floor((d.w - 22) / 2), 0)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:SetTexture(spellIcon(spell) or 134400)
        f:EnableMouse(true)
        f:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(label, 1, 0.82, 0)
            GameTooltip:Show()
        end)
        f:SetScript("OnLeave", GameTooltip_Hide)
    end
    col("flask", 17626, "Фласка")
    col("elixirs", 17538, "Еліксири")
    col("food", WELL_FED_SPELL, "Їжа (Well Fed)")
    do
        -- the oil column: an item icon, not a spell
        local d = COLDEF.oil
        local f = CreateFrame("Frame", nil, head)
        f:SetSize(22, 22)
        f:SetPoint("LEFT", d.x + math.floor((d.w - 22) / 2), 0)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:SetTexture(RC.OilIcon("Lesser Mana Oil") or 134400)
        f:EnableMouse(true)
        f:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Олія чи камінь на зброї", 1, 0.82, 0)
            GameTooltip:AddLine("Видно лише в тих, у кого стоїть аддон. \"?\" — невідомо.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        f:SetScript("OnLeave", GameTooltip_Hide)
    end
    for _, b in ipairs(RAID_BUFFS) do
        col(b.key, b.spells[#b.spells], spellName(b.spells[#b.spells]) or b.label)
    end
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 12, -62)
    scroll:SetPoint("BOTTOMRIGHT", -12, 78)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(TABLE_W, 10)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, d)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * ROW_H * 3)))
    end)
    frame.child = child
    rows = {}
    -- a table: a darker header strip and thin lines between the columns
    local hbg = head:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(0, 0, 0, 0.45)
    local edges = { COLDEF.flask.x, COLDEF.elixirs.x, COLDEF.food.x, COLDEF.oil.x }
    for _, b in ipairs(RAID_BUFFS) do edges[#edges + 1] = COLDEF[b.key].x end
    -- over the rows, so the stripes don't hide the lines
    local grid = CreateFrame("Frame", nil, frame)
    grid:SetAllPoints()
    grid:SetFrameLevel(scroll:GetFrameLevel() + 10)
    for _, x in ipairs(edges) do
        local line = grid:CreateTexture(nil, "OVERLAY")
        line:SetColorTexture(1, 1, 1, 0.12)
        line:SetWidth(1)
        line:SetPoint("TOP", head, "TOPLEFT", x, 0)
        line:SetPoint("BOTTOM", scroll, "BOTTOMLEFT", x, 0)
    end
    frame.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.summary:SetPoint("BOTTOMLEFT", 14, 16)
    -- ready check and the pull timer
    local rc = UI.Button(frame, "Ready Check", 120, 24, "primary")
    rc:SetPoint("BOTTOMLEFT", 12, 46)
    rc:SetScript("OnClick", startReadyCheck)
    local pl = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pl:SetPoint("LEFT", rc, "RIGHT", 24, 0)
    pl:SetText("Pull")
    local prev = pl
    for _, sec in ipairs({ 10, 15, 30, 60 }) do
        local b = UI.Button(frame, tostring(sec), 52, 24)
        b:SetPoint("LEFT", prev, "RIGHT", prev == pl and 10 or 6, 0)
        b:SetScript("OnClick", function() pull(sec) end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(("Відлік до пулу: %d с"):format(sec), 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        prev = b
    end
    local ann = UI.Button(frame, "Повідомити в рейд", 150, 24)
    ann:SetPoint("BOTTOMRIGHT", -12, 10)
    ann:SetScript("OnClick", announce)
    local ask = UI.Button(frame, "Оновити", 100, 24, "primary")
    ask:SetPoint("RIGHT", ann, "LEFT", -8, 0)
    ask:SetScript("OnClick", function()
        ns.Comm.Send("BQ", "BQ")
        RC.Refresh()
    end)
    -- live while open
    local acc = 0
    frame:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc > 1 then acc = 0 RC.Refresh() end
    end)
    frame:Hide()
end

function RC.Toggle()
    if not frame then build() end
    if frame:IsShown() then frame:Hide() return end
    catalogBuilt = false                    -- new Alchemy recipes may have come in
    frame:Show()
    if IsInRaid() or IsInGroup() then ns.Comm.Send("BQ", "BQ") end
    RC.Refresh()
end

-- ---------------------------------------------------------------------------
-- the raid leader's button at the top of the screen
-- ---------------------------------------------------------------------------

local function updateButton()
    local show = IsInRaid() and UnitIsGroupLeader("player") and ns.IsMember() and ns.db.raidButton ~= false
    if not show then
        if button then button:Hide() end
        return
    end
    if not button then
        button = UI.Button(UIParent, "Рейд-чек", 110, 24, "primary")
        button:SetFrameStrata("MEDIUM")
        button:SetMovable(true)
        button:SetClampedToScreen(true)
        button:RegisterForDrag("LeftButton")
        local pos = ns.db.raidButtonPos
        if pos then
            button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", pos.x, pos.y)
        else
            button:SetPoint("TOP", UIParent, "TOP", 0, -8)
        end
        button:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
        button:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local x, y = self:GetCenter()
            if x then ns.db.raidButtonPos = { x = x, y = y } end
        end)
        button:SetScript("OnClick", RC.Toggle)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Рейд-чек", 1, 0.82, 0)
            GameTooltip:AddLine("Фласки, еліксири та їжа в рейді", 1, 1, 1)
            GameTooltip:AddLine("Shift+перетягування — перемістити", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", GameTooltip_Hide)
    end
    button:Show()
end

for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED", "PLAYER_ENTERING_WORLD" }) do
    ns.On(e, function() C_Timer.After(0.5, updateButton) end)
end
ns.Listen("MEMBERSHIP_CHANGED", updateButton)
RC.UpdateButton = updateButton
