local _, ns = ...

-- Guild recipe book: who can craft what, from three sources
--   "s" scan:     each member's addon reads their own profession window
--   "f" FojjiCore: imported from FojjiCore's guild professions, when it is installed
--   "m" manual:   added by the guild master or officers
--
-- Storage, per guild:
--   crafters["name|prof|src"] = { name, prof, src, skill, max, ts, by, keys = { [key] = true } }
--   catalog[key] = { item, spell, made, prof, name, reag = { itemID, count, itemID, count, ... } }
-- A recipe key is "s<spellID>", or "i<itemID>" when only the made item is known.
--
-- Messages on the guild addon channel:
--   K^name^prof^src^skill^max^ts^by^part^total^key,key,...   one crafter's profession (in parts)
--   KQ^h1,h2,...,h16                     "I logged in": digests of my 16 buckets of crafters
--   KI^bucket^digest^name~prof~src~ts,...  "this is what I have in that bucket"
--   KR^name^prof^src^target              "target, send me that one"
--   CQ^key                               "who knows what this recipe needs?"
--   C^key^item^spell^made^prof^name^reag  a recipe: reag = itemID:count;itemID:count

local R = {}
ns.RecipesData = R
local Comm = ns.Comm

R.PROFS = {
    -- game data is English only (the guild's rule)
    { id = 171, name = "Alchemy",        icon = 136240, en = "Alchemy" },
    { id = 164, name = "Blacksmithing",  icon = 136241, en = "Blacksmithing" },
    { id = 333, name = "Enchanting",     icon = 136244, en = "Enchanting" },
    { id = 202, name = "Engineering",    icon = 136243, en = "Engineering" },
    { id = 165, name = "Leatherworking", icon = 133611, en = "Leatherworking" },
    { id = 197, name = "Tailoring",      icon = 136249, en = "Tailoring" },
    { id = 186, name = "Mining",         icon = 136248, en = "Mining", alt = { "Smelting" }, spell = "Smelting" },
    { id = 185, name = "Cooking",        icon = 133971, en = "Cooking" },
    { id = 129, name = "First Aid",      icon = 135966, en = "First Aid" },
}
R.PROF = {}
local byName = {}
for i, p in ipairs(R.PROFS) do
    p.order = i
    R.PROF[p.id] = p
    byName[p.en] = p.id
    byName[p.name] = p.id
    for _, a in ipairs(p.alt or {}) do byName[a] = p.id end
end
-- FojjiCore's one-letter profession codes
local FOJJI = { a = 171, b = 164, e = 333, g = 202, l = 165, t = 197, m = 186, c = 185, f = 129 }

local BUCKETS = 16
local CHUNK = 235

-- ---------------------------------------------------------------------------
-- storage
-- ---------------------------------------------------------------------------

function R.Store()
    local key = ns.GuildKey()
    if not key then return nil end
    ns.db.recipes = ns.db.recipes or {}
    local s = ns.db.recipes[key]
    if not s then
        s = { crafters = {}, catalog = {} }
        ns.db.recipes[key] = s
    end
    -- once: a recipe saved under the wrong profession (an old faulty scan) gets the profession
    -- most of the people who know it have
    if not s.profsFixed then
        s.profsFixed = true
        local seen = {}
        for _, e in pairs(s.crafters or {}) do
            for key in pairs(e.keys or {}) do
                seen[key] = seen[key] or {}
                seen[key][e.prof] = (seen[key][e.prof] or 0) + 1
            end
        end
        for key, c in pairs(s.catalog or {}) do
            local profs = seen[key]
            if profs and c.prof then
                -- the profession most of its crafters have, if that is clearly not the saved one
                local best, bestN = nil, 0
                for p, n in pairs(profs) do
                    if n > bestN then best, bestN = p, n end
                end
                if best and best ~= c.prof and bestN > (profs[c.prof] or 0) then c.prof = best end
            end
        end
    end
    -- once: drop recipe names saved from clients in another language (game data stays English)
    if not s.namesClean then
        s.namesClean = true
        for _, c in pairs(s.catalog or {}) do
            if type(c.name) == "string" and c.name:find("[\128-\255]") then c.name = "" end
        end
    end
    return s
end

local function entryKey(name, prof, src) return name .. "|" .. prof .. "|" .. src end

local function bucketOf(name)
    local h = 0
    for i = 1, #name do h = (h * 31 + name:byte(i)) % 65536 end
    return h % BUCKETS + 1
end

local function sortedKeys(set)
    local t = {}
    for k in pairs(set) do t[#t + 1] = k end
    table.sort(t)
    return t
end

local function keysHash(set) return ns.Hash(table.concat(sortedKeys(set), ",")) end

local function changed()
    ns.Fire("RECIPES_CHANGED")
end

-- newer wins; equal times are settled by content so everybody ends up the same
local function newer(a, b)
    if a.ts ~= b.ts then return a.ts > b.ts end
    return (a.skill or 0) .. keysHash(a.keys) .. (a.by or "") > (b.skill or 0) .. keysHash(b.keys) .. (b.by or "")
end

-- put an entry in; returns true when it changed something
local function apply(e)
    local s = R.Store()
    if not s then return false end
    local k = entryKey(e.name, e.prof, e.src)
    local cur = s.crafters[k]
    if cur and not newer(e, cur) then return false end
    s.crafters[k] = e
    return true
end

-- FojjiCore: Professions ships a full recipe list of WoW Forever with reagents. Used when nobody
-- in the guild has told us what a recipe needs (the game itself can't be asked, nor the web).
local fojjiIndex
local function fojjiData()
    if fojjiIndex then return fojjiIndex end
    local D = FojjiCoreNS and FojjiCoreNS.ProfessionData
    if not (D and type(D.recipes) == "table" and type(D.profs) == "table") then return nil end
    local idx = { spell = {}, item = {}, list = {} }
    for _, p in ipairs(D.profs) do
        local list = D.recipes[p.slug]
        if type(list) == "table" and R.PROF[p.id] then
            for _, rec in ipairs(list) do
                if type(rec) == "table" and type(rec.s) == "number" then
                    local c = { item = rec.i or 0, spell = rec.s, made = rec.c or 1, prof = p.id,
                        name = type(rec.n) == "string" and rec.n or "", reag = type(rec.rg) == "table" and rec.rg or {}, fojji = true }
                    idx.spell[rec.s] = idx.spell[rec.s] or c
                    if rec.i then idx.item[rec.i] = idx.item[rec.i] or c end
                    idx.list[#idx.list + 1] = c
                end
            end
        end
    end
    fojjiIndex = idx
    return idx
end

function R.FojjiDataAvailable() return fojjiData() ~= nil end

function R.Catalog(key)
    local s = R.Store()
    local c = s and s.catalog[key]
    -- a scan from the game wins; FojjiCore's live data is newer than an old stored copy of it
    if c and c.reag and #c.reag > 0 and c.src == "s" then return c end
    local f = fojjiData()
    if f then
        local kind, id = key:match("^([si])(%d+)$")
        id = tonumber(id)
        local hit = (kind == "s" and f.spell[id]) or (kind == "i" and f.item[id])
        if not hit and c then hit = (c.spell ~= 0 and f.spell[c.spell]) or (c.item ~= 0 and f.item[c.item]) end
        if hit then return hit end
    end
    return c
end

-- find a recipe by its name, in the guild's list first, then in FojjiCore's: key, prof
function R.FindByName(text)
    local q = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return nil end
    local lq = q:lower()
    local s = R.Store()
    local best
    for key, c in pairs(s and s.catalog or {}) do
        local name = R.RecipeName(key)
        if name == q or name:lower() == lq then return key, c.prof end
        if not best and (name:lower():find(lq, 1, true) or name:find(q, 1, true)) then best = { key, c.prof } end
    end
    local f = fojjiData()
    for _, c in ipairs(f and f.list or {}) do
        local item = c.item ~= 0 and R.ItemName(c.item)
        for _, name in ipairs({ item or "", c.name }) do
            if name ~= "" then
                if name == q or name:lower() == lq then return "s" .. c.spell, c.prof end
                if not best and (name:lower():find(lq, 1, true) or name:find(q, 1, true)) then best = { "s" .. c.spell, c.prof } end
            end
        end
    end
    if best then return best[1], best[2] end
    return nil
end

-- what a recipe needs: { item, spell, made, prof, name, reag = { id, n, id, n, ... }, src, ts }
--   src "s": read from the game's profession window (by me or a guild member), ts = when
--   src "f": from FojjiCore's data;  src "g": from a guild member with an older addon (no source)
-- A scan is the truth: recipes change with game patches, so a newer scan replaces what we had.
local function sameRecipe(a, b)
    if (a.made or 1) ~= (b.made or 1) then return false end
    local x, y = a.reag or {}, b.reag or {}
    if #x ~= #y then return false end
    for i = 1, #x do if x[i] ~= y[i] then return false end end
    return true
end

-- recipe names are game data and stay English: a name from a client in another language
-- (any letter outside plain ASCII) is not kept; the name is then read from our own client
local function englishName(name)
    if type(name) ~= "string" or name:find("[\128-\255]") then return "" end
    return name
end
R.EnglishName = englishName

-- an English game client: it can read categories from names and descriptions itself; other
-- clients take them from the guild (names, food groups and buff sizes travel with the catalog)
R.EN = (GetLocale and GetLocale() or "enUS"):match("^en") ~= nil

-- the recipe's English name: from the catalog, or from our own client when it is English
function R.EnglishRecipeName(key)
    local c = R.Catalog(key)
    local n = c and englishName(c.name)
    if n and n ~= "" then return n end
    if R.EN then return R.RecipeName(key) end
    return nil
end

local function addCatalog(key, c)
    local s = R.Store()
    if not s or not key then return false end
    c.name = englishName(c.name)
    local cur = s.catalog[key]
    local known = cur and cur.reag and #cur.reag > 0
    if not known then
        s.catalog[key] = c
        return true
    end
    -- details a non-English client can't work out itself: take them whenever they come
    local filled = false
    if (cur.name or "") == "" and (c.name or "") ~= "" then cur.name = c.name filled = true end
    if not cur.fc and c.fc and c.fc ~= "" then cur.fc = c.fc filled = true end
    if not cur.amt and c.amt then cur.amt = c.amt filled = true end
    if c.src ~= "s" or not (c.reag and #c.reag > 0) then return filled end   -- only a scan corrects
    if cur.src == "s" and (c.ts or 0) <= (cur.ts or 0) then return filled end  -- an older scan
    local changedRecipe = not sameRecipe(cur, c) or (c.prof and c.prof ~= 0 and cur.prof ~= c.prof)
    if not changedRecipe and cur.src == "s" then return filled end
    if c.name == nil or c.name == "" then c.name = cur.name end
    c.fc, c.amt = c.fc or cur.fc, c.amt or cur.amt
    s.catalog[key] = c
    return true, changedRecipe
end

-- ---------------------------------------------------------------------------
-- reading names, icons and counts
-- ---------------------------------------------------------------------------

-- item names come from the server a moment after they are first asked for: ask, and redraw
-- the window once they are in
local loading = {}
local itemTimer
local function itemsArrived()
    if itemTimer then return end
    itemTimer = C_Timer.NewTimer(0.3, function() itemTimer = nil ns.Fire("RECIPES_ITEMS") end)
end

local function loadItem(id)
    if loading[id] then return end
    loading[id] = true
    if Item and Item.CreateFromItemID then
        local ok, item = pcall(Item.CreateFromItemID, Item, id)
        if ok and item and not item:IsItemEmpty() then
            item:ContinueOnItemLoad(function()
                loading[id] = nil
                itemsArrived()
            end)
            return
        end
    end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    C_Timer.After(5, function() loading[id] = nil end)
end

function R.ItemName(id)
    if not id or id == 0 then return nil end
    local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
    if not name then loadItem(id) end
    return name
end

-- an item's quality (0 grey .. 5 legendary) and its colour, or nil while the item is loading
function R.ItemQuality(id)
    if not id or id == 0 then return nil end
    local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
    if not q then
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local ok, name, _, quality = pcall(getInfo, id)
        if ok and name then q = quality else loadItem(id) end
    end
    return q
end

function R.QualityColor(q)
    if q == nil then return nil end
    if C_Item and C_Item.GetItemQualityColor then
        local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q)
        if ok and r then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then return c.r, c.g, c.b end
    if GetItemQualityColor then
        local r, g, b = GetItemQualityColor(q)
        if r then return r, g, b end
    end
    return nil
end

-- paint a font string in the colour of an item's quality (yellow-white default otherwise)
function R.PaintQuality(fs, id, dr, dg, db)
    local r, g, b = R.QualityColor(R.ItemQuality(id))
    if r then fs:SetTextColor(r, g, b) else fs:SetTextColor(dr or 1, dg or 1, db or 1) end
end

function R.ItemIcon(id)
    if not id or id == 0 then return nil end
    return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id))
end

function R.SpellName(id)
    if not id or id == 0 then return nil end
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return GetSpellInfo and (GetSpellInfo(id))
end

function R.SpellIcon(id)
    if not id or id == 0 then return nil end
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    return GetSpellTexture and GetSpellTexture(id)
end

function R.Count(id)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not f then return 0 end
    local ok, n = pcall(f, id, true)
    return ok and tonumber(n) or 0
end

local function splitKey(key)
    local kind, id = key:match("^([si])(%d+)$")
    return kind, tonumber(id)
end

-- FojjiCore's entry for a recipe (English name), even when the guild gave us the reagents
local function fojjiEntry(key)
    local f = fojjiData()
    if not f then return nil end
    local kind, id = key:match("^([si])(%d+)$")
    id = tonumber(id)
    local hit = (kind == "s" and f.spell[id]) or (kind == "i" and f.item[id])
    if hit then return hit end
    local s = R.Store()
    local c = s and s.catalog[key]
    return c and ((c.spell ~= 0 and f.spell[c.spell]) or (c.item ~= 0 and f.item[c.item])) or nil
end

function R.RecipeName(key)
    local fe = fojjiEntry(key)
    if fe and fe.name ~= "" then return fe.name end
    local c = R.Catalog(key)
    local kind, id = splitKey(key)
    local item = (c and c.item ~= 0 and c.item) or (kind == "i" and id) or nil
    local spell = (c and c.spell ~= 0 and c.spell) or (kind == "s" and id) or nil
    -- our own client first (its names are English), the stored name only when it knows nothing
    return (item and R.ItemName(item)) or (spell and R.SpellName(spell))
        or (c and englishName(c.name) ~= "" and c.name) or ("Рецепт #" .. (id or "?"))
end

function R.RecipeIcon(key)
    local c = R.Catalog(key)
    local kind, id = splitKey(key)
    local item = (c and c.item ~= 0 and c.item) or (kind == "i" and id) or nil
    local spell = (c and c.spell ~= 0 and c.spell) or (kind == "s" and id) or nil
    local prof = c and R.PROF[c.prof]
    return (item and R.ItemIcon(item)) or (spell and R.SpellIcon(spell)) or (prof and prof.icon) or 134400
end

-- ---------------------------------------------------------------------------
-- sending
-- ---------------------------------------------------------------------------

local lastSent = {}
function R.SendEntry(e, minGap)
    local k = entryKey(e.name, e.prof, e.src)
    if lastSent[k] and GetTime() - lastSent[k] < (minGap or 20) then return end
    lastSent[k] = GetTime()
    local keys = sortedKeys(e.keys)
    local head = ("K^%s^%d^%s^%d^%d^%d^%s^"):format(e.name, e.prof, e.src, e.skill or 0, e.max or 0, e.ts, e.by or "")
    local parts, cur, size = {}, {}, 0
    local room = CHUNK - #head - 8
    for _, key in ipairs(keys) do
        if size + #key + 1 > room and #cur > 0 then
            parts[#parts + 1] = table.concat(cur, ",")
            cur, size = {}, 0
        end
        cur[#cur + 1] = key
        size = size + #key + 1
    end
    parts[#parts + 1] = table.concat(cur, ",")
    for i, body in ipairs(parts) do
        Comm.Send(head .. i .. "^" .. #parts .. "^" .. body)
    end
end

-- C^key^item^spell^made^prof^name^id:n;id:n^ts^src  (ts and src: older addons leave them out)
local function serCatalog(key, c)
    local reag = {}
    for i = 1, #(c.reag or {}), 2 do reag[#reag + 1] = c.reag[i] .. ":" .. (c.reag[i + 1] or 1) end
    -- an English client works out the food group and the buff/enchant size before it answers
    if R.EN and R.FillDetails then R.FillDetails(key) end
    return ("C^%s^%d^%d^%d^%d^%s^%s^%d^%s^%s^%s"):format(key, c.item or 0, c.spell or 0, c.made or 1, c.prof or 0,
        ns.Clean(englishName(c.name or "") ~= "" and c.name or (R.EN and R.RecipeName and R.RecipeName(key) or ""), 60),
        table.concat(reag, ";"), tonumber(c.ts) or 0, c.src == "s" and "s" or "g",
        c.fc or "", c.amt and tostring(c.amt) or "")
end
R.SerCatalog = serCatalog

-- ---------------------------------------------------------------------------
-- scanning my own professions
-- ---------------------------------------------------------------------------

local function profID(localName)
    if not localName then return nil end
    if byName[localName] then return byName[localName] end
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            if list[i] then
                local name, _, _, _, _, _, skillLine = GetProfessionInfo(list[i])
                if name == localName and R.PROF[skillLine] then return skillLine end
            end
        end
    end
    return nil
end

local function idFromLink(link, kind)
    if type(link) ~= "string" then return nil end
    return tonumber(link:match(kind .. ":(%d+)"))
end

-- the list in the open window: kind "trade" (most professions) or "craft" (old enchanting window)
local API = {
    trade = {
        line = function() return GetTradeSkillLine() end,
        num = function() return GetNumTradeSkills() end,
        info = function(i) return GetTradeSkillInfo(i) end,
        expand = function(i) if ExpandTradeSkillSubClass then ExpandTradeSkillSubClass(i) end end,
        item = function(i) return GetTradeSkillItemLink and GetTradeSkillItemLink(i) end,
        recipe = function(i) return GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i) end,
        made = function(i) return GetTradeSkillNumMade and GetTradeSkillNumMade(i) end,
        nreag = function(i) return GetTradeSkillNumReagents(i) end,
        reag = function(i, r) return GetTradeSkillReagentInfo(i, r) end,
        reagLink = function(i, r) return GetTradeSkillReagentItemLink(i, r) end,
    },
    craft = {
        line = function() return GetCraftDisplaySkillLine() end,
        num = function() return GetNumCrafts() end,
        info = function(i)
            local name, _, kind, avail, expanded = GetCraftInfo(i)
            return name, kind, avail, expanded
        end,
        expand = function(i) if ExpandCraftSkillLine then ExpandCraftSkillLine(i) end end,
        item = function(i) return GetCraftItemLink and GetCraftItemLink(i) end,
        recipe = function(i) return GetCraftRecipeLink and GetCraftRecipeLink(i) end,
        made = function() return 1 end,
        nreag = function(i) return GetCraftNumReagents(i) end,
        reag = function(i, r) return GetCraftReagentInfo(i, r) end,
        reagLink = function(i, r) return GetCraftReagentItemLink(i, r) end,
    },
}

-- the classic window API: one row per recipe, groups have to be unfolded first
local function readClassic(kind)
    local a = API[kind]
    local okL, lname, rank, max = pcall(a.line)
    if not okL then return nil end
    local prof = profID(lname)
    if not prof then return nil end
    local okN, n = pcall(a.num)
    if not okN or not n or n == 0 then return nil end
    for i = n, 1, -1 do
        local _, t, _, expanded = a.info(i)
        if t == "header" and not expanded then pcall(a.expand, i) end
    end
    n = a.num() or 0
    local list = {}
    for i = 1, n do
        local name, t = a.info(i)
        if name and t ~= "header" and t ~= "subheader" then
            local itemLink, recipeLink = a.item(i), a.recipe(i)
            local spell = idFromLink(recipeLink, "enchant") or idFromLink(recipeLink, "spell")
                or idFromLink(itemLink, "enchant") or idFromLink(itemLink, "spell")
            local item = idFromLink(itemLink, "item")
            local reag = {}
            local okR, nr = pcall(a.nreag, i)
            for r = 1, (okR and nr) or 0 do
                local _, _, count = a.reag(i, r)
                local rid = idFromLink(a.reagLink(i, r), "item")
                if rid then reag[#reag + 1] = rid reag[#reag + 1] = count or 1 end
            end
            list[#list + 1] = { name = name, item = item, spell = spell, made = tonumber(a.made(i)) or 1, reag = reag }
        end
    end
    return prof, rank, max, list
end

-- the modern professions window (WoW Forever): recipes by id through C_TradeSkillUI
local function readModern()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeSchematic) then return nil end
    if T.IsTradeSkillReady and not T.IsTradeSkillReady() then return nil end
    -- someone else's profession (a link, the guild list, an NPC): not mine to store
    if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
        or (T.IsNPCCrafting and T.IsNPCCrafting()) or (T.IsTradeSkillGuildMember and T.IsTradeSkillGuildMember()) then
        return nil
    end
    local info = (T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()) or (T.GetChildProfessionInfo and T.GetChildProfessionInfo())
    if type(info) ~= "table" then return nil end
    local prof = (info.professionID and R.PROF[info.professionID] and info.professionID)
        or (info.parentProfessionID and R.PROF[info.parentProfessionID] and info.parentProfessionID)
        or profID(info.professionName) or profID(info.parentProfessionName)
    if not prof then return nil end
    local rank, max = info.skillLevel, info.maxSkillLevel
    if T.GetProfessionInfoBySkillLineID and info.professionID then
        local pi = T.GetProfessionInfoBySkillLineID(info.professionID)
        if type(pi) == "table" then rank, max = pi.skillLevel or rank, pi.maxSkillLevel or max end
    end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    -- right after switching from one profession window to another the game can still report the
    -- old profession: each recipe is checked against the profession it really belongs to
    local function belongs(recipeID)
        if not T.GetTradeSkillLineForRecipe then return true end
        local ok, line, _, parent = pcall(T.GetTradeSkillLineForRecipe, recipeID)
        if not ok or not line then return true end
        return line == prof or parent == prof
    end
    local list, foreign = {}, 0
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local ri = T.GetRecipeInfo(recipeID)
        if type(ri) == "table" and ri.learned and not ri.isDummyRecipe and not ri.isRecraft
            and not belongs(recipeID) then
            foreign = foreign + 1
        elseif type(ri) == "table" and ri.learned and not ri.isDummyRecipe and not ri.isRecraft then
            local sch = T.GetRecipeSchematic(recipeID, false)
            if type(sch) == "table" then
                local reag = {}
                for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
                    local r1 = slot.reagents and slot.reagents[1]
                    if (not basic or slot.reagentType == nil or slot.reagentType == basic) and r1 and r1.itemID then
                        reag[#reag + 1] = r1.itemID
                        reag[#reag + 1] = slot.quantityRequired or 1
                    end
                end
                local item = sch.outputItemID
                if item == 0 then item = nil end
                list[#list + 1] = { name = ri.name or sch.name, item = item, spell = recipeID,
                    made = tonumber(sch.quantityMin) or 1, reag = reag }
            end
        end
    end
    -- mostly another profession's recipes: the window is not ready yet, try again later
    if foreign > #list then return nil end
    return prof, rank, max, list
end

local function scan(kind)
    local prof, rank, max, list
    if kind == "trade" then
        local ok, p, r, m, l = pcall(readModern)
        if ok and p and l and #l > 0 then
            prof, rank, max, list = p, r, m, l
        elseif not ok then
            geterrorhandler()(p)
        end
    end
    if not prof then prof, rank, max, list = readClassic(kind) end
    if not prof or not list then return end
    local me = ns.Me()
    if not me then return end

    local keys, newCatalog, fixed = {}, false, {}
    local now = ns.Now()
    for _, r in ipairs(list) do
        local key = (r.spell and ("s" .. r.spell)) or (r.item and ("i" .. r.item))
        if key and r.name then
            keys[key] = true
            local added, differs = addCatalog(key, { item = r.item or 0, spell = r.spell or 0, made = r.made or 1,
                prof = prof, name = r.name, reag = r.reag, src = "s", ts = now })
            if added then newCatalog = true end
            if differs then fixed[#fixed + 1] = key end
        end
    end
    -- a recipe changed (a game patch): tell the guild, their copies are out of date
    for i = 1, math.min(#fixed, 30) do
        local c = R.Store().catalog[fixed[i]]
        if c then Comm.Send(R.SerCatalog(fixed[i], c)) end
    end
    if not next(keys) then return end
    local count = 0
    for _ in pairs(keys) do count = count + 1 end
    R.Scanned(kind, prof, count)

    -- a search filter in the window can hide recipes: add to what we knew instead of replacing,
    -- unless the skill dropped (the profession was unlearned and learned again)
    local s = R.Store()
    if not s then return end
    local old = s.crafters[entryKey(me, prof, "s")]
    if old and (rank or 0) >= (old.skill or 0) then
        for k in pairs(old.keys) do keys[k] = true end
    end
    local same = old and old.skill == rank and old.max == max and keysHash(old.keys) == keysHash(keys)
    if same then
        if newCatalog then changed() end
        return
    end
    local e = { name = me, prof = prof, src = "s", skill = rank or 0, max = max or 0,
        ts = math.max(ns.Now(), old and old.ts + 1 or 0), by = "", keys = keys }
    apply(e)
    R.SendEntry(e, 0)
    changed()
end

-- ---------------------------------------------------------------------------
-- the "scan" buttons: they open a profession window; the scan closes it again
-- ---------------------------------------------------------------------------

-- the spell that opens a profession's window (game data: English)
function R.ProfSpell(id)
    local p = R.PROF[id]
    return p and (p.spell or p.en) or nil
end

local autoClose = {}            -- [prof id] = GetTime() when a scan button opened its window
R.newRecipes = false            -- a recipe was learned since the last scan

function R.ExpectScan(id)
    autoClose[id] = GetTime()
end

function R.Scanned(kind, prof, count)
    R.newRecipes = false
    local t = autoClose[prof]
    if not t or GetTime() - t > 8 then return end
    autoClose[prof] = nil
    -- the modern window can still be loading recipes: scan once more before closing it
    C_Timer.After(1.5, function()
        if R.Rescan then R.Rescan(kind) end
        local e = R.Store() and R.Store().crafters[ns.Me() .. "|" .. prof .. "|s"]
        local n = 0
        if e then for _ in pairs(e.keys) do n = n + 1 end end
        ns.Print(("%s: просканувано, рецептів — %d."):format(R.PROF[prof].name, math.max(n, count)))
        if kind == "craft" then
            if CloseCraft then CloseCraft() end
        elseif C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill then
            C_TradeSkillUI.CloseTradeSkill()
        elseif CloseTradeSkill then
            CloseTradeSkill()
        end
    end)
end

-- a new recipe learned: the window has to be opened (or the button pressed) to see it
local function learnedPattern(fmt)
    if type(fmt) ~= "string" then return nil end
    return "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end
local LEARN_RECIPE = learnedPattern(ERR_LEARN_RECIPE_S)
ns.On("CHAT_MSG_SYSTEM", function(_, msg)
    if not LEARN_RECIPE or type(msg) ~= "string" or ns.Secret(msg) then return end
    if msg:match(LEARN_RECIPE) and ns.IsMember() then
        if not R.newRecipes then
            R.newRecipes = true
            ns.Print("новий рецепт! Натисни кнопку професії у вкладці Рецепти (рядок Сканувати) або відкрий її вікно, щоб гільдія його побачила.")
        end
        changed()
    end
end)
ns.On("NEW_RECIPE_LEARNED", function()
    if not ns.IsMember() then return end
    R.newRecipes = true
    changed()
end)

local scanTimer = {}
local function queueScan(kind)
    if scanTimer[kind] then return end
    scanTimer[kind] = true
    C_Timer.After(0.6, function()
        scanTimer[kind] = nil
        local ok, err = pcall(scan, kind)
        if not ok then geterrorhandler()(err) end
    end)
end
ns.On("TRADE_SKILL_SHOW", function() queueScan("trade") end)
ns.On("TRADE_SKILL_UPDATE", function() queueScan("trade") end)
ns.On("TRADE_SKILL_LIST_UPDATE", function() queueScan("trade") end)
ns.On("CRAFT_SHOW", function() queueScan("craft") end)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() queueScan("trade") end)
function R.Rescan(kind)
    local ok, err = pcall(scan, kind)
    if not ok then geterrorhandler()(err) end
end
ns.On("CRAFT_UPDATE", function() queueScan("craft") end)

-- ---------------------------------------------------------------------------
-- FojjiCore import
-- ---------------------------------------------------------------------------

local lastImport = -1000
function R.ImportFojji(force)
    local NS = FojjiCoreNS
    local G = NS and NS.Guild
    if not (G and G.Members and G.Recipes) then return nil end
    if not force and GetTime() - lastImport < 60 then return R.fojjiCount end
    lastImport = GetTime()

    local okM, members = pcall(G.Members)
    if not okM or type(members) ~= "table" then return nil end
    local s = R.Store()
    if not s then return nil end
    local count, any = 0, false
    for _, m in ipairs(members) do
        local name = ns.Canon(m.name)
        if name and type(m.p) == "table" then
            for code, p in pairs(m.p) do
                local prof = FOJJI[code]
                if prof and type(p) == "table" then
                    local okR, recs = pcall(G.Recipes, m.key, code)
                    if okR and type(recs) == "table" and #recs > 0 then
                        local keys = {}
                        for _, rec in ipairs(recs) do
                            local key = (rec.s and ("s" .. rec.s)) or (rec.i and ("i" .. rec.i))
                            if key then
                                keys[key] = true
                                if addCatalog(key, { item = rec.i or 0, spell = rec.s or 0, made = rec.c or 1,
                                    prof = prof, name = rec.n or "", reag = rec.rg or {}, src = "f", ts = 0 }) then any = true end
                            end
                        end
                        count = count + 1
                        local old = s.crafters[entryKey(name, prof, "f")]
                        if not old or keysHash(old.keys) ~= keysHash(keys) then
                            local e = { name = name, prof = prof, src = "f", skill = tonumber(p.r) or 0, max = 0,
                                ts = math.max(tonumber(p.kt) or ns.Now(), old and old.ts + 1 or 0), by = "", keys = keys }
                            if apply(e) then any = true end
                        end
                    end
                end
            end
        end
    end
    R.fojjiCount = count
    if any then
        changed()
        R.Announce()
    end
    return count
end

function R.FojjiAvailable()
    local NS = FojjiCoreNS
    return NS and NS.Guild and NS.Guild.Members and NS.Guild.Recipes and true or false
end

-- ---------------------------------------------------------------------------
-- manual entries (guild master and officers)
-- ---------------------------------------------------------------------------

function R.CanEditManual()
    return ns.EventsData and ns.EventsData.IAmOfficer() or false
end

function R.SetManual(name, prof, key, on)
    if not R.CanEditManual() then return false end
    name = ns.Canon(name)
    local s = R.Store()
    if not s or not name or not R.PROF[prof] or not key then return false end
    local old = s.crafters[entryKey(name, prof, "m")]
    local keys = {}
    if old then for k in pairs(old.keys) do keys[k] = true end end
    keys[key] = on and true or nil
    local e = { name = name, prof = prof, src = "m", skill = 0, max = 0,
        ts = math.max(ns.Now(), old and old.ts + 1 or 0), by = ns.Me() or "", keys = keys }
    apply(e)
    R.SendEntry(e, 0)
    changed()
    return true
end

-- ---------------------------------------------------------------------------
-- reading the book
-- ---------------------------------------------------------------------------

-- which entry wins when one person shows up from several sources: our own scan, then a manual
-- entry by an officer, then the FojjiCore import; the same source goes to the newer entry
local SRC_RANK = { s = 3, m = 2, f = 1 }
local function better(a, b)
    local ra, rb = SRC_RANK[a.src] or 0, SRC_RANK[b.src] or 0
    if ra ~= rb then return ra > rb end
    return (a.ts or 0) > (b.ts or 0)
end

-- every recipe anybody in the guild knows: [key] = { crafters = { {name, prof, src, skill, max} } },
-- one entry per person
function R.Index()
    local s = R.Store()
    local out = {}
    if not s then return out end
    local D = ns.EventsData
    local pick = {}                -- [key] = { [canonical name] = entry }
    for _, e in pairs(s.crafters) do
        -- only people still in the guild (when the guild list is loaded)
        local member = D and D.Member(e.name)
        local inGuild = member ~= nil or (GetNumGuildMembers and (GetNumGuildMembers() or 0) == 0)
        if inGuild and next(e.keys) then
            local who = ns.Canon(e.name)
            for key in pairs(e.keys) do
                -- a recipe of another profession in this list (an old faulty scan): not here
                local c = s.catalog[key]
                if c and c.prof and c.prof ~= 0 and e.prof and c.prof ~= e.prof then
                    -- skip
                else
                local byWho = pick[key]
                if not byWho then byWho = {} pick[key] = byWho end
                local cur = byWho[who]
                if not cur or better(e, cur) then byWho[who] = e end
                end
            end
        end
    end
    for key, byWho in pairs(pick) do
        local r = { key = key, crafters = {} }
        for _, e in pairs(byWho) do r.crafters[#r.crafters + 1] = e end
        out[key] = r
    end
    return out
end

-- ---------------------------------------------------------------------------
-- professions I know but have not scanned yet
-- ---------------------------------------------------------------------------

-- ids of the crafting professions this character has learned
function R.MyLearned()
    local out, seen = {}, {}
    local function add(id)
        if id and R.PROF[id] and not seen[id] then seen[id] = true out[#out + 1] = id end
    end
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            if list[i] then
                local name, _, rank, _, _, _, skillLine = GetProfessionInfo(list[i])
                if (rank or 0) > 0 then add(R.PROF[skillLine] and skillLine or byName[name]) end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        for i = 1, GetNumSkillLines() or 0 do
            local name, isHeader, _, rank = GetSkillLineInfo(i)
            if not isHeader and type(name) == "string" and not ns.Secret(name) and (rank or 0) > 0 then
                add(byName[name])
            end
        end
    end
    table.sort(out, function(a, b) return R.PROF[a].order < R.PROF[b].order end)
    return out
end

-- learned professions with no scan of mine in the guild's book
function R.MyUnscanned()
    local done = {}
    for _, e in ipairs(R.Mine()) do done[e.prof] = true end
    local out = {}
    for _, id in ipairs(R.MyLearned()) do
        if not done[id] then out[#out + 1] = id end
    end
    return out
end

local function profNames(ids)
    local t = {}
    for _, id in ipairs(ids) do t[#t + 1] = "|cffffd100" .. R.PROF[id].name .. "|r" end
    if #t <= 1 then return t[1] or "" end
    return table.concat(t, ", ", 1, #t - 1) .. " і " .. t[#t]
end
R.ProfNames = profNames

-- once per profession per character: say in chat which windows to open
local function remindUnscanned()
    if not ns.IsMember() then return end
    local me = ns.Me()
    if not me then return end
    ns.db.profReminded = ns.db.profReminded or {}
    local done = ns.db.profReminded[me] or {}
    ns.db.profReminded[me] = done
    local todo = {}
    for _, id in ipairs(R.MyUnscanned()) do
        if not done[id] then todo[#todo + 1] = id end
    end
    if #todo == 0 then return end
    for _, id in ipairs(todo) do done[id] = true end
    ns.Print(("відкрий вікно професії %s, щоб гільдія бачила твої рецепти."):format(profNames(todo)))
end

local reminderStarted = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if reminderStarted then return end
    reminderStarted = true
    C_Timer.After(25, function()
        local ok, err = pcall(remindUnscanned)
        if not ok then geterrorhandler()(err) end
    end)
end)

-- my own scanned professions: list of entries
function R.Mine()
    local s = R.Store()
    local out = {}
    local me = ns.Me()
    if not s or not me then return out end
    for _, e in pairs(s.crafters) do
        if e.src == "s" and e.name == me then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.prof < b.prof end)
    return out
end

-- ---------------------------------------------------------------------------
-- receiving
-- ---------------------------------------------------------------------------

local parts = {}   -- [sender|name|prof|src|ts] = { total, got, [i] = body }

Comm.On("K", function(sender, p)
    local name, prof, src = ns.Canon(p[2]), tonumber(p[3]), p[4]
    local skill, max, ts, by = tonumber(p[5]) or 0, tonumber(p[6]) or 0, tonumber(p[7]) or 0, p[8] or ""
    local part, total = tonumber(p[9]), tonumber(p[10])
    if not name or not R.PROF[prof] or ts <= 0 or not part or not total or total < 1 or total > 60 then return end
    if src ~= "s" and src ~= "f" and src ~= "m" then return end
    if src == "m" and not (ns.EventsData and ns.EventsData.IsOfficer(by)) then return end
    local id = table.concat({ sender, name, prof, src, ts }, "|")
    local buf = parts[id]
    if not buf then
        buf = { total = total, got = 0, t = GetTime() }
        parts[id] = buf
    end
    if not buf[part] then
        buf[part] = p[11] or ""
        buf.got = buf.got + 1
    end
    if buf.got < buf.total then return end
    parts[id] = nil
    local keys = {}
    for i = 1, buf.total do
        for key in (buf[i] or ""):gmatch("[^,]+") do
            if key:match("^[si]%d+$") then keys[key] = true end
        end
    end
    if apply({ name = name, prof = prof, src = src, skill = skill, max = max, ts = ts, by = by, keys = keys }) then
        changed()
    end
end)

-- recipes: who knows what one needs
local askedCat, catTimers = {}, {}
function R.RequestCatalog(key)
    if R.Catalog(key) or (askedCat[key] and GetTime() - askedCat[key] < 60) then return end
    askedCat[key] = GetTime()
    Comm.Send("CQ^" .. key)
end

local askedDetails = {}
function R.RequestDetails(key)
    if R.EN or askedDetails[key] then return end
    askedDetails[key] = true
    -- spread over time: a tab full of recipes doesn't flood the channel at once
    local n = 0
    for _ in pairs(askedDetails) do n = n + 1 end
    C_Timer.After(math.min(120, n * 0.4), function() Comm.Send("CQ^" .. key) end)
end

Comm.On("CQ", function(_, p)
    local key = p[2]
    local c = key and R.Catalog(key)
    if not c or catTimers[key] then return end
    catTimers[key] = C_Timer.NewTimer(0.5 + math.random() * 3, function()
        catTimers[key] = nil
        Comm.Send(serCatalog(key, c))
    end)
end)

Comm.On("C", function(_, p)
    local key = p[2]
    if not key or not key:match("^[si]%d+$") then return end
    if catTimers[key] then catTimers[key]:Cancel() catTimers[key] = nil end   -- someone answered
    local reag = {}
    for pair in (p[8] or ""):gmatch("[^;]+") do
        local id, n = pair:match("^(%d+):(%d+)$")
        if id then reag[#reag + 1] = tonumber(id) reag[#reag + 1] = tonumber(n) end
    end
    local src = p[10] == "s" and "s" or "g"
    local ts = tonumber(p[9]) or 0
    if src == "s" and ts > ns.Now() + 3600 then ts = ns.Now() end      -- no scans from the future
    if addCatalog(key, { item = tonumber(p[3]) or 0, spell = tonumber(p[4]) or 0, made = tonumber(p[5]) or 1,
        prof = tonumber(p[6]) or 0, name = ns.Clean(p[7] or "", 60), reag = reag, src = src, ts = ts,
        fc = (p[11] and p[11] ~= "" and englishName(p[11]) ~= "") and ns.Clean(p[11], 40) or nil,
        amt = tonumber(p[12]) }) then
        changed()
    end
end)

-- ---------------------------------------------------------------------------
-- catching up: compare 16 buckets, then entry by entry inside the ones that differ
-- ---------------------------------------------------------------------------

local function bucketEntries(b)
    local s = R.Store()
    local out = {}
    if not s then return out end
    for _, e in pairs(s.crafters) do
        if bucketOf(e.name) == b then out[#out + 1] = e end
    end
    table.sort(out, function(x, y) return entryKey(x.name, x.prof, x.src) < entryKey(y.name, y.prof, y.src) end)
    return out
end

local function entryLine(e) return ("%s~%d~%s~%d"):format(e.name, e.prof, e.src, e.ts) end

local function bucketDigest(b)
    local lines = {}
    for i, e in ipairs(bucketEntries(b)) do lines[i] = entryLine(e) end
    return ns.Hash(table.concat(lines, ","))
end

local function digests()
    local t = {}
    for b = 1, BUCKETS do t[b] = bucketDigest(b) end
    return t
end

local function sendBucket(b)
    local dig = bucketDigest(b)
    local head = ("KI^%d^%s^"):format(b, dig)
    local cur, size = {}, #head
    local list = bucketEntries(b)
    if #list == 0 then Comm.Send(head, "KI" .. b) return end
    for _, e in ipairs(list) do
        local line = entryLine(e)
        if size + #line + 1 > CHUNK then
            Comm.Send(head .. table.concat(cur, ","))
            cur, size = {}, #head
        end
        cur[#cur + 1] = line
        size = size + #line + 1
    end
    if #cur > 0 then Comm.Send(head .. table.concat(cur, ",")) end
end

-- answer after a random wait, unless someone with the same bucket answers first
local bucketTimers = {}
local function scheduleBucket(b)
    if bucketTimers[b] then return end
    local officer = ns.EventsData and ns.EventsData.IAmOfficer()
    bucketTimers[b] = C_Timer.NewTimer(officer and (1 + math.random() * 2) or (3 + math.random() * 5), function()
        bucketTimers[b] = nil
        sendBucket(b)
    end)
end

-- tell others what changed here (after an import), bucket by bucket
local announceTimer
function R.Announce()
    if announceTimer then return end
    announceTimer = C_Timer.NewTimer(5, function()
        announceTimer = nil
        Comm.Send("KQ^" .. table.concat(digests(), ","), "KQ")
    end)
end

Comm.On("KQ", function(_, p)
    local theirs = ns.Split(p[2] or "", ",")
    local mine = digests()
    for b = 1, BUCKETS do
        if theirs[b] and theirs[b] ~= mine[b] then scheduleBucket(b) end
    end
end)

local asked = {}
local function requestEntry(name, prof, src, target)
    local k = entryKey(name, prof, src)
    if asked[k] and GetTime() - asked[k] < 20 then return end
    asked[k] = GetTime()
    Comm.Send(("KR^%s^%d^%s^%s"):format(name, prof, src, target))
end

local heard = {}
Comm.On("KI", function(sender, p)
    local b, dig = tonumber(p[2]), p[3]
    if not b or b < 1 or b > BUCKETS then return end
    if dig == bucketDigest(b) then
        if bucketTimers[b] then bucketTimers[b]:Cancel() bucketTimers[b] = nil end
        return
    end
    local s = R.Store()
    if not s then return end
    local hk = sender .. "|" .. b
    local h = heard[hk]
    if not h or h.dig ~= dig then
        h = { dig = dig, set = {} }
        heard[hk] = h
        -- once the whole list is in: do they lack anything I have?
        C_Timer.After(3, function()
            heard[hk] = nil
            for _, e in ipairs(bucketEntries(b)) do
                local t = h.set[entryKey(e.name, e.prof, e.src)]
                if not t or t < e.ts then scheduleBucket(b) return end
            end
        end)
    end
    for line in (p[4] or ""):gmatch("[^,]+") do
        local name, prof, src, ts = line:match("^(.+)~(%d+)~(%a)~(%d+)$")
        if name then
            prof, ts = tonumber(prof), tonumber(ts)
            local k = entryKey(name, prof, src)
            h.set[k] = ts
            local cur = s.crafters[k]
            if not cur or cur.ts < ts then requestEntry(name, prof, src, sender) end
        end
    end
end)

Comm.On("KR", function(_, p)
    local name, prof, src, target = p[2], tonumber(p[3]), p[4], p[5]
    if not ns.SameChar(target, ns.Me()) then
        asked[entryKey(name or "", prof or 0, src or "")] = GetTime()
        return
    end
    local s = R.Store()
    local e = s and prof and s.crafters[entryKey(name, prof, src)]
    if e then R.SendEntry(e, 3) end
end)

-- ---------------------------------------------------------------------------
-- start-up
-- ---------------------------------------------------------------------------

-- the refresh button: FojjiCore again, then compare the book with the others
function R.Sync()
    if not IsInGuild() then return end
    R.ImportFojji(true)
    Comm.Send("KQ^" .. table.concat(digests(), ","), "KQ")
    changed()
end

local started = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if started then return end
    started = true
    C_Timer.After(25, function()
        if not IsInGuild() then return end
        R.ImportFojji(true)
        Comm.Send("KQ^" .. table.concat(digests(), ","), "KQ")
    end)
end)

ns.On("GET_ITEM_INFO_RECEIVED", itemsArrived)
ns.On("ITEM_DATA_LOAD_RESULT", itemsArrived)

-- ---------------------------------------------------------------------------
-- sections: enchants, potions, flasks, and the crafted items of BiS lists
-- (BiS lists come from FojjiCore: BiS, its pre-raid lists for WoW Forever)
-- ---------------------------------------------------------------------------

function R.ProfOf(key, entry)
    local c = R.Catalog(key)
    if c and c.prof and c.prof ~= 0 then return c.prof end
    for _, e in ipairs(entry and entry.crafters or {}) do return e.prof end
end

-- ---------------------------------------------------------------------------
-- categories of crafted items, as in the profession window: epic and rare gear on their own,
-- then gear by slot, then everything else by item type (game data: English)
-- ---------------------------------------------------------------------------

local SLOT_GROUP = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back",
    INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_BODY = "Shirt", INVTYPE_TABARD = "Tabard",
    INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs",
    INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket",
    INVTYPE_WEAPON = "One-Hand", INVTYPE_WEAPONMAINHAND = "Main Hand", INVTYPE_WEAPONOFFHAND = "Off Hand",
    INVTYPE_2HWEAPON = "Two-Hand", INVTYPE_SHIELD = "Shield", INVTYPE_HOLDABLE = "Held In Off-hand",
    INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Ranged", INVTYPE_RELIC = "Relic",
    INVTYPE_AMMO = "Ammo", INVTYPE_BAG = "Bag", INVTYPE_QUIVER = "Bag",
}
-- item classes and subclasses by number, in English (Enum.ItemClass / item subclass ids)
local SUBCLASS_EN = {
    [0] = { [0] = "Consumable", [1] = "Potion", [2] = "Elixir", [3] = "Flask", [4] = "Scroll",
        [5] = "Food & Drink", [6] = "Item Enhancement", [7] = "Bandage", [8] = "Other", any = "Consumable" },
    [1] = { any = "Bag" },
    [3] = { any = "Gem" },
    [5] = { any = "Reagent" },
    [6] = { [2] = "Arrow", [3] = "Bullet", any = "Ammo" },
    [7] = { [1] = "Parts", [2] = "Explosives", [3] = "Devices", [4] = "Jewelcrafting", [5] = "Cloth",
        [6] = "Leather", [7] = "Metal & Stone", [8] = "Cooking", [9] = "Herb", [10] = "Elemental",
        [11] = "Other", [12] = "Enchanting", [13] = "Materials", any = "Trade Goods" },
    [8] = { any = "Item Enhancement" },
    [9] = { any = "Recipe" },
    [11] = { any = "Quiver" },
    [12] = { any = "Quest" },
    [13] = { any = "Key" },
    [15] = { [0] = "Junk", [1] = "Reagent", [2] = "Companion Pets", [3] = "Holiday", [4] = "Other",
        [5] = "Mount", any = "Miscellaneous" },
}

local GROUP_ORDER = { "Epic", "Rare", "Head", "Neck", "Shoulder", "Back", "Chest", "Shirt", "Tabard", "Wrist",
    "Hands", "Waist", "Legs", "Feet", "Finger", "Trinket", "One-Hand", "Main Hand", "Off Hand", "Two-Hand",
    "Shield", "Held In Off-hand", "Ranged", "Relic", "Ammo", "Bag" }
local GROUP_RANK = {}
for i, g in ipairs(GROUP_ORDER) do GROUP_RANK[g] = i end

-- sort order of a category: gear first, then item types by name, "Other" last
function R.GroupRank(cat)
    if cat == "Other" then return 1000 end
    return GROUP_RANK[cat] or 500
end

-- the category of a recipe's item; nil while the game is still loading the item
function R.ItemCategory(key)
    local c = R.Catalog(key)
    local item = c and c.item
    if not item or item == 0 then return "Other" end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, name, _, quality, _, _, _, subType, _, equipLoc = pcall(getInfo, item)
    if not ok or not name then
        loadItem(item)
        return nil
    end
    local slot = equipLoc and equipLoc ~= "" and SLOT_GROUP[equipLoc]
    if slot or (equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" and equipLoc ~= "INVTYPE_NON_EQUIP") then
        if quality == 4 then return "Epic" end
        if quality == 3 then return "Rare" end
        return slot or "Other"
    end
    -- the item's class by number, named in English: the same on every game client
    local classID, subID
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then
        local ok2, _, _, _, _, _, cid, sid = pcall(instant, item)
        if ok2 then classID, subID = cid, sid end
    end
    local byClass = classID and SUBCLASS_EN[classID]
    local name = byClass and (byClass[subID] or byClass.any)
    if name then return name end
    if R.EN and type(subType) == "string" and subType ~= "" and not ns.Secret(subType) then return subType end
    return "Other"
end

-- ---------------------------------------------------------------------------
-- cooking: grouped by the stat its "Well Fed" buff gives, read from the item's Use: text
-- (game data: English, as the client is enUS)
-- ---------------------------------------------------------------------------

-- checked in this order; a buff with several stats is named by all of them
local FOOD_STATS = {
    { "Healing Power",  { "healing power", "healing done", "increases healing", "increase healing", "bonus healing" } },
    { "Spell Power",    { "spell power", "spell damage", "damage and healing done by magical spells", "damage done by spells" } },
    { "Attack Power",   { "attack power" } },
    { "Hit",            { "hit rating", "chance to hit" } },
    { "Crit",           { "critical strike", "crit rating", "critical hit" } },
    { "Haste",          { "haste" } },
    { "Mana Regen",     { "mana every 5", "mana per 5", "mp5", "mana regen" } },
    { "Health Regen",   { "health every 5", "health per 5", "hp5" } },
    { "Strength",       { "strength" } },
    { "Agility",        { "agility" } },
    { "Intellect",      { "intellect" } },
    { "Spirit",         { "spirit" } },
    { "Stamina",        { "stamina" } },
    { "Resistance",     { "resistance" } },
    { "Armor",          { "armor" } },
    { "Defense",        { "defense" } },
}
local FOOD_RANK = {}
for i, s in ipairs(FOOD_STATS) do FOOD_RANK[s[1]] = i end
local FOOD_TAIL = { ["Food"] = 900, ["Drink"] = 901, ["Food & Drink"] = 902, ["Special"] = 903, ["Other"] = 1000 }

local foodCache, foodAmount, spellLoading = {}, {}, {}

local function spellLoaded()
    itemsArrived()
end

-- the Use: text of an item, or nil while the game is still loading it
-- a spell's description, or nil while the game is still loading it
local function spellDesc(spellID)
    if not spellID or ns.Secret(spellID) then return nil end
    local getDesc = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
    if not getDesc then return nil end
    local ok, d = pcall(getDesc, spellID)
    if ok and type(d) == "string" and not ns.Secret(d) and d ~= "" then return d end
    if not spellLoading[spellID] and Spell and Spell.CreateFromSpellID then
        spellLoading[spellID] = true
        local ok2, sp = pcall(Spell.CreateFromSpellID, Spell, spellID)
        if ok2 and sp and sp.ContinueOnSpellLoad then
            sp:ContinueOnSpellLoad(function() spellLoading[spellID] = nil spellLoaded() end)
        end
        C_Timer.After(5, function() spellLoading[spellID] = nil end)
    end
    return nil
end

-- the largest number in a text, durations and "every 5 sec" left out
local function biggestNumber(text)
    local nums = text:gsub("for %d+ %a+", ""):gsub("every %d+ %a+", "")
    local best = 0
    for n in nums:gmatch("%d[%d,%.]*") do
        local v = tonumber((n:gsub("[,%.]", ""))) or 0
        if v > best then best = v end
    end
    return best
end

local function useText(item)
    local spellID
    local getSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if getSpell then
        local ok, _, id = pcall(getSpell, item)
        if ok then spellID = id end
    end
    local d = spellDesc(spellID)
    if d then return d end
    -- fallback: the tooltip's lines
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, item)
        if ok and type(data) == "table" and data.lines then
            for _, l in ipairs(data.lines) do
                local t = l.leftText
                if type(t) == "string" and not ns.Secret(t) and t:find("^Use:") then return t end
            end
        end
    end
    return nil
end

-- the category of a dish by its buff; "Food"/"Drink"/"Food & Drink" with no buff,
-- "Special" for anything else; nil while the game is still loading it
function R.FoodCategory(key)
    local c = R.Catalog(key)
    local item = c and c.item
    if not item or item == 0 then return "Other" end
    if foodCache[item] then return foodCache[item] end
    if not R.EN then
        -- read from the guild: the text is in another language here
        if c.fc then
            foodCache[item], foodAmount[item] = c.fc, c.amt or 0
            return c.fc
        end
        R.RequestDetails(key)
        return nil
    end
    local text = useText(item)
    if not text then
        loadItem(item)
        return nil
    end
    local t = text:lower()
    local cat
    local fed = t:find("well fed", 1, true)
    if fed then
        -- only the buff's own sentence: "...well fed and gain 44 Healing Power for 15 min."
        local buff = t:sub(fed)
        buff = buff:match("^(.-)%.%s") or buff
        local found = {}
        for _, s in ipairs(FOOD_STATS) do
            for _, word in ipairs(s[2]) do
                if buff:find(word, 1, true) then found[#found + 1] = s[1] break end
            end
        end
        -- "Healing Power" and "Spell Power" both match "damage and healing done by magical spells"
        if #found > 1 and found[1] == "Healing Power" and found[2] == "Spell Power"
            and buff:find("damage and healing", 1, true) then
            table.remove(found, 1)
        end
        cat = #found > 0 and table.concat(found, " & ") or "Special"
        -- the size of the buff: the largest number in its sentence, durations and "every 5 sec" left out
        foodAmount[item] = biggestNumber(buff)
    else
        local hp = t:find("health", 1, true)
        local mana = t:find("mana", 1, true)
        if hp and mana then cat = "Food & Drink"
        elseif hp then cat = "Food"
        elseif mana then cat = "Drink"
        else cat = "Special" end
    end
    foodCache[item] = cat
    -- kept in the catalog, so it goes to clients in other languages too
    c.fc, c.amt = cat, foodAmount[item] or 0
    return cat
end

-- how much the dish's buff gives (0 without a buff or while loading)
function R.FoodAmount(key)
    local c = R.Catalog(key)
    local item = c and c.item
    if not item or item == 0 then return 0 end
    if not foodCache[item] then R.FoodCategory(key) end
    return foodAmount[item] or 0
end

-- enchants: the stat from the name ("Enchant Boots - Minor Agility" -> "Agility", rank words
-- left out) and its size from the spell's description ("...increase Agility by 7." -> 7)
local RANK_WORDS = { Minor = true, Lesser = true, Greater = true, Superior = true, Major = true,
    Mighty = true, Excellent = true, Strong = true, Exceptional = true, Improved = true }
local enchStat, enchAmount = {}, {}
function R.EnchantStat(key, name)
    if enchStat[key] then return enchStat[key] end
    local suffix = type(name) == "string" and name:match(" %- (.+)$") or name or ""
    local words = {}
    for w in suffix:gmatch("%S+") do
        if not RANK_WORDS[w] then words[#words + 1] = w end
    end
    local stat = #words > 0 and table.concat(words, " ") or suffix
    -- kept only for an English name: another language's name is a stand-in until the English one comes
    if englishName(name) ~= "" then enchStat[key] = stat end
    return stat
end
function R.EnchantAmount(key)
    if enchAmount[key] then return enchAmount[key] end
    local c = R.Catalog(key)
    if not R.EN then
        if c and c.amt then enchAmount[key] = c.amt return c.amt end
        R.RequestDetails(key)
        return 0
    end
    local _, id = splitKey(key)
    local spell = (c and c.spell and c.spell ~= 0 and c.spell) or id
    local d = spellDesc(tonumber(spell))
    if not d then return 0 end
    enchAmount[key] = biggestNumber(d)
    if c then c.amt = enchAmount[key] end
    return enchAmount[key]
end

-- before answering a catalog request: the details other-language clients need
function R.FillDetails(key)
    local c = R.Catalog(key)
    if not c then return end
    if c.prof == 185 and not c.fc then R.FoodCategory(key) end
    if c.prof == 333 and not c.amt then R.EnchantAmount(key) end
end

-- stat groups in FOOD_STATS order (by their first stat), then plain food, drinks, the rest
function R.FoodRank(cat)
    if FOOD_TAIL[cat] then return FOOD_TAIL[cat] end
    local first = cat:match("^(.-) & ") or cat
    return FOOD_RANK[first] or 800
end

-- "ench", "potion", "flask" or nil
function R.Kind(key, entry)
    local prof = R.ProfOf(key, entry)
    if prof == 333 then return "ench" end
    if prof == 171 then
        local name = R.RecipeName(key)
        if name:find("Flask", 1, true) then return "flask" end
        if name:find("Potion", 1, true) then return "potion" end
    end
    return nil
end

R.BIS_SPECS = {
    { class = "DRUID",   specs = { { "druid_balance", "Balance" }, { "druid_cat", "Feral (Cat)" }, { "druid_bear", "Feral (Bear)" }, { "druid_heal", "Restoration" } } },
    { class = "HUNTER",  specs = { { "hunter_bm", "Beast Mastery" }, { "hunter_mm", "Marksmanship" }, { "hunter_sv", "Survival" } } },
    { class = "MAGE",    specs = { { "mage_arcane", "Arcane" }, { "mage_fire", "Fire" }, { "mage_frost", "Frost" } } },
    { class = "PALADIN", specs = { { "paladin_heal", "Holy" }, { "paladin_tank", "Protection" }, { "paladin_ret", "Retribution" } } },
    { class = "PRIEST",  specs = { { "priest_disc", "Discipline" }, { "priest_holy", "Holy" }, { "priest_shadow", "Shadow" } } },
    { class = "ROGUE",   specs = { { "rogue_assassination", "Assassination" }, { "rogue_combat", "Combat" }, { "rogue_subtlety", "Subtlety" } } },
    { class = "SHAMAN",  specs = { { "shaman_ele", "Elemental" }, { "shaman_enh", "Enhancement" }, { "shaman_heal", "Restoration" } } },
    { class = "WARLOCK", specs = { { "warlock_affliction", "Affliction" }, { "warlock_demonology", "Demonology" }, { "warlock_destruction", "Destruction" } } },
    { class = "WARRIOR", specs = { { "warrior_arms", "Arms" }, { "warrior_fury", "Fury" }, { "warrior_tank", "Protection" } } },
}
R.BIS_SPEC_NAME = {}
for _, c in ipairs(R.BIS_SPECS) do
    for _, s in ipairs(c.specs) do R.BIS_SPEC_NAME[s[1]] = { class = c.class, name = s[2] } end
end

R.SLOTS = {
    { "head", "Head" }, { "neck", "Neck" }, { "shoulder", "Shoulder" }, { "back", "Back" }, { "chest", "Chest" },
    { "wrist", "Wrist" }, { "hands", "Hands" }, { "waist", "Waist" }, { "legs", "Legs" }, { "feet", "Feet" },
    { "rings", "Rings" }, { "trinkets", "Trinkets" }, { "mainhand", "Main Hand" }, { "offhand", "Off Hand" }, { "ranged", "Ranged" },
}
local SLOT_ORDER, SLOT_NAME = {}, {}
for i, s in ipairs(R.SLOTS) do SLOT_ORDER[s[1]], SLOT_NAME[s[1]] = i, s[2] end
R.SLOT_NAME, R.SLOT_ORDER = SLOT_NAME, SLOT_ORDER

local function bisLists()
    local G = FojjiCoreNS and FojjiCoreNS.DJ and FojjiCoreNS.DJ.Gear
    return G and type(G.PreRaid) == "table" and G.PreRaid or nil
end
function R.BisAvailable() return bisLists() ~= nil end

-- the recipe that makes an item: from the guild's book, then FojjiCore's recipe list
local itemToKey, itemToKeyGen
function R.KeyForItem(itemID)
    local s = R.Store()
    if not itemToKey or itemToKeyGen ~= s then
        itemToKey, itemToKeyGen = {}, s
        for key, c in pairs(s and s.catalog or {}) do
            if c.item and c.item ~= 0 then itemToKey[c.item] = itemToKey[c.item] or key end
        end
    end
    if itemToKey[itemID] then return itemToKey[itemID] end
    local f = fojjiData()
    local c = f and f.item[itemID]
    return c and ("s" .. c.spell) or nil
end
ns.Listen("RECIPES_CHANGED", function() itemToKey = nil end)

-- crafted items in one spec's lists ("*" = every spec): list of { key, item, slot, rank, specs }
function R.BisRecipes(specKey)
    local lists = bisLists()
    if not lists then return {} end
    local byKey, out = {}, {}
    for sk, slots in pairs(lists) do
        if specKey == "*" or sk == specKey then
            for slot, items in pairs(slots) do
                if type(items) == "table" then
                    for rank, item in ipairs(items) do
                        local key = R.KeyForItem(item)
                        if key then
                            local e = byKey[key]
                            if not e then
                                e = { key = key, item = item, slot = slot, rank = rank, specs = {} }
                                byKey[key] = e
                                out[#out + 1] = e
                            elseif rank < e.rank then
                                e.rank, e.slot = rank, slot
                            end
                            e.specs[sk] = true
                        end
                    end
                end
            end
        end
    end
    return out
end

-- which specs have the item of this recipe in their BiS lists: { { spec, slot, rank }, ... }
local CLASS_ORDER = {}
for i, c in ipairs(R.BIS_SPECS) do CLASS_ORDER[c.class] = i end
function R.BisSpecsFor(key)
    local lists = bisLists()
    if not lists or not key then return {} end
    local best = {}
    for sk, slots in pairs(lists) do
        for slot, items in pairs(slots) do
            if type(items) == "table" then
                for rank, item in ipairs(items) do
                    if R.KeyForItem(item) == key and (not best[sk] or rank < best[sk].rank) then
                        best[sk] = { spec = sk, slot = slot, rank = rank }
                    end
                end
            end
        end
    end
    local out = {}
    for _, e in pairs(best) do out[#out + 1] = e end
    table.sort(out, function(a, b)
        local ca, cb = R.BIS_SPEC_NAME[a.spec], R.BIS_SPEC_NAME[b.spec]
        local oa, ob = ca and CLASS_ORDER[ca.class] or 99, cb and CLASS_ORDER[cb.class] or 99
        if oa ~= ob then return oa < ob end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.spec < b.spec
    end)
    return out
end

-- ---------------------------------------------------------------------------
-- auction house: look for what is missing
-- ---------------------------------------------------------------------------

function R.AuctionOpen()
    return (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()) or false
end

-- a page about the recipe's item (or the recipe spell) on Wowhead's WoW Forever database
function R.WowheadURL(key)
    local c = R.Catalog(key)
    local kind, id = splitKey(key)
    local item = (c and c.item ~= 0 and c.item) or (kind == "i" and id) or nil
    if item then return "https://www.wowhead.com/forever/item=" .. item end
    local spell = (c and c.spell ~= 0 and c.spell) or (kind == "s" and id) or nil
    if spell then return "https://www.wowhead.com/forever/spell=" .. spell end
end

function R.WowheadItemURL(itemID)
    return itemID and ("https://www.wowhead.com/forever/item=" .. itemID) or nil
end

local LIST_NAME = "Saint Javelin Tools"

-- ---------------------------------------------------------------------------
-- prices from Auctionator: the last auction price it saw, else the vendor price it saved
-- ---------------------------------------------------------------------------

local CALLER = "Saint Javelin Tools"

function R.HasPrices()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.GetAuctionPriceByItemID and true or false
end

-- copper per item and where it came from ("ah" or "vendor"), or nil
function R.Price(itemID)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and itemID and itemID > 0) then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, CALLER, itemID)
    if ok and type(p) == "number" and p > 0 then return p, "ah" end
    if api.GetVendorPriceByItemID then
        local okV, v = pcall(api.GetVendorPriceByItemID, CALLER, itemID)
        if okV and type(v) == "number" and v > 0 then return v, "vendor" end
    end
    return nil
end

-- "1g 20s 5c" with the game's coin icons when it has them
function R.Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        local ok, s = pcall(C_CurrencyInfo.GetCoinTextureString, copper)
        if ok and s then return s end
    end
    if GetCoinTextureString then
        local ok, s = pcall(GetCoinTextureString, copper)
        if ok and s then return s end
    end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[#out + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 or g > 0 then out[#out + 1] = "|cffc7c7cf" .. s .. "s|r" end
    out[#out + 1] = "|cffeda55f" .. c .. "c|r"
    return table.concat(out, " ")
end

-- several items at once: an Auctionator shopping list (exact names, with the amounts to buy);
-- at the auction house Auctionator searches it straight away. items = { { name, count }, ... }
function R.ShoppingList(items)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api.CreateShoppingList) or #items == 0 then return false end
    local strings = {}
    for _, it in ipairs(items) do
        local s
        if api.ConvertToSearchString then
            local ok, r = pcall(api.ConvertToSearchString, LIST_NAME,
                { searchString = it[1], isExact = true, quantity = it[2] })
            if ok and type(r) == "string" then s = r end
        end
        strings[#strings + 1] = s or ('"' .. it[1] .. '"')
    end
    if not pcall(api.CreateShoppingList, LIST_NAME, LIST_NAME, strings) then return false end
    -- open Auctionator's shopping tab when this version has it
    pcall(function() if AuctionatorTabs_Shopping then AuctionatorTabs_Shopping:Click() end end)
    return true, LIST_NAME
end

-- one item with the game's own search box
function R.SearchAuction(names)
    if #names == 0 then return false end
    if not R.AuctionOpen() then return false, "відкрий аукціон" end
    local name = names[1]
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SearchBar then
        local bar = AuctionHouseFrame.SearchBar
        if bar.SetSearchText then bar:SetSearchText(name) end
        if bar.StartSearch then bar:StartSearch() end
        return true
    elseif AuctionFrame and AuctionFrame:IsShown() and BrowseName then
        if AuctionFrameTab1 and AuctionFrameTab_OnClick and AuctionFrame.selectedTab ~= 1 then
            AuctionFrameTab_OnClick(AuctionFrameTab1)
        end
        BrowseName:SetText(name)
        if AuctionFrameBrowse_Search then AuctionFrameBrowse_Search() end
        return true
    end
    return false
end
