-- TransmuteReminder: the choices behind the Look page.
--
-- Choice lists (icons, fonts, animations and so on), the presets, and which
-- icon and font a cooldown uses. The reminder (Popup.lua), the panel and the
-- settings window all read from here.

local _, ns = ...
local L = ns.L

ns.ICON_CHOICES = {
    { key = "recipe", name = L["Recipe icon (automatic)"], preview = "Interface\\AddOns\\TransmuteReminder\\media\\cd_transmute" },
    { key = "p_vial", name = L["Painted flask"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_vial" },
    { key = "p_cloth", name = L["Painted cloth"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_cloth" },
    { key = "p_salt", name = L["Painted salt shaker"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_salt" },
    { key = "p_book", name = L["Painted book"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_book" },
    { key = "p_hourglass", name = L["Painted hourglass"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_hourglass" },
    { key = "ready", name = L["Flask with sparkle"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\ready" },
    { key = "logo", name = L["TransmuteReminder icon"], texture = "Interface\\AddOns\\TransmuteReminder\\media\\icon" },
    { key = "alchemy", name = L["Alchemy"], texture = "Interface\\Icons\\Trade_Alchemy" },
    { key = "potion", name = L["Potion"], texture = "Interface\\Icons\\INV_Potion_54" },
    { key = "gem", name = L["Diamond"], texture = "Interface\\Icons\\INV_Misc_Gem_Diamond_01" },
    { key = "ingot", name = L["Ingot"], texture = "Interface\\Icons\\INV_Ingot_Thorium" },
    { key = "bell", name = L["Bell"], texture = "Interface\\Icons\\INV_Misc_Bell_01" },
}
ns.FONT_CHOICES = {
    { key = "default", name = L["Default"] },
    { key = "arial", name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { key = "morpheus", name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { key = "skurri", name = "Skurri", path = "Fonts\\SKURRI.TTF" },
}
ns.DISPLAY_CHOICES = {
    { key = "both", name = L["Text and icon"] },
    { key = "text", name = L["Text only"] },
    { key = "icon", name = L["Icon only"] },
}
ns.ANIM_CHOICES = {
    { key = "pulse", name = L["Pulse"] },
    { key = "glow", name = L["Glow"] },
    { key = "shine", name = L["Shine sweep"] },
    { key = "bounce", name = L["Bounce"] },
    { key = "none", name = L["None"] },
}
ns.OUTLINE_CHOICES = {
    { key = "none", name = L["None"], flags = "" },
    { key = "outline", name = L["Thin"], flags = "OUTLINE" },
    { key = "thick", name = L["Thick"], flags = "THICKOUTLINE" },
}
ns.FRAME_CHOICES = {
    { key = "classic", name = L["Classic tooltip"] },
    { key = "flat", name = L["Flat (like this window)"] },
}
ns.ICON_POS_CHOICES = {
    { key = "left", name = L["Left of the text"] },
    { key = "right", name = L["Right of the text"] },
    { key = "top", name = L["Above the text"] },
}
ns.LAYOUT_CHOICES = {
    { key = "stacked", name = L["Stacked: details below"] },
    { key = "compact", name = L["Compact: details on hover"] },
}
ns.GROW_CHOICES = {
    { key = "down", name = L["Down"] },
    { key = "up", name = L["Up"] },
}
ns.ANIM_STOP_CHOICES = {
    { key = 0, name = L["Never"] },
    { key = 10, name = L["After 10 seconds"] },
    { key = 30, name = L["After 30 seconds"] },
    { key = 60, name = L["After 1 minute"] },
    { key = 300, name = L["After 5 minutes"] },
}

-- One-click looks. Each sets every listed setting; tweaks still work after.
ns.PRESETS = {
    { key = "arcane", name = L["Arcane"], values = {
        frame = "flat", bgColor = { 0.067, 0.055, 0.094 }, bgAlpha = 0.92, border = true,
        borderColor = { 0.55, 0.38, 0.85 }, textColor = { 1, 0.80, 0.30 }, textOutline = "outline",
        textShadow = true, iconZoom = true, animation = "shine", display = "both", idleAlpha = 1 } },
    { key = "classic", name = L["Classic Gold"], values = {
        frame = "classic", bgColor = { 0, 0, 0 }, bgAlpha = 0.85, border = true,
        borderColor = { 1, 1, 1 }, textColor = { 1, 0.82, 0 }, textOutline = "outline",
        textShadow = false, iconZoom = false, animation = "pulse", display = "both", idleAlpha = 1 } },
    { key = "minimal", name = L["Minimal"], values = {
        frame = "flat", bgAlpha = 0, border = false, display = "icon", iconSize = 40,
        iconZoom = true, animation = "glow", idleAlpha = 1 } },
    { key = "glass", name = L["Glass"], values = {
        frame = "flat", bgColor = { 0, 0, 0 }, bgAlpha = 0.45, border = true,
        borderColor = { 0.6, 0.6, 0.7 }, textColor = { 0.95, 0.95, 1 }, textOutline = "none",
        textShadow = true, iconZoom = true, animation = "none", display = "both", idleAlpha = 0.6 } },
}

function ns.ApplyPreset(key)
    for _, p in ipairs(ns.PRESETS) do
        if p.key == key then
            for k, v in pairs(p.values) do
                if type(v) == "table" then
                    local copy = {}
                    for i, x in ipairs(v) do copy[i] = x end
                    v = copy
                end
                ns.s[k] = v
            end
            return true
        end
    end
    return false
end

local FALLBACK_ICON = "Interface\\Icons\\Trade_Alchemy"
local LOGO_ICON = "Interface\\AddOns\\TransmuteReminder\\media\\icon"
local MAX_LISTED = 3   -- names shown on a line before "and N more"
ns.MAX_LISTED = MAX_LISTED

-- "A, B, C and 2 more" for long lists.
function ns.short_list(list, max)
    if #list <= max then return table.concat(list, ", ") end
    local shown = {}
    for i = 1, max do shown[i] = list[i] end
    return L["%s and %d more"]:format(table.concat(shown, ", "), #list - max)
end


function ns.find_choice(list, key)
    for _, c in ipairs(list) do
        if c.key == key then return c end
    end
    return list[1]
end

function ns.font_path()
    local c = ns.find_choice(ns.FONT_CHOICES, ns.s.font)
    return c.path or STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

local ART = "Interface\\AddOns\\TransmuteReminder\\media\\cd_"
-- Our leaning vial, drawn on a clear background so it sits cleanly on any
-- frame color. The automatic icon uses it for every transmute.
ns.TRANSMUTE_ICON = ART .. "transmute"

-- True for the game's square icons, which have a border worth cropping.
function ns.IsGameIcon(texture)
    return type(texture) == "number" or (type(texture) == "string" and texture:find("^Interface\\Icons\\") ~= nil)
end

-- The game's icon for what a cooldown makes (an Arcanite Bar, say): from the
-- recipe a click crafts, else the one last used, on any character.
function ns.ResultIcon(key)
    local chars = ns.acct and ns.acct.chars or {}
    local order = { chars[ns.mykey] }
    for ckey, c in pairs(chars) do
        if ckey ~= ns.mykey then order[#order + 1] = c end
    end
    for _, c in ipairs(order) do
        local e = type(c.cooldowns) == "table" and c.cooldowns[key]
        local id = (type(c.picks) == "table" and c.picks[key]) or (e and e.recipeID)
        local rec = id and type(c.recipes) == "table" and c.recipes[id]
        if rec and rec.outIcon then return rec.outIcon end
    end
    return nil
end

-- The icon picked for one cooldown on the Timers page, or nil to follow the
-- Look page setting.
function ns.CustomIcon(item)
    local pickKey = item and ns.s.cdIcons and ns.s.cdIcons[item.key]
    if not pickKey then return nil end
    if pickKey == "result" then return ns.ResultIcon(item.key) end
    for _, c in ipairs(ns.ICON_CHOICES) do
        if c.key == pickKey then return c.texture end
    end
    return nil
end

-- Automatic icon for a cooldown: the one picked for it, else the vial for
-- transmutes and the game's own recipe icon for everything else. Lists
-- (Timers page, countdown panel) use it too.
function ns.ListIcon(item)
    local custom = ns.CustomIcon(item)
    if custom then return custom end
    if item and item.transmute then return ns.TRANSMUTE_ICON end
    return (item and item.icon) or LOGO_ICON
end

function ns.icon_texture(item, craft)
    local custom = ns.CustomIcon(item)
    if custom then return custom end
    local choice = ns.find_choice(ns.ICON_CHOICES, ns.s.icon)
    if choice.key == "recipe" then
        if item and item.transmute then return ns.TRANSMUTE_ICON end
        return (craft and craft.icon) or (item and item.icon) or FALLBACK_ICON
    end
    return choice.texture
end

