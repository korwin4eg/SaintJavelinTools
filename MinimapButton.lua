local _, ns = ...

local button

local function updatePosition()
    local angle = math.rad(ns.db.minimap.angle or 200)
    local radius = (Minimap:GetWidth() / 2) + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function onDragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    ns.db.minimap.angle = math.deg(math.atan2(py - my, px - mx)) % 360
    updatePosition()
end

function ns.UpdateMinimapButton()
    if not button then return end
    button:SetShown(not ns.db.minimap.hide)
    updatePosition()
end

ns.OnLoad(function()
    if not Minimap then return end
    button = CreateFrame("Button", "SaintJavelinToolsMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    -- one plain texture named "icon", as button collectors (EllesmereUI, MinimapButtonBag...) expect
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 6, -5)
    if icon:SetTexture(ns.Emblem.PATH) == false then icon:SetTexture(ns.ICON) end
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouse)
        if IsControlKeyDown() and ns.RaidCheck then ns.RaidCheck.Toggle()
        elseif mouse == "RightButton" then ns.Show(3) else ns.Toggle() end
    end)
    button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDragUpdate) end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(ns.TITLE)
        GameTooltip:AddLine("ЛКМ — вікно гільдії", 1, 1, 1)
        GameTooltip:AddLine("ПКМ — гільд-чат", 1, 1, 1)
        GameTooltip:AddLine("Ctrl+клік — рейд-чек (фласки, еліксири, їжа)", 1, 1, 1)
        GameTooltip:AddLine("Перетягни, щоб пересунути", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)

    ns.UpdateMinimapButton()
end)
