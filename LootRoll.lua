local _, ns = ...

-- Loot rolls: when the raid leader or the master looter opens a boss's loot, a window with its
-- Epic and better items opens for them and for everyone in the group with the addon. The leader
-- or master looter clicks "Roll": the item is linked in raid chat with a call to /roll. Every
-- copy reads the rolls from the system messages ("Name rolls 57 (1-100)") and shows them by the
-- item, highest first; the leader or master looter gets a button by the winner: give the item
-- (master loot, loot window open) or announce the winner.
--
-- Between addons (from the leader or master looter only):
--   LL^source^list^n    the items: itemID:suffix:state, separated by ","  (state g given, x gone),
--                       n: the item being rolled for (0: none); sent again a few times
--   LA^source^index     the roll for this item starts
--   LG^source^index^name  given to (or won by) name
--   LX^source^index     taken from the loot by someone

local LR = {}
ns.LootRoll = LR

local UI = ns.UI
local C = UI.C

local ITEM_H = 44
local ROLL_H = 20
local ROLL_ROWS = 42      -- a full raid of 40 and the two headers
local ITEM_ROWS = 8
local MIN_QUALITY = 4   -- Epic

local frame
local items = {}        -- { key, link, icon, slot, rolls = { {name, value} }, given, gone, pendingTo }
local source            -- GUID of the corpse or chest this loot came from
local active            -- the item now being rolled for
local shownFor          -- the loot the window was opened for (resent lists don't reopen it)
local selected          -- the item the right side shows
local rollScroll, itemScroll = 0, 0

-- ---------------------------------------------------------------------------
-- the group
-- ---------------------------------------------------------------------------

local function groupUnits()
    local out = { "player" }
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do out[#out + 1] = "raid" .. i end
    else
        for i = 1, (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0) do out[#out + 1] = "party" .. i end
    end
    return out
end

local function unitFull(unit)
    local a, b = UnitName(unit)
    if type(a) ~= "string" or ns.Secret(a) then return nil end
    if type(b) == "string" and b ~= "" and not ns.Secret(b) then return a .. " " .. b end
    return a
end

-- the unit for a name in my group, or nil
local function unitOf(name)
    for _, u in ipairs(groupUnits()) do
        local full = unitFull(u)
        if full and (ns.SameChar(full, name) or ns.SameChar(ns.Canon(UnitName(u)), name)) then return u end
    end
end

local function colored(name)
    local u = unitOf(name)
    local cls = u and select(2, UnitClass(u))
    return ns.ColorName(ns.Short(name), cls)
end

local function lootMethod()
    local get = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if not get then return nil end
    local ok, method, partyMaster, raidMaster = pcall(get)
    if not ok then return nil end
    return method, partyMaster, raidMaster
end

local function isMasterLoot()
    local m = lootMethod()
    return m == "master" or (Enum and Enum.LootMethod and m == Enum.LootMethod.Masterlooter) or m == 2
end

local function iAmMasterLooter()
    local m, partyMaster, raidMaster = lootMethod()
    if not isMasterLoot() then return false end
    if partyMaster == 0 then return true end
    if raidMaster and IsInRaid() and UnitIsUnit("raid" .. raidMaster, "player") then return true end
    return false
end

-- is this unit the master looter
local function isMasterLooterUnit(unit)
    local m, partyMaster, raidMaster = lootMethod()
    if not isMasterLoot() or not unit then return false end
    if IsInRaid() then return raidMaster and UnitIsUnit("raid" .. raidMaster, unit) or false end
    if partyMaster == 0 then return UnitIsUnit(unit, "player") end
    return partyMaster and UnitIsUnit("party" .. partyMaster, unit) or false
end

-- may this group member run the rolls: the leader or the master looter
local function runs(name)
    local u = unitOf(name)
    return u and (UnitIsGroupLeader(u) or isMasterLooterUnit(u)) or false
end

-- may I run the rolls: raid leader, or the master looter
local function iRunLoot()
    if not IsInGroup() then return false end
    return UnitIsGroupLeader("player") or iAmMasterLooter()
end

local function say(text)
    local channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY") or nil
    if not channel then ns.Print("ти не в групі") return end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    pcall(send, text, channel)
end

-- ---------------------------------------------------------------------------
-- rolls from chat
-- ---------------------------------------------------------------------------

-- "%s rolls %d (%d-%d)" from the game's own string, so it follows the client language
local ROLL_PATTERN
local function rollPattern()
    if ROLL_PATTERN then return ROLL_PATTERN end
    local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^])", "%%%1")
    p = p:gsub("%%%d?%$?s", "(.+)"):gsub("%%%d?%$?d", "(%%d+)")
    ROLL_PATTERN = "^" .. p .. "$"
    return ROLL_PATTERN
end

-- main spec rolls 1-100, off spec 1-99
local SPEC_MAX = { ms = 100, os = 99 }
local SPEC_LABEL = { ms = "MS — мейн спек (1-100)", os = "OS — офспек (1-99)" }

-- the rolls of one spec (or all), highest first
local function sortedRolls(it, spec)
    local list = {}
    for _, r in ipairs(it.rolls) do
        if not spec or r.spec == spec then list[#list + 1] = r end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.at < b.at
    end)
    return list
end

-- who wins: main spec first; off spec only when nobody rolled for main spec
local function winners(it)
    local ms = sortedRolls(it, "ms")
    local list, spec = ms, "ms"
    if #ms == 0 then list, spec = sortedRolls(it, "os"), "os" end
    local out = {}
    for _, r in ipairs(list) do
        if r.value == list[1].value then out[#out + 1] = r end
    end
    return out, spec
end

local function onRoll(msg)
    if not active or active.given or active.gone or not ns.Plain(msg) then return end
    local name, value, lo, hi = msg:match(rollPattern())
    if not name then return end
    value, lo, hi = tonumber(value), tonumber(lo), tonumber(hi)
    if not value or lo ~= 1 or (hi ~= 100 and hi ~= 99) then return end
    local spec = hi == 100 and "ms" or "os"
    if not unitOf(name) then return end
    for _, r in ipairs(active.rolls) do
        if ns.SameChar(r.name, name) then
            r.again = (r.again or 0) + 1          -- only the first roll counts
            LR.Refresh()
            return
        end
    end
    active.rolls[#active.rolls + 1] = { name = ns.Canon(name), value = value, spec = spec, at = GetTime() }
    LR.Refresh()
end

-- ---------------------------------------------------------------------------
-- items by id: "itemID:suffix", so other copies can rebuild the link
-- ---------------------------------------------------------------------------

local function keyOf(link)
    local id, rest = link:match("item:(%d+)([%-%d:]*)")
    if not id then return nil end
    local f = { strsplit(":", rest or "") }
    -- item:id:enchant:gem1:gem2:gem3:gem4:suffix -> the suffix is the 7th field after the id
    local suffix = tonumber(f[7] or "") or 0
    return id .. ":" .. suffix
end

local function resolve(it)
    if it.link and it.link:find("|H", 1, true) then return end
    local id, suffix = it.key:match("^(%d+):(%-?%d+)$")
    if not id then return end
    local str = ("item:%s::::::%s"):format(id, suffix ~= "0" and suffix or "")
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, link = pcall(get, str)
    if ok and ns.Plain(link) then it.link = link end
    if not it.icon then
        local iget = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
        local ok2, icon = pcall(iget, tonumber(id))
        if ok2 then it.icon = icon end
    end
    it.link = it.link or ("[предмет " .. id .. "]")
end

local function indexOf(it)
    for i, x in ipairs(items) do if x == it then return i end end
end

-- loot messages go before anything else waiting in the queue
local function broadcast(text, key)
    if source and ns.Comm then ns.Comm.Send(text, key, true) end
end

-- the whole state: items, what became of them, and the item being rolled for
local function sendList()
    local parts = {}
    for _, it in ipairs(items) do
        parts[#parts + 1] = it.key .. ":" .. (it.given and "g" or it.gone and "x" or "")
    end
    broadcast(("LL^%s^%s^%d"):format(source, table.concat(parts, ","), active and indexOf(active) or 0), "LL")
end

-- a message can be lost: sent while the game held messages back, or reaching someone still in
-- a fight (hidden there). So the list goes out again a few times after the loot is opened.
local function resendList()
    local src = source
    for _, delay in ipairs({ 3, 8, 15, 30, 60 }) do
        C_Timer.After(delay, function()
            if source == src and iRunLoot() then sendList() end
        end)
    end
end

-- ---------------------------------------------------------------------------
-- the loot window
-- ---------------------------------------------------------------------------

local function lootOpen()
    return LootFrame and LootFrame:IsShown() or (GetNumLootItems and GetNumLootItems() > 0)
end

local function wanted(slot)
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    if not ns.Plain(link) then return nil end
    local icon, _, _, _, quality = GetLootSlotInfo(slot)
    if ns.Secret(quality) or (quality or 0) < MIN_QUALITY then return nil end
    return link, icon, quality
end

local function readLoot()
    local n = GetNumLootItems and GetNumLootItems() or 0
    -- nothing worth rolling (trash, a herb, gold): leave the list as it is
    local any = false
    for slot = 1, n do if wanted(slot) then any = true break end end
    if not any then return 0 end
    local src
    if GetLootSourceInfo then
        for slot = 1, n do
            local guid = GetLootSourceInfo(slot)
            if ns.Plain(guid) then src = guid break end
        end
    end
    -- loot from another boss: a new list (what was given stays given)
    if src and src ~= source then
        source = src
        items, active, selected = {}, nil, nil
        rollScroll, itemScroll = 0, 0
    end
    for _, it in ipairs(items) do it.slot = nil end
    local found = 0
    for slot = 1, n do
        local link, icon, quality = wanted(slot)
        if link then
            found = found + 1
            local it
            for _, x in ipairs(items) do
                if x.link == link and not x.slot and not x.given and not x.gone then it = x break end
            end
            if not it then
                it = { key = keyOf(link) or link, link = link, icon = icon, rolls = {} }
                items[#items + 1] = it
            end
            it.slot = slot
        end
    end
    -- the same loot without an item it had: someone took it meanwhile
    for _, it in ipairs(items) do
        if not it.slot and not it.given then it.gone = true end
    end
    return found
end

-- ---------------------------------------------------------------------------
-- giving
-- ---------------------------------------------------------------------------

local function canGive(it)
    return it.slot and iAmMasterLooter() and lootOpen() and GiveMasterLoot and GetMasterLootCandidate and true or false
end

local function give(it, name)
    if canGive(it) then
        for i = 1, 40 do
            local c = GetMasterLootCandidate(it.slot, i)
            if ns.Plain(c) and ns.SameChar(c, name) then
                it.pendingTo = ns.Canon(name)
                GiveMasterLoot(it.slot, i)
                broadcast(("LG^%s^%d^%s"):format(source, indexOf(it), it.pendingTo))
                say(("[SJT] %s отримує %s"):format(ns.Short(name), it.link))
                return
            end
        end
        ns.Print(ns.Short(name) .. " не може отримати цей предмет (немає серед кандидатів на лут)")
        return
    end
    -- no master loot here: tell the raid who won
    say(("[SJT] %s виграє %s"):format(ns.Short(name), it.link))
    it.given = ns.Canon(name)
    it.moveOn = true
    if active == it then active = nil end
    broadcast(("LG^%s^%d^%s"):format(source, indexOf(it), it.given))
    LR.Refresh()
end

-- ---------------------------------------------------------------------------
-- drawing
-- ---------------------------------------------------------------------------

local function statusOf(it)
    if it.given then return "|cff66dd66віддано: " .. colored(it.given) .. "|r" end
    if it.gone then return "|cff888888забрано з луту|r" end
    if it == active then return ("|cffffd100йде рол — %d|r"):format(#it.rolls) end
    if #it.rolls > 0 then
        local w, spec = winners(it)
        return ("рол завершено: %s %d (%s)"):format(colored(w[1].name), w[1].value, spec:upper())
    end
    return "|cff888888ще не ролили|r"
end

local function myRollFor(it)
    for _, r in ipairs(it.rolls) do if ns.SameChar(r.name, ns.Me()) then return r end end
end

function LR.Refresh()
    if not frame or not frame:IsShown() then return end
    -- an item just given or taken: on to the next one not yet rolled for (once; a click on it
    -- later shows it again)
    if selected and selected.moveOn then
        selected.moveOn = nil
        for _, x in ipairs(items) do
            if not x.given and not x.gone and #x.rolls == 0 then selected = x break end
        end
    end
    -- the items
    local maxScroll = math.max(0, #items - ITEM_ROWS)
    itemScroll = math.min(itemScroll, maxScroll)
    local runner = iRunLoot()
    for i, row in ipairs(frame.itemRows) do
        local it = items[i + itemScroll]
        row.item = it
        if it then
            resolve(it)
            row.icon:SetTexture(it.icon or 134400)
            row.name:SetText(it.link)
            row.status:SetText(statusOf(it))
            row.sel:SetShown(it == selected)
            local live = not it.given and not it.gone
            if runner then
                row.ms:Hide() row.os:Hide()
                row.roll:SetShown(true)
                row.roll:SetEnabled(live)
                row.roll:SetText(it == active and "Ще раз" or "Roll")
            else
                row.roll:Hide()
            end
            -- everyone else: MS and OS rolls by the item being rolled for
            local mine = myRollFor(it)
            local can = not runner and it == active and live
            row.ms:SetShown(can and not mine)
            row.os:SetShown(can and not mine)
            row.mine:SetShown(not runner and it == active and mine ~= nil)
            if mine then row.mine:SetText(("%d (%s)"):format(mine.value, mine.spec:upper())) end
            row:Show()
        else
            row:Hide()
        end
    end
    frame.empty:SetShown(#items == 0)
    -- the rolls of the selected item
    local it = selected
    -- main spec rolls, then off spec, each under its header
    local entries = {}
    local w, wspec = {}, nil
    if it then
        w, wspec = winners(it)
        for _, spec in ipairs({ "ms", "os" }) do
            local list = sortedRolls(it, spec)
            if #list > 0 then
                entries[#entries + 1] = { header = SPEC_LABEL[spec] }
                for k, r in ipairs(list) do entries[#entries + 1] = { r = r, place = k } end
            end
        end
    end
    frame.rollTitle:SetText(it and it.link or "Обери предмет ліворуч")
    frame.rollHint:SetShown(it ~= nil and #it.rolls == 0)
    local isWinner = {}
    for _, r in ipairs(w) do isWinner[r] = true end
    -- the window grows to show every roll, as far as the screen allows; past that, the wheel scrolls
    local screen = (UIParent:GetHeight() or 768) / math.max(0.1, frame:GetEffectiveScale() / UIParent:GetEffectiveScale())
    local fit = math.max(1, math.floor((screen - 60 - 34 - 24 - 54) / ROLL_H))
    local visible = math.min(ROLL_ROWS, fit, math.max(#entries, 1))
    local inner = math.max(ITEM_ROWS * ITEM_H, 30 + visible * ROLL_H + 26)
    frame:SetHeight(34 + inner + 24)
    rollScroll = math.min(rollScroll, math.max(0, #entries - visible))
    for i, row in ipairs(frame.rollRows) do
        local e = i <= visible and entries[i + rollScroll] or nil
        if e and e.header then
            row.header:SetText(e.header)
            row.header:Show()
            row.place:Hide() row.name:Hide() row.value:Hide() row.give:Hide()
            row.rollName = nil
            row:Show()
        elseif e then
            local r = e.r
            row.rollName = r.name
            row.header:Hide()
            row.place:Show() row.name:Show() row.value:Show()
            row.place:SetText(e.place .. ".")
            row.name:SetText(colored(r.name) .. (r.again and (" |cff888888(ролив ще %d)|r"):format(r.again) or ""))
            row.value:SetText(r.value)
            local winner = isWinner[r]
            row.value:SetTextColor(winner and 0.4 or 1, 1, winner and 0.4 or 1)
            local show = runner and winner and not it.given and not it.gone
            row.give:SetShown(show)
            if show then
                row.give:SetText(canGive(it) and "Віддати" or "Оголосити")
                row.give.name = r.name
            end
            row:Show()
        else
            row.rollName = nil
            row:Hide()
        end
    end
    frame.tie:SetShown(runner and #w > 1 and not (it and (it.given or it.gone)))
    -- everyone: MS or OS roll for the item now being rolled for
    local mine = it and it == active and myRollFor(it)
    local live = it ~= nil and it == active and not it.given and not it.gone
    frame.myMS:SetShown(live and not mine)
    frame.myOS:SetShown(live and not mine)
    frame.myDone:SetShown(live and mine and true or false)
    if mine then frame.myDone:SetText(("Твій рол: %d (%s)"):format(mine.value, mine.spec:upper())) end
end

local function rollMe(spec)
    if active and not active.given and not active.gone and not myRollFor(active) and RandomRoll then
        RandomRoll(1, SPEC_MAX[spec] or 100)
    end
end

local function startRoll(it)
    active, selected = it, it
    it.rolls = {}
    rollScroll = 0
    broadcast(("LA^%s^%d"):format(source, indexOf(it)))
    sendList()
    say(("[SJT] Рол на %s — MS: /roll, OS: /roll 99"):format(it.link))
    LR.Refresh()
end

local function build()
    frame = UI.Window("SaintJavelinToolsLootRoll", UIParent, 700, 34 + ITEM_ROWS * ITEM_H + 24, { title = "Розролювання луту" })
    local pos = ns.db and ns.db.lootRollPos
    if pos then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -120)   -- grows downwards with the rolls
    end
    frame:SetClampedToScreen(true)
    -- moved by its title bar; the place is kept
    function frame:OnMoved()
        local x, y = self:GetLeft(), self:GetTop()
        if x and y and ns.db then ns.db.lootRollPos = { x = x, y = y } end
    end
    frame:SetFrameStrata("HIGH")

    -- left: the items
    local left = CreateFrame("Frame", nil, frame)
    left:SetPoint("TOPLEFT", 12, -34)
    left:SetSize(360, ITEM_ROWS * ITEM_H)
    left:EnableMouseWheel(true)
    left:SetScript("OnMouseWheel", function(_, d)
        itemScroll = math.max(0, math.min(math.max(0, #items - ITEM_ROWS), itemScroll - d))
        LR.Refresh()
    end)
    frame.itemRows = {}
    for i = 1, ITEM_ROWS do
        local row = CreateFrame("Button", nil, left)
        row:SetHeight(ITEM_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ITEM_H)
        row:SetPoint("RIGHT")
        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        if i % 2 == 1 then bg:SetColorTexture(1, 1, 1, 0.06) else bg:SetColorTexture(0, 0, 0, 0.3) end
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(0.3, 0.6, 1, 0.22)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(34, 34)
        row.icon:SetPoint("LEFT", 5, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.roll = UI.Button(row, "Roll", 64, 24, "primary")
        row.roll:SetPoint("RIGHT", -6, 0)
        row.roll:SetScript("OnClick", function()
            if not row.item then return end
            if iRunLoot() then startRoll(row.item) end
        end)
        row.roll:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Почати рол на цей предмет", 1, 1, 1)
            GameTooltip:AddLine("Посилання на предмет піде в рейд-чат; роли рахуються заново", 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        row.roll:SetScript("OnLeave", GameTooltip_Hide)
        local function specButton(spec, label, x)
            local b = UI.Button(row, label, 30, 24, spec == "ms" and "primary" or nil)
            b:SetPoint("RIGHT", x, 0)
            b:SetScript("OnClick", function() rollMe(spec) end)
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(SPEC_LABEL[spec], 1, 1, 1)
                GameTooltip:AddLine(("/roll 1-%d"):format(SPEC_MAX[spec]), 0.7, 0.7, 0.7)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", GameTooltip_Hide)
            return b
        end
        row.os = specButton("os", "OS", -6)
        row.ms = specButton("ms", "MS", -40)
        row.mine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.mine:SetPoint("RIGHT", -8, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -2)
        row.name:SetPoint("RIGHT", row.roll, "LEFT", -6, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.status:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 2)
        row.status:SetPoint("RIGHT", row.roll, "LEFT", -6, 0)
        row.status:SetJustifyH("LEFT")
        row.status:SetWordWrap(false)
        row:SetScript("OnClick", function(self)
            if self.item then selected = self.item rollScroll = 0 LR.Refresh() end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.item then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.item.link)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        frame.itemRows[i] = row
    end
    frame.empty = left:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.empty:SetPoint("CENTER")
    frame.empty:SetWidth(320)              -- wraps inside the list, never past the window
    frame.empty:SetJustifyH("CENTER")
    frame.empty:SetWordWrap(true)
    frame.empty:SetText("Тут з'являться Epic-предмети,\nколи лідер або Master Looter відкриє лут з боса")

    -- right: the rolls
    local right = CreateFrame("Frame", nil, frame)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
    right:SetPoint("BOTTOMRIGHT", -12, 24)
    local rbg = right:CreateTexture(nil, "BACKGROUND")
    rbg:SetAllPoints()
    rbg:SetColorTexture(0, 0, 0, 0.3)
    right:EnableMouseWheel(true)
    right:SetScript("OnMouseWheel", function(_, d)
        rollScroll = math.max(0, rollScroll - d)
        LR.Refresh()
    end)
    frame.rollTitle = right:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.rollTitle:SetPoint("TOPLEFT", 8, -8)
    frame.rollTitle:SetPoint("RIGHT", -8, 0)
    frame.rollTitle:SetJustifyH("LEFT")
    frame.rollTitle:SetWordWrap(false)
    frame.rollHint = right:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.rollHint:SetPoint("TOPLEFT", 8, -40)
    frame.rollHint:SetPoint("RIGHT", -8, 0)
    frame.rollHint:SetJustifyH("LEFT")
    frame.rollHint:SetText("Ще ніхто не ролив.")
    frame.rollRows = {}
    for i = 1, ROLL_ROWS do
        local row = CreateFrame("Button", nil, right)
        row:SetHeight(ROLL_H)
        row:SetPoint("TOPLEFT", 0, -30 - (i - 1) * ROLL_H)
        row:SetPoint("RIGHT")
        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        if i % 2 == 1 then bg:SetColorTexture(1, 1, 1, 0.05) end
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        -- right click on a roller: give the item to them, winner or not
        row:RegisterForClicks("RightButtonUp")
        row:SetScript("OnClick", function(self)
            local it, name = selected, self.rollName
            if not it or not name or it.given or it.gone or not iRunLoot() then return end
            if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateTitle(colored(name))
                root:CreateButton(canGive(it) and "Віддати" or "Віддати (оголосити в рейд)", function()
                    give(it, name)
                end)
            end)
        end)
        row.header = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.header:SetPoint("LEFT", 8, 0)
        row.header:Hide()
        row.place = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.place:SetPoint("LEFT", 8, 0)
        row.place:SetWidth(24)
        row.place:SetJustifyH("RIGHT")
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", 38, 0)
        row.name:SetWidth(150)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.value:SetPoint("LEFT", 192, 0)
        row.value:SetWidth(30)
        row.value:SetJustifyH("RIGHT")
        row.give = UI.Button(row, "Віддати", 74, 18, "primary")
        row.give:SetPoint("RIGHT", -6, 0)
        row.give:SetScript("OnClick", function(self)
            if selected and self.name then give(selected, self.name) end
        end)
        row.give:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if selected and canGive(selected) then
                GameTooltip:AddLine("Віддати предмет " .. ns.Short(self.name), 1, 1, 1)
                GameTooltip:AddLine("Master Loot: предмет одразу піде гравцю", 0.7, 0.7, 0.7, true)
            else
                GameTooltip:AddLine("Оголосити в рейд, що виграв " .. ns.Short(self.name), 1, 1, 1)
                GameTooltip:AddLine("Віддати одразу можна, коли ти Master Looter і лут з боса відкритий", 0.7, 0.7, 0.7, true)
            end
            GameTooltip:AddLine("Правий клік по іншому гравцю — віддати йому", 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        row.give:SetScript("OnLeave", GameTooltip_Hide)
        frame.rollRows[i] = row
    end
    frame.myOS = UI.Button(right, "OS", 50, 22)
    frame.myOS:SetPoint("TOPRIGHT", -8, -4)
    frame.myOS:SetScript("OnClick", function() rollMe("os") end)
    frame.myMS = UI.Button(right, "MS", 50, 22, "primary")
    frame.myMS:SetPoint("RIGHT", frame.myOS, "LEFT", -4, 0)
    frame.myMS:SetScript("OnClick", function() rollMe("ms") end)
    for spec, b in pairs({ ms = frame.myMS, os = frame.myOS }) do
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(SPEC_LABEL[spec], 1, 1, 1)
            GameTooltip:AddLine(("/roll 1-%d"):format(SPEC_MAX[spec]), 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end
    frame.myDone = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.myDone:SetPoint("TOPRIGHT", -10, -9)
    frame.rollTitle:SetPoint("RIGHT", frame.myMS, "LEFT", -8, 0)
    frame.tie = right:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.tie:SetPoint("BOTTOMLEFT", 8, 8)
    frame.tie:SetText("Нічия — можна натиснути «Ще раз» або віддати будь-кому з переможців")

    frame.foot = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.foot:SetPoint("BOTTOMLEFT", 14, 8)
    frame.foot:SetText("MS — /roll 1-100, OS — /roll 1-99. Рахується перший рол кожного гравця; MS виграє перед OS")
    frame:Hide()
end

function LR.Show()
    if not frame then build() end
    frame:Show()
    if not selected then selected = active or items[1] end
    LR.Refresh()
end

function LR.Toggle()
    if frame and frame:IsShown() then frame:Hide() else LR.Show() end
end

-- ---------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------

ns.On("LOOT_OPENED", function()
    if not iRunLoot() then return end
    if readLoot() > 0 then
        sendList()
        resendList()
        if not (ns.db and ns.db.lootRoll == false) then LR.Show() end
    end
    LR.Refresh()
end)

ns.On("LOOT_SLOT_CLEARED", function(_, slot)
    for _, it in ipairs(items) do
        if it.slot == slot then
            it.slot = nil
            it.moveOn = true
            if it.pendingTo then it.given, it.pendingTo = it.pendingTo, nil
            elseif not it.given then
                it.gone = true
                broadcast(("LX^%s^%d"):format(source, indexOf(it)))
            end
            if active == it then active = nil end
        end
    end
    LR.Refresh()
end)

ns.On("LOOT_CLOSED", function()
    for _, it in ipairs(items) do it.slot, it.pendingTo = nil, nil end
    LR.Refresh()
end)

ns.On("CHAT_MSG_SYSTEM", function(_, msg) onRoll(msg) end)

-- from the leader or master looter
local function fromRunner(sender, src)
    return ns.Plain(src) and src ~= "" and runs(sender)
end

if ns.Comm then
    ns.Comm.On("LL", function(sender, p)
        if not fromRunner(sender, p[2]) or iRunLoot() then return end
        if p[2] ~= source then
            source = p[2]
            items, active, selected = {}, nil, nil
            rollScroll, itemScroll = 0, 0
        end
        local i = 0
        for part in (p[3] or ""):gmatch("[^,]+") do
            local id, suffix, state = part:match("^(%d+):(%-?%d+):?(%a?)$")
            if id then
                i = i + 1
                local key = id .. ":" .. suffix
                local it = items[i]
                if not it or it.key ~= key then
                    it = { key = key, rolls = {} }
                    items[i] = it
                end
                if state == "x" then it.gone = true end
                if state == "g" and not it.given then it.given = "?" end
            end
        end
        for k = #items, i + 1, -1 do items[k] = nil end
        -- the item being rolled for (LA may have been lost)
        local a = items[tonumber(p[4] or "") or 0]
        if a and a ~= active and not a.given and not a.gone then
            active, selected = a, a
            a.rolls = {}
            a.startAt = GetTime()
            rollScroll = 0
            shownFor = nil
        end
        -- opens once for this loot (and again when a roll starts); a closed window stays closed
        if i > 0 and shownFor ~= source and not (ns.db and ns.db.lootRoll == false) then
            shownFor = source
            LR.Show()
        end
        LR.Refresh()
    end)
    ns.Comm.On("LA", function(sender, p)
        if not fromRunner(sender, p[2]) or p[2] ~= source then return end
        local it = items[tonumber(p[3] or "")]
        if not it then return end
        -- just started by the leader's chat message: keep the rolls that came since; otherwise a
        -- new roll (also "Ще раз" on the same item)
        if active ~= it or GetTime() - (it.startAt or 0) > 5 then
            active, selected = it, it
            it.rolls = {}
            rollScroll = 0
        end
        it.startAt = GetTime()
        if not (ns.db and ns.db.lootRoll == false) then LR.Show() end
        LR.Refresh()
    end)
    ns.Comm.On("LG", function(sender, p)
        if not fromRunner(sender, p[2]) or p[2] ~= source then return end
        local it = items[tonumber(p[3] or "")]
        if not it or not ns.Plain(p[4]) then return end
        it.given = ns.Canon(p[4])
        it.moveOn = true
        if active == it then active = nil end
        LR.Refresh()
    end)
    ns.Comm.On("LX", function(sender, p)
        if not fromRunner(sender, p[2]) or p[2] ~= source then return end
        local it = items[tonumber(p[3] or "")]
        if not it then return end
        it.gone = true
        it.moveOn = true
        if active == it then active = nil end
        LR.Refresh()
    end)
end

-- the leader's "[SJT] Рол на [item]" in chat starts the roll here too, in step with the /roll
-- messages that follow it (the addon message may come a moment later)
local function onGroupChat(_, msg, sender)
    if not ns.Plain(msg) or not ns.Plain(sender) or iRunLoot() then return end
    local id = msg:match("^%[SJT%] Рол на .-|Hitem:(%d+)")
    if not id or not runs(sender) then return end
    for _, it in ipairs(items) do
        if not it.given and not it.gone and it.key:match("^(%d+):") == id then
            -- a new roll, or "Ще раз" on the same item (unless LA has just started it)
            if active ~= it or GetTime() - (it.startAt or 0) > 5 then
                active, selected = it, it
                it.rolls = {}
                rollScroll = 0
                if not (ns.db and ns.db.lootRoll == false) then LR.Show() end
                LR.Refresh()
            end
            it.startAt = GetTime()
            return
        end
    end
end
for _, e in ipairs({ "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER" }) do
    ns.On(e, onGroupChat)
end

ns.On("GET_ITEM_INFO_RECEIVED", function() LR.Refresh() end)

-- for tests
LR._items = function() return items end
LR._pattern = rollPattern
