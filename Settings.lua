local _, ns = ...

-- Settings tab: simple on/off switches.
local OPTIONS = {
    { header = "Карта" },
    { key = "showMap", label = "Показувати гільдійців на карті світу",
      hint = "Точки кольору класу для тих, у кого стоїть Saint Javelin Tools і хто ділиться позицією.",
      onChange = function() if ns.Map then ns.Map.Refresh() end end },
    { key = "shareMap", label = "Ділитися своєю позицією з гільдією",
      hint = "Раз на ~10 секунд аддон тихо надсилає гільдії, де ти. У підземеллях і рейдах — ніколи.",
      onChange = function() if ns.Map then ns.Map.Share(true) end end },
    { header = "Події" },
    { key = "remind", label = "Нагадувати про події за годину до початку",
      hint = "Повідомлення по центру екрана зі звуком." },
    { header = "Інше" },
    { label = "Кнопка біля мінікарти",
      get = function() return not ns.db.minimap.hide end,
      set = function(v) ns.db.minimap.hide = not v if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end end },
}

local function build(p)
    local y = -6
    p.checks = {}
    for _, opt in ipairs(OPTIONS) do
        if opt.header then
            local h = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            h:SetPoint("TOPLEFT", 10, y - 6)
            h:SetText(opt.header)
            y = y - 34
        else
            local cb = ns.UI.Check(p)
            cb:SetSize(18, 18)
            cb:SetPoint("TOPLEFT", 16, y)
            if cb.Text then cb.Text:SetText("") end
            if cb.text then cb.text:SetText("") end
            local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
            label:SetText(opt.label)
            cb.opt = opt
            cb:SetScript("OnClick", function(self)
                local v = self:GetChecked() and true or false
                if self.opt.set then self.opt.set(v) else ns.db[self.opt.key] = v end
                if self.opt.onChange then self.opt.onChange(v) end
            end)
            p.checks[#p.checks + 1] = cb
            y = y - 26
            if opt.hint then
                local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                hint:SetPoint("TOPLEFT", 50, y + 2)
                hint:SetPoint("RIGHT", -20, 0)
                hint:SetJustifyH("LEFT")
                hint:SetText(opt.hint)
                y = y - 16
            end
            y = y - 6
        end
    end

    local version = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", 10, 6)
    local v = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("SaintJavelinTools", "Version"))
        or (GetAddOnMetadata and GetAddOnMetadata("SaintJavelinTools", "Version")) or "?"
    version:SetText("Saint Javelin Tools " .. v .. "  —  /sjt відкриває вікно")
end

ns.RegisterPage(5, {
    build = build,
    onShow = function(p)
        for _, cb in ipairs(p.checks) do
            local opt = cb.opt
            if opt.get then cb:SetChecked(opt.get()) else cb:SetChecked(ns.db[opt.key] ~= false) end
        end
    end,
})
