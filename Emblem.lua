local _, ns = ...

-- The addon's emblem, the same for everyone: the letters SJ in yellow on a blue disc
-- with a yellow rim, as one picture (Textures\Emblem.tga). Being a single plain
-- texture, minimap button collectors can resize and crop it like any other icon.
local E = {}
ns.Emblem = E

E.PATH = "Interface\\AddOns\\SaintJavelinTools\\Textures\\Emblem"
local FALLBACK_ICON = "Interface\\Icons\\INV_Spear_04"

-- draw the emblem into `holder` (a frame of any size)
function E.Paint(holder)
    if holder.sjtEmblem then return holder.sjtEmblem end
    local tex = holder:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(holder)
    if tex:SetTexture(E.PATH) == false then tex:SetTexture(FALLBACK_ICON) end
    holder.sjtEmblem = tex
    return tex
end
