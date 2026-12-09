local _, ns = ...

-- Guild members on the world map.
-- The game does not tell addons where guild members are, so everyone with the addon sends
-- their own position on the guild addon channel:
--   P^mapID^x^y^level^class     x, y in 1/10000 of the zone map
--   P^0                         "don't show me" (instance, sharing turned off)

local M = {}
ns.Map = M

local TEMPLATE = "SaintJavelinToolsMapPinTemplate"
local SEND_EVERY = 10          -- seconds between position checks
local HEARTBEAT = 60           -- send even when standing still
local EXPIRE = 150             -- forget a position not refreshed for this long

local positions = {}           -- [name] = { map, x, y, level, class, t }

-- ---------------------------------------------------------------------------
-- sending my position
-- ---------------------------------------------------------------------------

local last = { shown = false, map = 0, x = 0, y = 0, t = -1000 }

local function myPosition()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local inside = IsInInstance and IsInInstance()
    if inside == true then return nil end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or type(mapID) ~= "number" or ns.Secret(mapID) then return nil end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not ok2 or not pos then return nil end
    local x, y = pos:GetXY()
    if type(x) ~= "number" or ns.Secret(x) or ns.Secret(y) or (x == 0 and y == 0) then return nil end
    return mapID, math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5)
end

local function hide()
    if last.shown then
        ns.Comm.Send("P^0", "P")
        last.shown = false
    end
end

function M.Share(force)
    if not ns.db or not IsInGuild() then return end
    if not ns.db.shareMap then hide() return end
    local mapID, x, y = myPosition()
    if not mapID then hide() return end
    local moved = mapID ~= last.map or math.abs(x - last.x) + math.abs(y - last.y) > 25
    if not (force or moved or not last.shown or GetTime() - last.t >= HEARTBEAT) then return end
    local _, classFile = UnitClass("player")
    ns.Comm.Send(("P^%d^%d^%d^%d^%s"):format(mapID, x, y, UnitLevel("player") or 0, classFile or ""), "P")
    last.shown, last.map, last.x, last.y, last.t = true, mapID, x, y, GetTime()
end

-- ---------------------------------------------------------------------------
-- receiving
-- ---------------------------------------------------------------------------

local refreshPending = false
local function refreshMap()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.5, function()
        refreshPending = false
        if M.provider and WorldMapFrame and WorldMapFrame:IsShown() then M.provider:RefreshAllData() end
    end)
end

ns.Comm.On("P", function(sender, p)
    local mapID = tonumber(p[2])
    if not mapID or mapID == 0 then
        if positions[sender] then positions[sender] = nil refreshMap() end
        return
    end
    local x, y = tonumber(p[3]), tonumber(p[4])
    if not x or not y or x < 0 or x > 10000 or y < 0 or y > 10000 then return end
    positions[sender] = { map = mapID, x = x / 10000, y = y / 10000, level = tonumber(p[5]) or 0,
        class = (p[6] ~= "" and p[6]) or nil, t = GetTime() }
    refreshMap()
end)

-- people in my party/raid already have the game's own dots
local function inMyGroup(name)
    if not IsInGroup or not IsInGroup() then return false end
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

-- a position on the map being looked at (zone positions also show on their continent)
local function project(p, mapID)
    if p.map == mapID then return p.x, p.y end
    if not (C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, p.map, CreateVector2D(p.x, p.y))
    if not ok or not cont or not world then return nil end
    local ok2, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, world, mapID)
    if not ok2 or not pos then return nil end
    local x, y = pos:GetXY()
    if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return x, y end
    return nil
end

-- ---------------------------------------------------------------------------
-- map pins
-- ---------------------------------------------------------------------------

-- the map code may load after us: the base pin methods are added in attach()
SaintJavelinToolsMapPinMixin = {}
local Pin = SaintJavelinToolsMapPinMixin

function Pin:OnLoad()
    -- the base pin setup that MapCanvasPinTemplate would run
    if MapCanvasPinMixin and MapCanvasPinMixin.OnLoad then pcall(MapCanvasPinMixin.OnLoad, self) end
    if self.UseFrameLevelType then pcall(self.UseFrameLevelType, self, "PIN_FRAME_LEVEL_GROUP_MEMBER") end
    if self.SetScalingLimits then self:SetScalingLimits(1, 1.0, 1.3) end
    self:EnableMouse(true)
end

function Pin:OnAcquired(info)
    self.info = info
    self:SetPosition(info.x, info.y)
    local c = ns.ClassColor(info.class)
    if c then self.Icon:SetVertexColor(c.r, c.g, c.b) else self.Icon:SetVertexColor(1, 1, 1) end
end

function Pin:OnMouseEnter()
    local i = self.info
    if not i then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.ColorName(ns.Short(i.name), i.class))
    if i.level and i.level > 0 then GameTooltip:AddLine(("%d рівень"):format(i.level), 1, 1, 1) end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(i.map)
    if info and info.name then GameTooltip:AddLine(info.name, 0.8, 0.8, 0.8) end
    GameTooltip:Show()
end

function Pin:OnMouseLeave()
    GameTooltip:Hide()
end

local function makeProvider()
    if not (MapCanvasDataProviderMixin and CreateFromMixins) then return nil end
    local P = CreateFromMixins(MapCanvasDataProviderMixin)
    function P:RemoveAllData()
        self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
    end
    function P:RefreshAllData()
        self:RemoveAllData()
        if not ns.db or not ns.db.showMap then return end
        local mapID = self:GetMap():GetMapID()
        if not mapID then return end
        local now = GetTime()
        for name, p in pairs(positions) do
            if now - p.t > EXPIRE then
                positions[name] = nil
            elseif not inMyGroup(name) then
                local x, y = project(p, mapID)
                if x then
                    self:GetMap():AcquirePin(TEMPLATE, { name = name, x = x, y = y, class = p.class, level = p.level, map = p.map })
                end
            end
        end
    end
    function P:OnMapChanged()
        self:RefreshAllData()
    end
    return P
end

local function attach()
    if M.provider or not (WorldMapFrame and WorldMapFrame.AddDataProvider) then return end
    if not MapCanvasPinMixin then return end
    for k, v in pairs(MapCanvasPinMixin) do
        if Pin[k] == nil then Pin[k] = v end
    end
    local P = makeProvider()
    if not P then return end
    M.provider = P
    WorldMapFrame:AddDataProvider(P)
    -- while the map is open: drop people who went quiet
    WorldMapFrame:HookScript("OnShow", function() P:RefreshAllData() end)
end

function M.Refresh()
    if M.provider and WorldMapFrame and WorldMapFrame:IsShown() then M.provider:RefreshAllData() end
end

ns.On("ADDON_LOADED", function(_, name)
    if name == "Blizzard_WorldMap" then attach() end
end)

ns.On("PLAYER_ENTERING_WORLD", function()
    attach()
    -- after a loading screen: new zone, maybe an instance
    C_Timer.After(3, function() M.Share(true) end)
end)

ns.OnLoad(function()
    C_Timer.NewTicker(SEND_EVERY, function() M.Share(false) end)
    C_Timer.NewTicker(15, refreshMap)
end)
