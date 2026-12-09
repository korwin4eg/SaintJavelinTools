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

local function sendOne(text)
    local result = C_ChatInfo.SendAddonMessage(PREFIX, text, "GUILD")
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
function Comm.Send(text, key)
    if type(text) ~= "string" or #text > 250 then return false end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not IsInGuild() or inBattleground() then return false end
    if key then
        for i = #queue, 1, -1 do
            if queue[i].key == key then table.remove(queue, i) end
        end
    end
    if #queue >= MAX_QUEUE then return false end
    queue[#queue + 1] = { text = text, key = key }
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
    if prefix ~= PREFIX or channel ~= "GUILD" then return end
    if ns.Secret(text) or ns.Secret(sender) or type(text) ~= "string" or type(sender) ~= "string" then return end
    sender = ns.Canon(sender)
    if not sender or ns.SameChar(sender, ns.Me()) then return end    -- our own messages come back too
    local tag = text:match("^(%a+)%^") or text:match("^(%a+)$")
    local fn = tag and handlers[tag]
    if not fn then return end
    local ok, err = pcall(fn, sender, ns.Split(text, "^"))
    if not ok then geterrorhandler()(err) end
end)
