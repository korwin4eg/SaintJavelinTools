local _, ns = ...

local R = ns.RecipesData
local UI = {}
ns.RecipesUI = UI

local page
local sel = { key = nil, prof = nil, qty = 1 }
local LEFT_W = 360
local MAX_REAG = 10
local SRC_LABEL = { s = "скан", f = "FojjiCore", m = "вручну" }
local DOT_ON = "|TInterface\\FriendsFrame\\StatusIcon-Online:12:12|t"
local DOT_OFF = "|TInterface\\FriendsFrame\\StatusIcon-Offline:12:12|t"

-- ---------------------------------------------------------------------------
-- a link to copy (addons can't open a browser)
-- ---------------------------------------------------------------------------

local urlBox
function UI.ShowURL(url, what, title, hint)
    if not url then return end
    if not urlBox then
        local f = ns.UI.Window("SaintJavelinToolsURLFrame", UIParent, 460, 120, { strata = "DIALOG" })
        f:SetPoint("CENTER", 0, 160)
        f.label = f.TitleText
        f.edit = ns.UI.Edit(f.Inset)
        f.edit:SetHeight(24)
        f.edit:SetPoint("TOPLEFT", 4, -6)
        f.edit:SetPoint("RIGHT", f.Inset, "RIGHT", -4, 0)
        f.edit:SetScript("OnEscapePressed", function() f:Hide() end)
        f.edit:SetScript("OnEnterPressed", function() f:Hide() end)
        f.edit:SetScript("OnTextChanged", function(self, userInput)
            if userInput and f.url then self:SetText(f.url) self:HighlightText() end
        end)
        f.edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        f.hint = f.Inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        f.hint:SetPoint("TOPLEFT", f.edit, "BOTTOMLEFT", 2, -6)
        f.hint:SetText("Ctrl+C — скопіювати, потім встав у браузер")
        urlBox = f
    end
    urlBox.url = url
    urlBox:SetTitle(title or ("Wowhead: " .. (what or "")))
    urlBox.hint:SetText(hint or "Ctrl+C — скопіювати, потім встав у браузер")
    urlBox.edit:SetText(url)
    urlBox:Show()
    urlBox.edit:SetFocus()
    urlBox.edit:HighlightText()
end

local function member(name)
    return ns.EventsData and ns.EventsData.Member(name)
end

-- lower case for the search, Cyrillic letters too (string.lower knows only A-Z):
-- recipe names come in the language of each player's game client
local function cyrLower(c1, c2)
    local b1, b2 = c1:byte(), c2:byte()
    if b1 == 0xD0 then
        if b2 >= 0x90 and b2 <= 0x9F then return string.char(0xD0, b2 + 0x20) end
        if b2 >= 0xA0 and b2 <= 0xAF then return string.char(0xD1, b2 - 0x20) end
        if b2 >= 0x80 and b2 <= 0x8F then return string.char(0xD1, b2 + 0x10) end
    elseif b1 == 0xD2 and b2 == 0x90 then
        return string.char(0xD2, 0x91)
    end
    return c1 .. c2
end
local function lower(s)
    return ((s or ""):lower():gsub("([\208\210])([\128-\191])", cyrLower))
end

-- ---------------------------------------------------------------------------
-- left: search and list
-- ---------------------------------------------------------------------------

-- enchant categories, as in the profession window: "Enchant Boots - Minor Agility" goes under Boots
-- (game data: English); the rest (dust, rods, wands, oils) goes under Other
local ENCH_ORDER = { "Weapon", "2H Weapon", "Shield", "Chest", "Bracer", "Gloves", "Boots", "Cloak", "Other" }
local ENCH_RANK = {}
for i, c in ipairs(ENCH_ORDER) do ENCH_RANK[c] = i end
local function enchCategory(name)
    local c = type(name) == "string" and name:match("^Enchant (.-) %- ")
    return c or "Other"
end

-- folded categories, per tab: ns.db.recipeFold[tab][category] = true
local function collapsed(tab)
    ns.db.recipeFold = ns.db.recipeFold or {}
    if ns.db.enchCollapsed then                       -- the enchant folding of 0.6.7
        ns.db.recipeFold.ench = ns.db.recipeFold.ench or ns.db.enchCollapsed
        ns.db.enchCollapsed = nil
    end
    tab = tab or sel.cat
    ns.db.recipeFold[tab] = ns.db.recipeFold[tab] or {}
    return ns.db.recipeFold[tab]
end

local function recipeRowClick(row)
    if row.data.header then
        local c = collapsed()
        c[row.data.cat] = not c[row.data.cat] or nil
        UI.RefreshList()
        return
    end
    sel.key = row.data.key
    sel.qty = 1
    UI.RefreshList()
    UI.RefreshDetails()
end

local function initRecipeRow(row, d)
    if not row.built then
        row.built = true
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.1)
        row.sel = row:CreateTexture(nil, "BORDER")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(0.3, 0.65, 1, 0.3)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("LEFT", 3, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.count:SetPoint("RIGHT", -4, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row:SetScript("OnClick", recipeRowClick)
        row.hbg = row:CreateTexture(nil, "BACKGROUND")
        row.hbg:SetAllPoints()
        row.hbg:SetColorTexture(1, 1, 1, 0.05)
        row.htext = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.htext:SetPoint("LEFT", 8, 0)
        row.htext:SetJustifyH("LEFT")
    end
    row.data = d
    local header = d.header and true or false
    row.hbg:SetShown(header)
    row.htext:SetShown(header)
    row.icon:SetShown(not header)
    row.name:SetShown(not header)
    if header then
        row.htext:SetText(("%s  %s  |cff8c8c8c(%d)|r"):format(d.collapsed and "[+]" or "[-]", d.cat, d.n))
        row.count:SetText("")
        row.sel:Hide()
        return
    end
    row.icon:SetTexture(R.RecipeIcon(d.key))
    row.icon:SetDesaturated(d.total == 0)
    local name = d.total == 0 and ("|cff8c8c8c" .. d.name .. "|r") or d.name
    if d.tag then name = name .. "  |cff8c8c8c" .. d.tag .. "|r" end
    row.name:SetText(name)
    if d.total == 0 then
        row.count:SetText("|cff8c8c8cніхто|r")
    else
        row.count:SetText(d.online > 0 and ("|cff20ff20" .. d.online .. "|r / " .. d.total) or ("|cff8c8c8c0|r / " .. d.total))
    end
    row.sel:SetShown(d.key == sel.key)
end

-- tabs, two rows of four: the crafting professions (game data: English), then enchants,
-- Alchemy, First Aid and Cooking
local CATS = {
    { key = "164", label = "Blacksmithing", prof = 164 },
    { key = "165", label = "Leatherworking", prof = 165 },
    { key = "197", label = "Tailoring", prof = 197 },
    { key = "202", label = "Engineering", prof = 202 },
    { key = "ench", label = "Енчанти" },
    { key = "171", label = "Alchemy", prof = 171 },
    { key = "129", label = "First Aid", prof = 129 },
    { key = "185", label = "Cooking", prof = 185 },
}

-- Alchemy groups by the English name (the item's class is often just "Consumable" here)
local ALCH_ORDER = { "Flasks", "Elixirs", "Potions", "Transmutes", "Oils", "Other" }
local ALCH_RANK = {}
for i, c in ipairs(ALCH_ORDER) do ALCH_RANK[c] = i end
local ALCH_BY_CLASS = { Flask = "Flasks", Elixir = "Elixirs", Potion = "Potions" }
local function alchCategory(key)
    local en = R.EnglishRecipeName(key)
    if en then
        if en:find("^Transmute") then return "Transmutes" end
        if en:find("Flask", 1, true) then return "Flasks" end
        if en:find("Elixir", 1, true) then return "Elixirs" end
        if en:find("Potion", 1, true) or en:find("Draught", 1, true) then return "Potions" end
        if en:find("Oil", 1, true) then return "Oils" end
    else
        R.RequestDetails(key)
    end
    return ALCH_BY_CLASS[R.ItemCategory(key) or ""] or "Other"
end

local CAT_BY_KEY = {}
for _, c in ipairs(CATS) do CAT_BY_KEY[c.key] = c end
sel.cat = "164"

local function selectCat(key)
    sel.cat = key
    ns.db.recipeTab = key
    UI.RefreshList()
end

local function buildLeft(p)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(LEFT_W)

    -- the potion and flask tabs of 0.6.14 and earlier are Alchemy now
    if ns.db.recipeTab == "potion" or ns.db.recipeTab == "flask" then ns.db.recipeTab = "171" end
    if ns.db.recipeTab and CAT_BY_KEY[ns.db.recipeTab] then sel.cat = ns.db.recipeTab end
    page.cats = {}
    -- the tabs fill the width from the left edge to the right edge of the fold button and the
    -- list's scroll bar (LEFT_W - 2); columns share the odd pixels, so both edges line up
    local perRow, gap, span = 4, 4, LEFT_W - 2
    for i, c in ipairs(CATS) do
        local t = ns.UI.Button(left)
        local col, line = (i - 1) % perRow, math.floor((i - 1) / perRow)
        local x0 = math.floor(col * (span + gap) / perRow)
        local x1 = math.floor((col + 1) * (span + gap) / perRow) - gap
        t:SetSize(x1 - x0, 24)
        t:SetPoint("TOPLEFT", x0, -2 - line * 28)
        t:SetText(c.label)
        -- long profession names: the whole width for the label
        local fs = t:GetFontString()
        if fs then fs:ClearAllPoints() fs:SetPoint("CENTER", 0, 0) fs:SetWidth(0) end
        t.key = c.key
        t:SetScript("OnClick", function(self) selectCat(self.key) end)
        page.cats[i] = t
    end

    local okS, search = true, ns.UI.Search(left)
    if not okS then
        search = ns.UI.Edit(left)
        search:SetAutoFocus(false)
    end
    search:SetSize(160, 20)
    search:SetPoint("TOPLEFT", 6, -62)
    if search.Instructions then search.Instructions:SetText("Пошук рецепта…") end
    search:HookScript("OnTextChanged", function() UI.RefreshList() end)
    page.search = search

    -- fold or unfold every category of the tab at once
    local fold = ns.UI.Button(left)
    fold:SetSize(184, 22)
    fold:SetPoint("LEFT", search, "RIGHT", 8, 0)
    fold:SetScript("OnClick", function(self)
        local c = collapsed()
        for _, cat in ipairs(page.groupCats or {}) do c[cat] = self.collapse and true or nil end
        UI.RefreshList()
    end)
    fold:Hide()
    page.foldBtn = fold

    local add = ns.UI.Button(left)
    add:SetSize(150, 22)
    add:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -6, -6)
    add:SetText("+ Додати вручну")
    add:SetScript("OnClick", function() UI.OpenAddDialog() end)
    page.addBtn = add

    local total = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    total:SetPoint("TOPRIGHT", left, "TOPRIGHT", -4, -94)
    page.total = total

    local hdr = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hdr:SetPoint("TOPRIGHT", left, "TOPRIGHT", -20, -108)
    hdr:SetText("онлайн / усього")

    local box = CreateFrame("Frame", nil, left, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", 0, -120)
    box:SetPoint("BOTTOMRIGHT", -14, 78)
    local bar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(24)
    view:SetElementInitializer("Button", initRecipeRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    page.list = box

    local empty = left:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOP", box, "TOP", 0, -30)
    empty:SetWidth(LEFT_W - 30)
    page.empty = empty

    -- my professions and where the data comes from
    local foot = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    foot:SetPoint("BOTTOMLEFT", 4, 4)
    foot:SetPoint("BOTTOMRIGHT", -4, 4)
    foot:SetHeight(44)
    foot:SetJustifyH("LEFT")
    foot:SetJustifyV("BOTTOM")
    page.foot = foot

    -- one button per learned crafting profession: opens its window for a scan
    local strip = CreateFrame("Frame", nil, left)
    -- anchored to the column, not to the footer text: secure buttons cannot depend on text or textures
    strip:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 4, 52)
    strip:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 52)
    strip:SetHeight(20)
    strip.label = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    strip.label:SetPoint("LEFT", 0, 0)
    strip.label:SetText("Сканувати:")
    strip.buttons = {}
    page.scanStrip = strip
    return left
end

-- secure buttons: created and changed only out of combat
local pendingStrip = false
local stripFailed = false
-- the scan row must never break the list or the details: errors go to the error handler once
function UI.SafeRefreshScanStrip()
    if stripFailed then return end
    local ok, err = pcall(UI.RefreshScanStrip)
    if not ok then
        stripFailed = true
        if page and page.scanStrip then pcall(page.scanStrip.Hide, page.scanStrip) end
        geterrorhandler()("SaintJavelinTools scan buttons: " .. tostring(err))
    end
end
function UI.RefreshScanStrip()
    local strip = page and page.scanStrip
    if not strip then return end
    if InCombatLockdown() then pendingStrip = true return end
    pendingStrip = false
    local ids = R.MyLearned()
    local x = strip.label:GetStringWidth() + 8
    for i, id in ipairs(ids) do
        local b = strip.buttons[i]
        if not b then
            local ph
            b, ph = ns.UI.SecureButton(strip, "", 60, 20)
            b.slot = ph
            b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
            b:SetAttribute("type", "spell")
            b:HookScript("PreClick", function(self) if self.prof then R.ExpectScan(self.prof) end end)
            b:HookScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("Сканувати " .. (R.PROF[self.prof] and R.PROF[self.prof].name or ""))
                GameTooltip:AddLine("Відкриває вікно професії, оновлює твої рецепти в базі гільдії й закриває вікно.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", GameTooltip_Hide)
            strip.buttons[i] = b
        end
        b.prof = id
        b:SetAttribute("spell", R.ProfSpell(id))
        b:SetText(R.PROF[id].name)
        local w = (b:GetFontString() and b:GetFontString():GetStringWidth() or 60) + 16
        b.slot:SetWidth(w)
        b.slot:ClearAllPoints()
        b.slot:SetPoint("LEFT", strip, "LEFT", x, 0)
        if b.SetSelected then b:SetSelected(R.newRecipes) end
        b.slot:Show()
        x = x + w + 6
    end
    for i = #ids + 1, #strip.buttons do strip.buttons[i].slot:Hide() end
    ns.UI.SyncSecure()
    strip:SetShown(#ids > 0)
end
ns.On("PLAYER_REGEN_ENABLED", function()
    if pendingStrip then UI.SafeRefreshScanStrip() end
end)
ns.On("SKILL_LINES_CHANGED", function()
    if page and page:IsVisible() then UI.SafeRefreshScanStrip() end
end)

function UI.RefreshList()
    if not page then return end
    local index = R.Index()
    local q = lower(page.search:GetText())
    local list = {}
    local raw = page.search:GetText() or ""
    local function matches(name)
        return q == "" or lower(name):find(q, 1, true) or name:find(raw, 1, true)
    end
    local function counts(r)
        local seen, online, total = {}, 0, 0
        for _, e in ipairs(r and r.crafters or {}) do
            if not seen[e.name] then
                seen[e.name] = true
                total = total + 1
                local m = member(e.name)
                if m and m.online then online = online + 1 end
            end
        end
        return online, total
    end

    local section = sel.cat
    local tab = CAT_BY_KEY[section]
    for key, r in pairs(index) do
        local inTab
        if tab and tab.prof then
            inTab = R.ProfOf(key, r) == tab.prof
        else
            inTab = R.Kind(key, r) == section
        end
        if inTab then
            local name = R.RecipeName(key)
            if matches(name) then
                local online, total = counts(r)
                list[#list + 1] = { key = key, name = name, online = online, total = total }
            end
        end
    end
    if tab and tab.prof == 185 then
        -- cooking: the biggest buff first, then by name
        for _, e in ipairs(list) do e.amount = R.FoodAmount(e.key) end
        table.sort(list, function(a, b)
            if a.amount ~= b.amount then return a.amount > b.amount end
            return a.name < b.name
        end)
    elseif section == "ench" then
        -- enchants: by stat, the biggest first, then by name
        for _, e in ipairs(list) do
            e.stat = R.EnchantStat(e.key, R.EnglishRecipeName(e.key) or e.name)
            e.amount = R.EnchantAmount(e.key)
        end
        table.sort(list, function(a, b)
            if a.stat ~= b.stat then return a.stat < b.stat end
            if a.amount ~= b.amount then return a.amount > b.amount end
            return a.name < b.name
        end)
    else
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    local recipeCount = #list

    -- categories: enchants by the slot in their name, profession items by quality, slot or type
    local catOf, rankOf
    if section == "ench" then
        -- English names decide the slot, whatever the game client's language
        catOf = function(e)
            local en = R.EnglishRecipeName(e.key)
            if not en then R.RequestDetails(e.key) end
            return enchCategory(en)
        end
        rankOf = function(c)
            if c == "Other" then return 100 end
            return ENCH_RANK[c] or 50
        end
    elseif tab and tab.prof == 185 then
        catOf = function(e) return R.FoodCategory(e.key) or "Other" end
        rankOf = R.FoodRank
    elseif tab and tab.prof == 171 then
        catOf = function(e) return alchCategory(e.key) end
        rankOf = function(c) return ALCH_RANK[c] or 50 end
    elseif tab and tab.prof then
        catOf = function(e) return R.ItemCategory(e.key) or "Other" end
        rankOf = R.GroupRank
    end
    page.groupCats = nil
    if catOf then
        local groups, cats = {}, {}
        for _, e in ipairs(list) do
            local c = catOf(e)
            if not groups[c] then groups[c] = {} cats[#cats + 1] = c end
            table.insert(groups[c], e)
        end
        if #cats > 1 then
            table.sort(cats, function(a, b)
                local ra, rb = rankOf(a), rankOf(b)
                if ra ~= rb then return ra < rb end
                return a < b
            end)
            -- a search shows every match, folded or not
            local fold = collapsed(section)
            local grouped = {}
            page.groupCats = cats
            for _, c in ipairs(cats) do
                local folded = fold[c] and q == ""
                grouped[#grouped + 1] = { header = true, cat = c, n = #groups[c], collapsed = folded }
                if not folded then
                    for _, e in ipairs(groups[c]) do grouped[#grouped + 1] = e end
                end
            end
            list = grouped
        end
    end

    -- tabs and the fold-all button
    for _, t in ipairs(page.cats) do
        if t.key == sel.cat then t:LockHighlight() else t:UnlockHighlight() end
    end
    local cats = page.groupCats
    page.foldBtn:SetShown(cats ~= nil)
    if cats then
        local fold, anyOpen = collapsed(section), false
        for _, c in ipairs(cats) do if not fold[c] then anyOpen = true end end
        page.foldBtn.collapse = anyOpen
        page.foldBtn:SetText(anyOpen and "Згорнути всі" or "Розгорнути всі")
    end
    page.total:SetText(("Рецептів: %d"):format(recipeCount))
    if #list == 0 then
        if raw ~= "" then
            page.empty:SetText("Нічого не знайдено.")
        else
            page.empty:SetText("Тут поки нічого: ніхто з гільдії цього не вміє.")
        end
    else
        page.empty:SetText("")
    end
    page.list:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)

    -- footer
    local lines = {}
    local mine = R.Mine()
    if #mine > 0 then
        local parts = {}
        for _, e in ipairs(mine) do
            local p = R.PROF[e.prof]
            parts[#parts + 1] = ("%s %d/%d"):format(p and p.name or "?", e.skill or 0, e.max or 0)
        end
        lines[1] = "Мої професії в базі: " .. table.concat(parts, ", ")
    else
        lines[1] = "Відкрий вікно своєї професії, щоб додати свої рецепти."
    end
    local unscanned = R.MyUnscanned()
    if #mine > 0 and #unscanned > 0 then
        lines[#lines + 1] = "|cffff9933Ще не відкривав вікно професії: " .. R.ProfNames(unscanned):gsub("|cffffd100", ""):gsub("|r", "") .. "|r"
    elseif #mine == 0 and #unscanned > 0 then
        lines[1] = "Відкрий вікно професії " .. R.ProfNames(unscanned) .. ", щоб гільдія бачила твої рецепти."
    end
    if R.FojjiAvailable() then
        lines[#lines + 1] = ("|cff8c8c8cFojjiCore: імпортовано %d профес. гільдійців%s|r"):format(R.fojjiCount or 0,
            R.FojjiDataAvailable() and ", склад рецептів — з його бази" or "")
    end
    page.foot:SetText(table.concat(lines, "\n"))
    UI.SafeRefreshScanStrip()
end

-- ---------------------------------------------------------------------------
-- right: one recipe
-- ---------------------------------------------------------------------------

local function crafterClick(row, button)
    local e = row.entry
    if not e then return end
    if button == "RightButton" and MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(row, function(_, root)
            local m = member(e.name)
            root:CreateTitle(ns.ColorName(e.name, m and m.class))
            root:CreateButton("Шепнути", function() ns.Whisper(e.name) end)
            if e.src == "m" and R.CanEditManual() then
                root:CreateButton("|cffff6060Прибрати цей рецепт (вручну)|r", function()
                    R.SetManual(e.name, e.prof, sel.key, false)
                end)
            end
        end)
    else
        ns.Whisper(e.name)
    end
end

-- a whisper asking this crafter to make the selected recipe, with a link when the game has one
function UI.AskCraft(e)
    if not (e and sel.key) then return end
    local c = R.Catalog(sel.key)
    local name = R.RecipeName(sel.key)
    local link
    if c and c.item and c.item > 0 then
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local ok, _, l = pcall(getInfo, c.item)
        if ok and type(l) == "string" then link = l end
    elseif c and c.spell and c.spell > 0 then
        local getLink = (C_Spell and C_Spell.GetSpellLink) or GetSpellLink
        local ok, l = pcall(getLink, c.spell)
        if ok and type(l) == "string" then link = l end
    end
    local what = link or name
    local qty = math.max(1, sel.qty or 1)      -- "Скільки зробити"
    local text
    if R.Kind(sel.key, nil) == "ench" and not (c and c.item and c.item > 0) then
        text = ("Привіт! Можеш зробити енчант %s%s?"):format(what,
            qty > 1 and (" " .. qty .. " " .. ((qty % 10 >= 2 and qty % 10 <= 4 and (qty % 100 < 12 or qty % 100 > 14)) and "рази" or "разів")) or "")
    else
        text = ("Привіт! Можеш скрафтити %s x%d?"):format(what, qty)
    end
    ns.Whisper(e.name, text)
end

local function initCrafterRow(row, e)
    if not row.built then
        row.built = true
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.1)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 4, 0)
        -- ask for a craft or an enchant: only while they are online
        row.ask = ns.UI.Button(row, "Запит", 64, 18)
        row.ask:SetPoint("RIGHT", -2, 0)
        row.ask:SetMotionScriptsWhileDisabled(true)
        row.ask:SetScript("OnClick", function(self) UI.AskCraft(row.entry) end)
        row.ask:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT", 16, -8)
            if self:IsEnabled() then
                GameTooltip:AddLine("Попросити зробити цей рецепт")
                GameTooltip:AddLine("Відкриває шепіт із готовим текстом — можна підправити й надіслати Enter.", 1, 1, 1, true)
            else
                GameTooltip:AddLine("Гравець зараз не в мережі", 1, 0.4, 0.4)
            end
            GameTooltip:Show()
        end)
        row.ask:SetScript("OnLeave", GameTooltip_Hide)
        row.src = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.src:SetPoint("RIGHT", row.ask, "LEFT", -8, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", crafterClick)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT", 16, -8)
            GameTooltip:AddLine("ЛКМ — шепнути", 1, 1, 1)
            if self.entry and self.entry.src == "m" and R.CanEditManual() then
                GameTooltip:AddLine("ПКМ — прибрати рецепт", 0.6, 0.6, 0.6)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    row.entry = e
    local m = member(e.name)
    local skill = (e.skill and e.skill > 0) and (" |cff8c8c8c" .. e.skill .. (e.max and e.max > 0 and ("/" .. e.max) or "") .. "|r") or ""
    row.text:SetText(((m and m.online) and DOT_ON or DOT_OFF) .. " " .. ns.ColorName(e.name, m and m.class) .. skill)
    local src = SRC_LABEL[e.src] or ""
    if e.src == "m" and e.by and e.by ~= "" then src = src .. ", " .. ns.Short(e.by) end
    row.src:SetText(src)
    local mine = ns.SameChar(e.name, ns.Me())
    row.ask:SetShown(not mine)
    row.ask:SetEnabled(not mine and m ~= nil and m.online and true or false)
end

local function reagentButton(parent, i)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(20)
    b:SetPoint("TOPLEFT", parent.reagAnchor, "BOTTOMLEFT", 0, -4 - (i - 1) * 21)
    b:SetPoint("RIGHT", parent, "RIGHT", -10, 0)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("LEFT", 2, 0)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.have = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.have:SetPoint("RIGHT", -4, 0)
    b.have:SetWidth(120)
    b.have:SetJustifyH("RIGHT")
    b.price = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.price:SetPoint("RIGHT", b.have, "LEFT", -10, 0)
    b.price:SetWidth(110)
    b.price:SetJustifyH("RIGHT")
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
    b.name:SetPoint("RIGHT", b.price, "LEFT", -6, 0)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
        local unit, src = R.Price(self.itemID)
        if unit then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(src == "vendor" and "Ціна у вендора (Auctionator):" or "Ціна на аукціоні (Auctionator):",
                R.Money(unit), 1, 0.82, 0, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("ЛКМ — знайти на аукціоні", 0.5, 0.5, 0.5)
        GameTooltip:AddLine("ПКМ — посилання на Wowhead", 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            UI.ShowURL(R.WowheadItemURL(self.itemID), self.itemID and R.ItemName(self.itemID) or "")
            return
        end
        local name = self.itemID and R.ItemName(self.itemID)
        if not name then return end
        local ok, why = R.SearchAuction({ name })
        if not ok then ns.Print(why or "не вдалося почати пошук на аукціоні") end
    end)
    return b
end

local function setQty(q)
    q = math.max(1, math.min(999, math.floor(tonumber(q) or 1)))
    sel.qty = q
    UI.RefreshDetails()
end

local function buildRight(p)
    local r = CreateFrame("Frame", nil, p)
    r:SetPoint("TOPLEFT", LEFT_W + 12, 0)
    r:SetPoint("BOTTOMRIGHT")
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.2)
    page.right = r

    r.empty = r:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    r.empty:SetPoint("CENTER")
    r.empty:SetWidth(380)
    r.empty:SetText("Обери рецепт ліворуч, щоб побачити, хто його вміє і що потрібно для крафту.")

    local b = CreateFrame("Frame", nil, r)
    b:SetAllPoints()
    r.body = b

    -- the made thing, with its tooltip
    b.iconBtn = CreateFrame("Button", nil, b)
    b.iconBtn:SetSize(40, 40)
    b.iconBtn:SetPoint("TOPLEFT", 8, -8)
    b.icon = b.iconBtn:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.iconBtn:SetScript("OnEnter", function(self)
        local c = sel.key and R.Catalog(sel.key)
        local kind, id = (sel.key or ""):match("^([si])(%d+)$")
        local item = (c and c.item ~= 0 and c.item) or (kind == "i" and tonumber(id)) or nil
        local spell = (c and c.spell ~= 0 and c.spell) or (kind == "s" and tonumber(id)) or nil
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if item then pcall(GameTooltip.SetItemByID, GameTooltip, item)
        elseif spell then pcall(GameTooltip.SetSpellByID, GameTooltip, spell) end
        GameTooltip:Show()
    end)
    b.iconBtn:SetScript("OnLeave", GameTooltip_Hide)

    b.wowhead = ns.UI.Button(b)
    b.wowhead:SetSize(90, 22)
    b.wowhead:SetPoint("TOPRIGHT", -10, -10)
    b.wowhead:SetText("Wowhead")
    b.wowhead:SetScript("OnClick", function()
        if sel.key then UI.ShowURL(R.WowheadURL(sel.key), R.RecipeName(sel.key)) end
    end)
    b.wowhead:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Посилання на цей рецепт у базі Wowhead для Forever", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b.wowhead:SetScript("OnLeave", GameTooltip_Hide)

    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.title:SetPoint("TOPLEFT", b.iconBtn, "TOPRIGHT", 8, -2)
    b.title:SetPoint("RIGHT", b.wowhead, "LEFT", -8, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)
    b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -4)

    -- how many to make
    local ql = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ql:SetPoint("TOPLEFT", 10, -62)
    ql:SetText("Скільки зробити:")
    local minus = ns.UI.Button(b)
    minus:SetSize(22, 20)
    minus:SetPoint("LEFT", ql, "RIGHT", 8, 0)
    minus:SetText("-")
    minus:SetScript("OnClick", function() setQty(sel.qty - 1) end)
    b.qty = ns.UI.Edit(b)
    b.qty:SetAutoFocus(false)
    b.qty:SetSize(40, 20)
    b.qty:SetPoint("LEFT", minus, "RIGHT", 8, 0)
    b.qty:SetNumeric(true)
    b.qty:SetMaxLetters(3)
    b.qty:SetJustifyH("CENTER")
    b.qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() setQty(self:GetText()) end)
    b.qty:SetScript("OnEditFocusLost", function(self) setQty(self:GetText()) end)
    b.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local plus = ns.UI.Button(b)
    plus:SetSize(22, 20)
    plus:SetPoint("LEFT", b.qty, "RIGHT", 4, 0)
    plus:SetText("+")
    plus:SetScript("OnClick", function() setQty(sel.qty + 1) end)

    -- reagents
    b.reagAnchor = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.reagAnchor:SetPoint("TOPLEFT", 10, -92)
    b.reagAnchor:SetText("Потрібно для крафту:")
    b.reags = {}
    for i = 1, MAX_REAG do
        b.reags[i] = reagentButton(b, i)
        b.reags[i]:Hide()
    end
    b.reagNote = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.reagNote:SetPoint("TOPLEFT", b.reagAnchor, "BOTTOMLEFT", 4, -6)
    -- costs: reagents in all, what is still to buy, the crafted item at the auction house
    b.cost = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.cost:SetJustifyH("LEFT")
    b.cost:SetSpacing(3)

    b.ahBtn = ns.UI.Button(b)
    b.ahBtn:SetSize(290, 22)
    b.ahBtn:SetText("Шукати на аукціоні те, чого бракує")
    b.ahBtn:SetScript("OnClick", function() UI.SearchMissing() end)
    -- the tooltip shows even while the button is disabled
    if b.ahBtn.SetMotionScriptsWhileDisabled then b.ahBtn:SetMotionScriptsWhileDisabled(true) end
    b.ahBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Шукає на аукціоні все, чого не вистачає на обрану кількість")
        if R.AuctionOpen() then
            GameTooltip:AddLine("Аукціон відкритий — можна шукати", 0.25, 1, 0.25)
        else
            GameTooltip:AddLine("Працює лише при відкритому аукціоні", 1, 0.4, 0.4)
        end
        if Auctionator then
            GameTooltip:AddLine("Є Auctionator: створює в ньому список покупок з кількостями й шукає все одразу.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Без Auctionator: по одному предмету на кожен клік, через пошук гри. " ..
                "З Auctionator було б усе одразу, одним списком.", 1, 1, 1, true)
        end
        GameTooltip:AddLine("Клік по окремому інгредієнту шукає тільки його.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    -- the crafted item itself: sometimes cheaper to buy than to make
    b.itemBtn = ns.UI.Button(b)
    b.itemBtn:SetSize(170, 22)
    b.itemBtn:SetPoint("LEFT", b.ahBtn, "RIGHT", 6, 0)
    b.itemBtn:SetText("Шукати сам предмет")
    b.itemBtn:SetScript("OnClick", function() UI.SearchItem() end)
    if b.itemBtn.SetMotionScriptsWhileDisabled then b.itemBtn:SetMotionScriptsWhileDisabled(true) end
    b.itemBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Шукає на аукціоні сам готовий предмет")
        if self.cheaper then
            GameTooltip:AddLine("Купити готовий зараз дешевше, ніж реагенти для нього", 0.25, 1, 0.25, true)
        end
        if R.AuctionOpen() then
            GameTooltip:AddLine("Аукціон відкритий — можна шукати", 0.25, 1, 0.25)
        else
            GameTooltip:AddLine("Працює лише при відкритому аукціоні", 1, 0.4, 0.4)
        end
        GameTooltip:Show()
    end)
    b.itemBtn:SetScript("OnLeave", GameTooltip_Hide)

    b.ahNote = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.ahNote:SetPoint("LEFT", b.itemBtn, "RIGHT", 8, 0)
    b.ahNote:SetText("працює лише при відкритому аукціоні")
    b.ahBtn:SetScript("OnLeave", GameTooltip_Hide)

    -- which specs want the item (BiS lists)
    b.bis = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.bis:SetPoint("RIGHT", b, "RIGHT", -12, 0)
    b.bis:SetJustifyH("LEFT")
    b.bis:SetJustifyV("TOP")
    b.bis:SetSpacing(3)

    -- crafters
    b.crHeader = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    -- a plain list of rows under the header (made as needed)
    b.crRows = {}
    b.crMore = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
end

-- what one recipe needs for sel.qty crafts: list of { id, name, need, have }
local function needs(key)
    local c = R.Catalog(key)
    if not c or not c.reag or #c.reag == 0 then return nil end
    local made = math.max(1, c.made or 1)
    local crafts = math.ceil(sel.qty / made)
    local out = {}
    for i = 1, #c.reag, 2 do
        local id, n = c.reag[i], c.reag[i + 1] or 1
        out[#out + 1] = { id = id, name = R.ItemName(id), need = n * crafts, have = R.Count(id) }
    end
    return out, crafts
end

-- without Auctionator: one missing item per click
local ahQueue = { key = nil, i = 0, items = {} }

local function updateAhButton()
    if not page then return end
    local b = page.right.body
    if ahQueue.key == sel.key and ahQueue.i > 0 and ahQueue.i < #ahQueue.items then
        local nxt = ahQueue.items[ahQueue.i + 1]
        b.ahBtn:SetText(("Далі: %s (%d/%d)"):format(nxt[1], ahQueue.i + 1, #ahQueue.items))
    else
        b.ahBtn:SetText("Шукати на аукціоні те, чого бракує")
    end
end

function UI.SearchMissing()
    if not sel.key then return end
    local list = needs(sel.key)
    if not list then ns.Print("склад рецепта ще невідомий") return end
    local items = {}
    for _, r in ipairs(list) do
        if r.have < r.need and r.name then items[#items + 1] = { r.name, r.need - r.have } end
    end
    if #items == 0 then ns.Print("усього вистачає") return end
    if not R.AuctionOpen() then ns.Print("спершу відкрий аукціон") return end

    -- Auctionator: everything at once, as a shopping list
    local ok, listName = R.ShoppingList(items)
    if ok then
        ns.Print(("у Auctionator створено список покупок \"%s\" (%d предм.) — пошук іде за всім списком"):format(listName, #items))
        return
    end

    -- the game's search: the next missing item on each click
    if ahQueue.key ~= sel.key or ahQueue.i >= #ahQueue.items then
        ahQueue.key, ahQueue.i, ahQueue.items = sel.key, 0, items
    end
    ahQueue.i = ahQueue.i + 1
    local it = ahQueue.items[ahQueue.i]
    local done, why = R.SearchAuction({ it[1] })
    if not done then ns.Print(why or "не вдалося почати пошук на аукціоні") end
    updateAhButton()
end

-- the crafted item at the auction house, as many as asked for
function UI.SearchItem()
    if not sel.key then return end
    local c = R.Catalog(sel.key)
    local item = c and c.item
    if not item or item == 0 then return end
    if not R.AuctionOpen() then ns.Print("спершу відкрий аукціон") return end
    local name = R.ItemName(item) or R.RecipeName(sel.key)
    if not name then return end
    local ok, listName = R.ShoppingList({ { name, math.max(1, sel.qty or 1) } })
    if ok then
        ns.Print(("у Auctionator створено список покупок \"%s\": %s"):format(listName, name))
        return
    end
    local done, why = R.SearchAuction({ name })
    if not done then ns.Print(why or "не вдалося почати пошук на аукціоні") end
end

function UI.RefreshDetails()
    if not page then return end
    local r = page.right
    local index = R.Index()
    local entry = sel.key and (index[sel.key] or (R.Catalog(sel.key) and { key = sel.key, crafters = {} }))
    if not entry then
        sel.key = nil
        r.body:Hide()
        r.empty:Show()
        return
    end
    r.empty:Hide()
    r.body:Show()
    local b = r.body
    local c = R.Catalog(sel.key)
    if not c then R.RequestCatalog(sel.key) end

    b.icon:SetTexture(R.RecipeIcon(sel.key))
    b.title:SetText(R.RecipeName(sel.key))
    -- the crafted item's quality colour; enchants and unknown items keep the gold title
    do
        local cat = R.Catalog(sel.key)
        if cat and cat.item and cat.item > 0 then R.PaintQuality(b.title, cat.item, 1, 0.82, 0)
        else b.title:SetTextColor(1, 0.82, 0) end
    end
    local prof = c and R.PROF[c.prof]
    if not prof then
        for _, e in ipairs(entry.crafters) do prof = R.PROF[e.prof] break end
    end
    local sub = prof and prof.name or ""
    if c and (c.made or 1) > 1 then sub = sub .. (", за раз виходить %d"):format(c.made) end
    b.sub:SetText(sub)
    if not b.qty:HasFocus() then b.qty:SetText(sel.qty) end

    -- reagents
    local list, crafts = needs(sel.key)
    local shown = 0
    local total, toBuy, unknown = 0, 0, 0
    if list then
        for i, rg in ipairs(list) do
            local btn = b.reags[i]
            if btn then
                btn.itemID = rg.id
                btn.icon:SetTexture(R.ItemIcon(rg.id) or 134400)
                btn.name:SetText(rg.name or ("#" .. rg.id))
                R.PaintQuality(btn.name, rg.id)
                local enough = rg.have >= rg.need
                btn.have:SetText(("%sмаєш %d|r / треба %d"):format(enough and "|cff20ff20" or "|cffff6060", rg.have, rg.need))
                local unit, src = R.Price(rg.id)
                if unit then
                    total = total + unit * rg.need
                    toBuy = toBuy + unit * math.max(0, rg.need - rg.have)
                    btn.price:SetText((src == "vendor" and "|cff8c8c8cв.|r " or "") .. R.Money(unit * rg.need))
                else
                    unknown = unknown + 1
                    btn.price:SetText(R.HasPrices() and "|cff8c8c8cнема ціни|r" or "")
                end
                btn:Show()
                shown = i
            end
        end
        b.reagNote:SetText(crafts and crafts > 1 and ("|cff8c8c8c(%d крафтів)|r"):format(crafts) or "")
        b.reagNote:ClearAllPoints()
        b.reagNote:SetPoint("LEFT", b.reagAnchor, "RIGHT", 8, 0)
    else
        b.reagNote:SetText(R.FojjiDataAvailable() and "Склад невідомий навіть у базі FojjiCore — питаю в гільдії…"
            or "Склад невідомий — питаю в гільдії…")
        b.reagNote:ClearAllPoints()
        b.reagNote:SetPoint("TOPLEFT", b.reagAnchor, "BOTTOMLEFT", 4, -6)
    end
    for i = shown + 1, MAX_REAG do b.reags[i]:Hide() end
    local last = shown > 0 and b.reags[shown] or b.reagNote

    -- costs
    local lines = {}
    if list and shown > 0 then
        if not R.HasPrices() then
            lines[1] = "|cff8c8c8cЦіни показуються з Auctionator — його не встановлено.|r"
        else
            if total > 0 then
                lines[#lines + 1] = "|cffffd100Вартість реагентів:|r " .. R.Money(total) ..
                    (toBuy > 0 and ("     |cffffd100докупити на:|r " .. R.Money(toBuy)) or "     |cff20ff20усе є|r")
            end
            if unknown > 0 then
                lines[#lines + 1] = ("|cff8c8c8cНема ціни для %d реаг. — Auctionator ще не бачив їх на аукціоні.|r"):format(unknown)
            end
        end
    end
    -- the crafted item, even when the reagents are not known yet
    local item = c and c.item
    local each = item and item > 0 and R.Price(item)
    local cheaper = false
    if each then
        lines[#lines + 1] = "|cffffd100Готовий предмет на аукціоні:|r " .. R.Money(each) .. " за шт."
        -- reagents per crafted piece, when every reagent has a price
        local pieces = (crafts or 1) * ((c and c.made) or 1)
        if total > 0 and unknown == 0 and pieces > 0 then
            local perPiece = total / pieces
            if each < perPiece then
                cheaper = true
                lines[#lines + 1] = ("|cff20ff20Купити готовий дешевше:|r реагенти коштують %s за шт., це на %s більше")
                    :format(R.Money(perPiece), R.Money(perPiece - each))
            end
        end
    end
    b.cost:ClearAllPoints()
    b.cost:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 4, -8)
    b.cost:SetText(table.concat(lines, "\n"))
    b.cost:SetShown(#lines > 0)
    if #lines > 0 then last = b.cost end

    b.ahBtn:ClearAllPoints()
    b.ahBtn:SetPoint("TOPLEFT", last, "BOTTOMLEFT", (last == b.cost) and -4 or (shown > 0 and 0 or -4), -8)
    b.ahBtn:SetShown(list ~= nil)
    b.ahBtn:SetEnabled(R.AuctionOpen())
    local hasItem = item and item > 0
    b.itemBtn:SetShown(list ~= nil and hasItem and true or false)
    b.itemBtn:SetEnabled(R.AuctionOpen())
    b.itemBtn.cheaper = cheaper
    if b.itemBtn.SetSelected then b.itemBtn:SetSelected(cheaper) end
    b.ahNote:ClearAllPoints()
    b.ahNote:SetPoint("LEFT", b.itemBtn:IsShown() and b.itemBtn or b.ahBtn, "RIGHT", 8, 0)
    b.ahNote:SetShown(list ~= nil and not R.AuctionOpen())
    updateAhButton()

    -- crafters: online first, then by name; one line per person and profession source
    local crafters = {}
    for _, e in ipairs(entry.crafters) do crafters[#crafters + 1] = e end
    table.sort(crafters, function(x, y)
        local mx, my = member(x.name), member(y.name)
        local ox, oy = mx and mx.online or false, my and my.online or false
        if ox ~= oy then return ox end
        if x.name ~= y.name then return x.name < y.name end
        return x.src < y.src
    end)
    -- BiS: for which specs, in which slot, how high in their list
    local above = list and b.ahBtn or (b.cost:IsShown() and b.cost or b.reagNote)
    local bis = R.BisSpecsFor(sel.key)
    b.bis:ClearAllPoints()
    b.bis:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -12)
    b.bis:SetPoint("RIGHT", b, "RIGHT", -12, 0)
    if #bis > 0 then
        local parts = {}
        for _, e in ipairs(bis) do
            local sp = R.BIS_SPEC_NAME[e.spec]
            local cls = sp and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[sp.class]) or sp.class) or ""
            parts[#parts + 1] = ns.ColorName((sp and sp.name or e.spec) .. " " .. cls, sp and sp.class)
                .. (" |cff8c8c8c(%s, %s)|r"):format(R.SLOT_NAME[e.slot] or e.slot, e.rank == 1 and "BiS" or ("#" .. e.rank))
        end
        b.bis:SetText("|cffffd100BiS для:|r " .. table.concat(parts, ",  "))
        b.bis:Show()
        above = b.bis
    else
        b.bis:SetText("")
        b.bis:Hide()
    end
    b.crHeader:ClearAllPoints()
    b.crHeader:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -12)
    b.crHeader:SetText(#crafters > 0 and ("Хто вміє (%d):"):format(#crafters)
        or "|cffff6060Ніхто в гільдії ще не вміє цей рецепт|r")
    -- as many rows as fit above the bottom of the panel
    local top = b:GetTop() and b.crHeader:GetBottom() and (b.crHeader:GetBottom() - b:GetBottom()) or 300
    local fit = math.max(3, math.floor((top - 24) / 20))
    local shown = math.min(#crafters, fit)
    for i = 1, shown do
        local row = b.crRows[i]
        if not row then
            row = CreateFrame("Button", nil, b)
            row:SetHeight(20)
            row:SetPoint("TOPLEFT", b.crHeader, "BOTTOMLEFT", 0, -4 - (i - 1) * 20)
            row:SetPoint("RIGHT", b, "RIGHT", -14, 0)
            b.crRows[i] = row
        end
        initCrafterRow(row, crafters[i])
        row:Show()
    end
    for i = shown + 1, #b.crRows do b.crRows[i]:Hide() end
    if #crafters > shown then
        b.crMore:ClearAllPoints()
        b.crMore:SetPoint("TOPLEFT", b.crHeader, "BOTTOMLEFT", 4, -8 - shown * 20)
        b.crMore:SetText(("...і ще %d"):format(#crafters - shown))
        b.crMore:Show()
    else
        b.crMore:Hide()
    end
end

-- ---------------------------------------------------------------------------
-- manual add (guild master and officers)
-- ---------------------------------------------------------------------------

local dlg

-- guild members for the picker: online first, then by name
local function rosterMembers(filter)
    local out = {}
    if not (IsInGuild() and GetNumGuildMembers) then return out end
    local f = filter and filter:gsub("^%s+", ""):gsub("%s+$", "") or ""
    local lf = lower(f)
    for i = 1, GetNumGuildMembers() or 0 do
        local name, _, _, level, _, _, _, _, online, _, classFile, _, _, mobile = GetGuildRosterInfo(i)
        local c = ns.Canon(name)
        if c and (f == "" or c:find(f, 1, true) or lower(c):find(lf, 1, true)) then
            out[#out + 1] = { name = c, class = ns.Plain(classFile), level = (not ns.Secret(level)) and level or nil, online = (online and not mobile) and true or false }
        end
    end
    table.sort(out, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.name < b.name
    end)
    return out
end

local function rosterNames()
    local out = {}
    if not (IsInGuild() and GetNumGuildMembers) then return out end
    for i = 1, GetNumGuildMembers() or 0 do
        local name = GetGuildRosterInfo(i)
        local c = ns.Canon(name)
        if c then out[#out + 1] = c end
    end
    table.sort(out)
    return out
end

local function matchMember(text)
    text = text and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if text == "" then return nil end
    local lt = lower(text)
    for _, n in ipairs(rosterNames()) do
        if n == text or lower(n) == lt then return n end
    end
    for _, n in ipairs(rosterNames()) do
        if n:sub(1, #text) == text or lower(n):sub(1, #lt) == lt then return n end
    end
    return nil
end

-- recipe from a link or a name: key, prof
local function matchRecipe(text)
    text = text or ""
    local s = R.Store()
    if not s then return nil end
    local item = tonumber(text:match("item:(%d+)"))
    local spell = tonumber(text:match("enchant:(%d+)") or text:match("spell:(%d+)"))
    if spell then
        local c = s.catalog["s" .. spell]
        return "s" .. spell, c and c.prof
    end
    if item then
        for key, c in pairs(s.catalog) do
            if c.item == item then return key, c.prof end
        end
        local c = R.Catalog("i" .. item)     -- FojjiCore's list knows the recipe behind most items
        if c and c.spell and c.spell ~= 0 then return "s" .. c.spell, c.prof end
        return "i" .. item, nil
    end
    return R.FindByName(text)
end

local function updateDialog()
    local f = dlg
    local who = matchMember(f.who:GetText())
    f.whoHint:SetText(who and ("|cff20ff20" .. who .. "|r") or (f.who:GetText() ~= "" and "|cffff6060нема в гільдії|r" or ""))
    local key, prof = matchRecipe(f.recipe:GetText())
    if prof and not f.profPicked then f.prof = prof end
    f.recipeHint:SetText(key and ("|cff20ff20знайдено: " .. R.RecipeName(key) .. "|r") or
        (f.recipe:GetText() ~= "" and "|cffff6060не знайдено — встав посилання (Shift+клік по предмету)|r" or ""))
    local P = f.prof and R.PROF[f.prof]
    f.profBtn:SetText(P and ("|T%d:14:14|t %s"):format(P.icon, P.name) or "Обери професію")
    f.save:SetEnabled(who ~= nil and key ~= nil and P ~= nil)
    f.who.match, f.recipe.match = who, key
end

local function buildDialog()
    local f = ns.UI.Window("SaintJavelinToolsRecipeDialog", UIParent, 440, 300, { strata = "DIALOG" })
    f:SetTitle("Додати рецепт гравцю")
    f:SetSize(440, 300)
    f:SetPoint("CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, f:GetName())

    local c = CreateFrame("Frame", nil, f)
    if f.Inset then
        c:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 12, -10)
        c:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -12, 10)
    else
        c:SetPoint("TOPLEFT", 24, -30)
        c:SetPoint("BOTTOMRIGHT", -24, 20)
    end

    local function lbl(text, anchor, y)
        local fs = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        if anchor then fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -6, y or -10) else fs:SetPoint("TOPLEFT") end
        fs:SetText(text)
        return fs
    end
    local function box(anchor, w)
        local e = ns.UI.Edit(c)
        e:SetAutoFocus(false)
        e:SetSize(w, 22)
        e:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 6, -2)
        e:SetScript("OnEscapePressed", function() f:Hide() end)
        e:HookScript("OnTextChanged", updateDialog)
        return e
    end

    local l1 = lbl("Гравець  |cff8c8c8c(обери зі списку або почни вводити ім'я)|r")
    f.who = box(l1, 180)
    f.pick = ns.UI.Button(c)
    f.pick:SetSize(90, 22)
    f.pick:SetPoint("LEFT", f.who, "RIGHT", 6, 0)
    f.pick:SetText("Список")
    f.pick:SetScript("OnClick", function(btn) UI.MemberMenu(btn) end)
    f.whoHint = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.whoHint:SetPoint("LEFT", f.pick, "RIGHT", 8, 0)
    f.whoHint:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    f.whoHint:SetJustifyH("LEFT")
    f.whoHint:SetWordWrap(false)
    -- Enter: take the only match, or show the list of matches
    f.who:SetScript("OnEnterPressed", function(self)
        local list = rosterMembers(self:GetText())
        if #list == 1 then
            self:SetText(list[1].name)
            updateDialog()
            f.recipe:SetFocus()
        else
            UI.MemberMenu(f.pick)
        end
    end)
    f.who:SetScript("OnTabPressed", function(self)
        if self.match then self:SetText(self.match) end
        f.recipe:SetFocus()
    end)

    local l2 = lbl("Рецепт  |cff8c8c8c(назва або Shift+клік по предмету)|r", f.who)
    f.recipe = box(l2, 390)
    f.recipe:SetScript("OnTabPressed", function() f.who:SetFocus() end)
    f.recipeHint = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.recipeHint:SetPoint("TOPLEFT", f.recipe, "BOTTOMLEFT", 0, -3)
    f.recipeHint:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    f.recipeHint:SetJustifyH("LEFT")

    local l3 = lbl("Професія", f.recipe, -26)
    f.profBtn = ns.UI.Button(c)
    f.profBtn:SetSize(180, 22)
    f.profBtn:SetPoint("TOPLEFT", l3, "BOTTOMLEFT", 0, -4)
    f.profBtn:SetScript("OnClick", function(btn)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
        MenuUtil.CreateContextMenu(btn, function(_, root)
            for _, p in ipairs(R.PROFS) do
                root:CreateRadio(("|T%d:14:14|t %s"):format(p.icon, p.name), function() return f.prof == p.id end, function()
                    f.prof, f.profPicked = p.id, true
                    updateDialog()
                end)
            end
        end)
    end)

    f.save = ns.UI.Button(c)
    f.save:SetSize(120, 24)
    f.save:SetPoint("BOTTOMRIGHT", -130, 0)
    f.save:SetText("Додати")
    f.save:SetScript("OnClick", function()
        local who, key = f.who.match, f.recipe.match
        if who and key and f.prof and R.SetManual(who, f.prof, key, true) then
            ns.Print(("%s: додано рецепт %s"):format(who, R.RecipeName(key)))
            sel.key = key
            f:Hide()
            UI.Refresh()
        end
    end)
    local cancel = ns.UI.Button(c)
    cancel:SetSize(120, 24)
    cancel:SetPoint("BOTTOMRIGHT")
    cancel:SetText("Скасувати")
    cancel:SetScript("OnClick", function() f:Hide() end)
    return f
end

-- the list of guild members, filtered by what is typed in the name box
function UI.MemberMenu(anchor)
    if not dlg or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    local typed = dlg.who:GetText() or ""
    if dlg.who.match and typed == dlg.who.match then typed = "" end   -- a full name is in: show everyone
    local list = rosterMembers(typed)
    MenuUtil.CreateContextMenu(anchor, function(_, root)
        if root.SetScrollMode then root:SetScrollMode(360) end
        root:CreateTitle(#list > 0 and ("Гравців: %d"):format(#list) or "Нікого не знайдено")
        for _, m in ipairs(list) do
            local text = (m.online and DOT_ON or DOT_OFF) .. " " .. ns.ColorName(m.name, m.class)
                .. ((m.level or 0) > 0 and (" |cff8c8c8c" .. m.level .. "|r") or "")
            root:CreateButton(text, function()
                dlg.who:SetText(m.name)
                updateDialog()
                dlg.recipe:SetFocus()
            end)
        end
    end)
end

function UI.OpenAddDialog()
    if not R.CanEditManual() then
        ns.Print("додавати рецепти вручну можуть лише ГМ та офіцери")
        return
    end
    dlg = dlg or buildDialog()
    dlg.who:SetText("")
    dlg.prof, dlg.profPicked = nil, false
    dlg.recipe:SetText(sel.key and R.RecipeName(sel.key) or "")
    if sel.key then
        local c = R.Catalog(sel.key)
        dlg.prof = c and c.prof
    end
    dlg:Show()
    updateDialog()
    dlg.who:SetFocus()
end

-- Shift+click on an item while the recipe box has focus puts its link there
local function onInsertLink(link)
    if dlg and dlg:IsShown() and dlg.recipe:HasFocus() and type(link) == "string" then
        dlg.recipe:SetText(link)
        return true
    end
end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", onInsertLink) end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", onInsertLink) end

-- ---------------------------------------------------------------------------
-- page
-- ---------------------------------------------------------------------------

function UI.Refresh()
    if not page or not page:IsVisible() then return end
    local inGuild = IsInGuild()
    page.noGuild:SetShown(not inGuild)
    -- the left column holds the secure "Сканувати" buttons: it may not be shown or hidden in
    -- combat, so it is touched only when that really changes, and out of combat
    if page.left:IsShown() ~= inGuild then
        if InCombatLockdown() then
            page.waitShow = true
        else
            page.left:SetShown(inGuild)
        end
    end
    page.right:SetShown(inGuild)
    if not inGuild then return end
    page.addBtn:SetShown(R.CanEditManual())
    UI.RefreshList()
    UI.RefreshDetails()
end

ns.On("PLAYER_REGEN_ENABLED", function()
    if page and page.waitShow then
        page.waitShow = nil
        UI.Refresh()
    end
end)

local pending = false
local function queueRefresh()
    if pending then return end
    pending = true
    C_Timer.After(0.2, function()
        pending = false
        UI.Refresh()
    end)
end
ns.Listen("RECIPES_CHANGED", queueRefresh)
ns.Listen("RECIPES_ITEMS", queueRefresh)
ns.On("BAG_UPDATE_DELAYED", function() if page and page:IsVisible() then queueRefresh() end end)
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
    ns.On(e, function() if page and page:IsVisible() then queueRefresh() end end)
end

ns.RegisterPage(5, {
    build = function(p)
        page = p
        page.left = buildLeft(p)
        buildRight(p)
        page.noGuild = p:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        page.noGuild:SetPoint("CENTER")
        page.noGuild:SetText("Рецепти доступні лише в гільдії.")
    end,
    onShow = function()
        ns.RequestRoster()
        R.ImportFojji(false)
        UI.Refresh()
    end,
})
