-- TransmuteReminder: the reminder window, its tooltip, the minimap button, and the
-- AddOn Compartment entry.
--
-- Core.lua calls ns.Popup_Set(state) whenever the reminder should change; this
-- file only draws. The choice lists below are used by the settings window (Settings.lua).

local ADDON_NAME, ns = ...
local L = ns.L

ns.ICON_CHOICES = {
    { key = "recipe", name = "Recipe icon (automatic)", preview = "Interface\\AddOns\\TransmuteReminder\\media\\cd_transmute" },
    { key = "p_vial", name = "Painted flask", texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_vial" },
    { key = "p_cloth", name = "Painted cloth", texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_cloth" },
    { key = "p_salt", name = "Painted salt shaker", texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_salt" },
    { key = "p_book", name = "Painted book", texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_book" },
    { key = "p_hourglass", name = "Painted hourglass", texture = "Interface\\AddOns\\TransmuteReminder\\media\\cd_hourglass" },
    { key = "ready", name = "Flask with sparkle", texture = "Interface\\AddOns\\TransmuteReminder\\media\\ready" },
    { key = "logo", name = "TransmuteReminder icon", texture = "Interface\\AddOns\\TransmuteReminder\\media\\icon" },
    { key = "alchemy", name = "Alchemy", texture = "Interface\\Icons\\Trade_Alchemy" },
    { key = "potion", name = "Potion", texture = "Interface\\Icons\\INV_Potion_54" },
    { key = "gem", name = "Diamond", texture = "Interface\\Icons\\INV_Misc_Gem_Diamond_01" },
    { key = "ingot", name = "Ingot", texture = "Interface\\Icons\\INV_Ingot_Thorium" },
    { key = "bell", name = "Bell", texture = "Interface\\Icons\\INV_Misc_Bell_01" },
}
ns.FONT_CHOICES = {
    { key = "default", name = "Default" },
    { key = "arial", name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { key = "morpheus", name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { key = "skurri", name = "Skurri", path = "Fonts\\SKURRI.TTF" },
}
ns.DISPLAY_CHOICES = {
    { key = "both", name = "Text and icon" },
    { key = "text", name = "Text only" },
    { key = "icon", name = "Icon only" },
}
ns.ANIM_CHOICES = {
    { key = "pulse", name = "Pulse" },
    { key = "glow", name = "Glow" },
    { key = "shine", name = "Shine sweep" },
    { key = "bounce", name = "Bounce" },
    { key = "none", name = "None" },
}
ns.OUTLINE_CHOICES = {
    { key = "none", name = "None", flags = "" },
    { key = "outline", name = "Thin", flags = "OUTLINE" },
    { key = "thick", name = "Thick", flags = "THICKOUTLINE" },
}
ns.FRAME_CHOICES = {
    { key = "classic", name = "Classic tooltip" },
    { key = "flat", name = "Flat (like this window)" },
}
ns.ICON_POS_CHOICES = {
    { key = "left", name = "Left of the text" },
    { key = "right", name = "Right of the text" },
    { key = "top", name = "Above the text" },
}
ns.LAYOUT_CHOICES = {
    { key = "stacked", name = "Stacked: details below" },
    { key = "compact", name = "Compact: details on hover" },
}
ns.GROW_CHOICES = {
    { key = "down", name = "Down" },
    { key = "up", name = "Up" },
}
ns.ANIM_STOP_CHOICES = {
    { key = 0, name = "Never" },
    { key = 10, name = "After 10 seconds" },
    { key = 30, name = "After 30 seconds" },
    { key = 60, name = "After 1 minute" },
    { key = 300, name = "After 5 minutes" },
}

-- One-click looks. Each sets every listed setting; tweaks still work after.
ns.PRESETS = {
    { key = "arcane", name = "Arcane", values = {
        frame = "flat", bgColor = { 0.067, 0.055, 0.094 }, bgAlpha = 0.92, border = true,
        borderColor = { 0.55, 0.38, 0.85 }, textColor = { 1, 0.80, 0.30 }, textOutline = "outline",
        textShadow = true, iconZoom = true, animation = "shine", display = "both", idleAlpha = 1 } },
    { key = "classic", name = "Classic Gold", values = {
        frame = "classic", bgColor = { 0, 0, 0 }, bgAlpha = 0.85, border = true,
        borderColor = { 1, 1, 1 }, textColor = { 1, 0.82, 0 }, textOutline = "outline",
        textShadow = false, iconZoom = false, animation = "pulse", display = "both", idleAlpha = 1 } },
    { key = "minimal", name = "Minimal", values = {
        frame = "flat", bgAlpha = 0, border = false, display = "icon", iconSize = 40,
        iconZoom = true, animation = "glow", idleAlpha = 1 } },
    { key = "glass", name = "Glass", values = {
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
local FLAT = "Interface\\Buttons\\WHITE8x8"
local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local FADE = MEDIA .. "fade"
local PAD, GAP = 12, 8
local SNAP = 8          -- grid size for snapping, in pixels
local IDLE_DELAY = 5    -- seconds without the mouse before the reminder dims
local SUB_WIDTH = 300
local MAX_LISTED = 3   -- names shown on a line before "and N more"

-- "A, B, C and 2 more" for long lists.
function ns.short_list(list, max)
    if #list <= max then return table.concat(list, ", ") end
    local shown = {}
    for i = 1, max do shown[i] = list[i] end
    return L["%s and %d more"]:format(table.concat(shown, ", "), #list - max)
end

local f

local function find_choice(list, key)
    for _, c in ipairs(list) do
        if c.key == key then return c end
    end
    return list[1]
end

local function font_path()
    local c = find_choice(ns.FONT_CHOICES, ns.s.font)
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

local function icon_texture(item, craft)
    local custom = ns.CustomIcon(item)
    if custom then return custom end
    local choice = find_choice(ns.ICON_CHOICES, ns.s.icon)
    if choice.key == "recipe" then
        if item and item.transmute then return ns.TRANSMUTE_ICON end
        return (craft and craft.icon) or (item and item.icon) or FALLBACK_ICON
    end
    return choice.texture
end

---------------------------------------------------------------------------
-- Position and size
---------------------------------------------------------------------------

-- Pins the edge the reminder grows from: the top-left corner when it grows
-- down, the bottom-left corner when it grows up. Then the saved spot stays put
-- however tall the reminder gets.
local function pin(snap)
    local l, t, b = f:GetLeft(), f:GetTop(), f:GetBottom()
    if not (l and t and b) then return end
    local up = ns.s.grow == "up"
    local y = up and b or t
    if snap then
        l = math.floor(l / SNAP + 0.5) * SNAP
        y = math.floor(y / SNAP + 0.5) * SNAP
    end
    f:ClearAllPoints()
    f:SetPoint(up and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", l, y)
end

local function save_position(snap)
    pin(snap)
    local point, _, relPoint, x, y = f:GetPoint()
    ns.s.point = { point, relPoint, x, y }
end

local function default_position()
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
end

function ns.Popup_ResetPosition()
    if f then default_position() end
end

-- Centers the reminder left to right, keeping its height on screen.
function ns.Popup_Center()
    if not f then return end
    local t = f:GetTop()
    local w = f:GetWidth() or 0
    local screenW = UIParent:GetWidth() * UIParent:GetEffectiveScale() / f:GetEffectiveScale()
    if not t then return end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (screenW - w) / 2, t)
    save_position()
end

-- Re-pins after the grow direction changes.
function ns.Popup_Repin()
    if f and f:GetLeft() then save_position() end
end

-- Changes the size of the reminder while keeping it centered where it was.
function ns.Popup_ApplyScale()
    if not f then return end
    local scale = ns.get_scale()
    local cx, cy = f:GetCenter()
    local old = f:GetEffectiveScale()
    f:SetScale(scale)
    if cx and cy then
        local new = f:GetEffectiveScale()
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * old / new, cy * old / new)
        save_position()
    end
end

-- What a plain left-click on the reminder does for this cooldown: "open" the
-- recipe, or "dismiss" when there is nothing to open (an item cooldown such as
-- the Salt Shaker, Dedicated Study, an alt's cooldown, or opening turned off).
-- The click handler and the tooltip both ask here, so they always agree.
function ns.LeftAction(primary)
    if not ns.s.clickOpens or not primary or primary.fake or primary.char then return "dismiss" end
    if primary.itemID or primary.spellID then return "dismiss" end
    if ns.GetPick(primary.key) or primary.recipeID then return "open" end
    return "dismiss"
end

---------------------------------------------------------------------------
-- Tooltip (shared with the minimap button and the AddOn Compartment)
---------------------------------------------------------------------------

function ns.FillTooltip(tt, mode)
    tt:AddLine("TransmuteReminder", 1, 0.82, 0)
    if mode == "popup" and ns.s.layout == "compact" and f and f.details and f.details ~= "" then
        for line in f.details:gmatch("[^\n]+") do tt:AddLine(line, 1, 1, 1, true) end
        tt:AddLine(" ")
    end
    for _, line in ipairs(ns.StatusLines()) do
        tt:AddLine(line, 1, 1, 1, true)
    end
    tt:AddLine(" ")
    -- What each click does: only what a click would really do right now.
    local s = ns.s
    if mode == "popup" then
        if ns.previewUntil then
            tt:AddLine(L["Click: close the preview"], 0.6, 0.8, 1)
            return
        end
        local primary = ns.lastState and ns.lastState.own[1]
        if ns.LeftAction(primary) == "open" then
            tt:AddLine(L["Left-click: open the recipe"], 0.6, 0.8, 1)
        else
            tt:AddLine(L["Left-click: dismiss"], 0.6, 0.8, 1)
        end
        if ns.CraftInfo(primary) then
            tt:AddLine(L["Shift-left-click: craft"], 0.6, 0.8, 1)
        end
        -- The buttons that fade in on hover already say snooze and dismiss.
        if not s.hoverButtons then
            if s.snoozeMinutes > 0 then
                tt:AddLine(L["Right-click: snooze %d minutes"]:format(s.snoozeMinutes), 0.6, 0.8, 1)
                tt:AddLine(L["Middle-click: dismiss"], 0.6, 0.8, 1)
            else
                tt:AddLine(L["Right-click: dismiss"], 0.6, 0.8, 1)
            end
        end
        tt:AddLine(L["Shift-right-click: choose a recipe, dismiss, more"], 0.6, 0.8, 1)
    elseif mode == "minimap" then
        tt:AddLine(L["Left-click: options"], 0.6, 0.8, 1)
        tt:AddLine(L["Right-click: timers"], 0.6, 0.8, 1)
    else
        tt:AddLine(L["Left-click: options"], 0.6, 0.8, 1)
        tt:AddLine(L["Right-click: timers"], 0.6, 0.8, 1)
    end
end

---------------------------------------------------------------------------
-- The reminder window
---------------------------------------------------------------------------

local function stop_animations()
    f.pulse:Stop()
    f.glowAnim:Stop()
    f.shineAnim:Stop()
    f.bounce:Stop()
    f.glow:Hide()
    f.shine:Hide()
    f.glow:SetAlpha(1)
end

local function play_animation(mode)
    local speed = math.max(0.25, tonumber(ns.s.animSpeed) or 1)
    if mode == "pulse" then
        f.pulseAlpha:SetDuration(0.9 / speed)
        f.pulse:Play()
    elseif mode == "glow" then
        f.glowAlpha:SetDuration(1.1 / speed)
        f.glow:Show()
        f.glowAnim:Play()
    elseif mode == "shine" then
        local w = f:GetWidth() or 200
        f.shineMove:SetOffset(w + 80, 0)
        f.shineMove:SetDuration(0.9 / speed)
        f.shineMove:SetStartDelay(1.6 / speed)
        f.shine:Show()
        f.shineAnim:Play()
    elseif mode == "bounce" then
        f.bounceMove:SetDuration(0.45 / speed)
        f.bounce:Play()
    end
end

-- Full opacity, or quieter when only alts are ready (altDim).
local function base_alpha()
    return f.altOnly and 0.6 or 1
end

local function rest_alpha()
    return f.dimmed and math.min(ns.s.idleAlpha, base_alpha()) or base_alpha()
end

local function is_idle()
    return f.dimmed or f.animDone
end

-- Starts the chosen animation; it ends after the chosen time, and pauses while dimmed.
local function set_animation(mode)
    local key = mode .. "|" .. tostring(ns.s.animSpeed) .. "|" .. tostring(ns.s.animStop)
    if f.animMode == key then return end
    f.animMode = key
    f.animDone = false
    f.animToken = (f.animToken or 0) + 1
    stop_animations()
    f:SetAlpha(rest_alpha())
    if mode == "none" then return end
    if not is_idle() then play_animation(mode) end
    local stop = tonumber(ns.s.animStop) or 0
    if stop > 0 and not ns.previewUntil then
        local token = f.animToken
        C_Timer.After(stop, function()
            if f.animToken ~= token then return end
            f.animDone = true
            stop_animations()
            f:SetAlpha(rest_alpha())
        end)
    end
end

-- Dims the reminder after IDLE_DELAY seconds without the mouse over it.
local function schedule_dim()
    f.idleToken = (f.idleToken or 0) + 1
    local alpha = tonumber(ns.s.idleAlpha) or 1
    if alpha >= 1 or ns.previewUntil then return end
    local token = f.idleToken
    C_Timer.After(IDLE_DELAY, function()
        if f.idleToken ~= token or f.hovered or not f:IsShown() or ns.previewUntil then return end
        f.dimmed = true
        stop_animations()
        f:SetAlpha(math.min(alpha, base_alpha()))
    end)
end

local function wake()
    f.idleToken = (f.idleToken or 0) + 1
    if f.dimmed then
        f.dimmed = false
        f:SetAlpha(base_alpha())
        if not f.animDone and not f.altOnly and ns.s.animation ~= "none" then play_animation(ns.s.animation) end
    end
end

-- While the settings window (strata DIALOG) is open the reminder sits above it, so Test and
-- the position buttons show it on top; back to HIGH when settings close.
function ns.Popup_OverSettings(on)
    if f then f:SetFrameStrata(on and "FULLSCREEN_DIALOG" or "HIGH") end
end

function ns.Popup_Create()
    local s = ns.s

    f = CreateFrame("Button", "TransmuteReminderFrame", UIParent, "BackdropTemplate")
    f:SetFrameStrata(ns.Settings_IsShown and ns.Settings_IsShown() and "FULLSCREEN_DIALOG" or "HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    f:SetScale(ns.get_scale())

    local p = s.point
    f:ClearAllPoints()
    if p then
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        default_position()
    end

    -- Animation and idle state (fields set up front; see the timers below).
    f.animToken, f.idleToken = 0, 0
    f.dimmed, f.animDone, f.hovered, f.altOnly = false, false, false, false
    f.details = ""

    f.icon = f:CreateTexture(nil, "ARTWORK")

    -- Flat style: a soft fade from the left in the border color.
    f.accent = f:CreateTexture(nil, "BORDER")
    f.accent:SetTexture(FADE)
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("BOTTOMLEFT", 1, 1)
    f.accent:Hide()

    f.main = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.main:SetJustifyH("LEFT")
    f.main:SetWordWrap(false)

    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.sub:SetJustifyH("LEFT")
    f.sub:SetWidth(SUB_WIDTH)

    -- Glow: a gold outline just outside the frame that fades in and out,
    -- so it never covers the text.
    f.glow = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.glow:SetPoint("TOPLEFT", -5, 5)
    f.glow:SetPoint("BOTTOMRIGHT", 5, -5)
    f.glow:SetFrameLevel(math.max(0, (f:GetFrameLevel() or 1) - 1))
    f.glow:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
    f.glow:SetBackdropBorderColor(1, 0.82, 0.1, 1)
    f.glow:Hide()

    f.pulse = f:CreateAnimationGroup()
    f.pulse:SetLooping("BOUNCE")
    f.pulseAlpha = f.pulse:CreateAnimation("Alpha")
    f.pulseAlpha:SetFromAlpha(1)
    f.pulseAlpha:SetToAlpha(0.45)
    f.pulseAlpha:SetDuration(0.9)

    f.glowAnim = f.glow:CreateAnimationGroup()
    f.glowAnim:SetLooping("BOUNCE")
    f.glowAlpha = f.glowAnim:CreateAnimation("Alpha")
    f.glowAlpha:SetFromAlpha(0.1)
    f.glowAlpha:SetToAlpha(1)
    f.glowAlpha:SetDuration(1.1)

    -- Shine: a soft light band that sweeps across, clipped to the box.
    f.clip = CreateFrame("Frame", nil, f)
    f.clip:SetAllPoints()
    f.clip:SetClipsChildren(true)
    f.shine = CreateFrame("Frame", nil, f.clip)
    f.shine:SetSize(80, 200)
    f.shine:SetPoint("RIGHT", f.clip, "LEFT", 0, 0)
    local band = { { 1, 0 }, { 0, 1 } }   -- left half rises, right half falls
    for i, tc in ipairs(band) do
        local t = f.shine:CreateTexture(nil, "OVERLAY")
        t:SetTexture(FADE)
        t:SetTexCoord(tc[1], tc[2], 0, 1)
        t:SetBlendMode("ADD")
        t:SetVertexColor(1, 1, 1, 0.35)
        t:SetSize(40, 200)
        t:SetPoint(i == 1 and "LEFT" or "RIGHT")
    end
    f.shine:Hide()
    f.shineAnim = f.shine:CreateAnimationGroup()
    f.shineAnim:SetLooping("REPEAT")
    f.shineMove = f.shineAnim:CreateAnimation("Translation")
    f.shineMove:SetOffset(300, 0)
    f.shineMove:SetDuration(0.9)
    f.shineMove:SetSmoothing("IN_OUT")

    -- Bounce: a small hop up and back.
    f.bounce = f:CreateAnimationGroup()
    f.bounce:SetLooping("BOUNCE")
    f.bounceMove = f.bounce:CreateAnimation("Translation")
    f.bounceMove:SetOffset(0, 6)
    f.bounceMove:SetDuration(0.45)
    f.bounceMove:SetSmoothing("OUT")

    f:SetScript("OnDragStart", function(self)
        if not ns.s.locked then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        save_position(ns.s.snap)
    end)
    f:SetScript("OnClick", function(self, button)
        if ns.previewUntil then
            -- A preview from the options or /tmr test: just close it.
            ns.previewUntil = nil
            ns.Update()
            return
        end
        if button == "RightButton" then
            if IsShiftKeyDown() then ns.OpenMenu(self) else ns.Snooze() end
        elseif button == "MiddleButton" or IsControlKeyDown() then
            ns.Dismiss()
        else
            local state = ns.lastState
            local primary = state and state.own[1]
            -- Shift-left-click crafts; a plain left-click opens the profession
            -- window with the recipe selected and leaves the reminder up.
            if IsShiftKeyDown() and ns.Craft(primary) then return end
            if ns.LeftAction(primary) == "open" and (ns.OpenPick(primary) or ns.OpenProfession()) then return end
            ns.Dismiss()
        end
    end)
    -- Hover buttons: a small snooze and a close button that fade in above the
    -- top right corner while the mouse is over the reminder ("Buttons on hover").
    f.tools = CreateFrame("Frame", nil, f)
    f.tools:SetSize(36, 18)
    f.tools:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, -1)
    f.tools:SetAlpha(0)
    f.tools:Hide()
    f.toolsFade = f.tools:CreateAnimationGroup()
    local fadeIn = f.toolsFade:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    fadeIn:SetDuration(0.25)
    fadeIn:SetSmoothing("OUT")
    f.toolsFade:SetScript("OnFinished", function() f.tools:SetAlpha(1) end)

    local function over()
        return f:IsMouseOver() or (f.tools:IsShown() and f.tools:IsMouseOver())
    end
    local function hover_on()
        if not f.hovered then
            f.hovered = true
            wake()
            if ns.s.hoverButtons and not f.tools:IsShown() then
                f.tools:SetAlpha(0)
                f.tools:Show()
                f.toolsFade:Play()
            end
        end
    end
    local function hover_off()
        -- Moving between the reminder and its buttons is still hovering.
        if over() then return end
        f.hovered = false
        f.toolsFade:Stop()
        f.tools:Hide()
        schedule_dim()
    end
    local function tool(texture, size, x, tip, onclick)
        local b = CreateFrame("Button", nil, f.tools)
        b:SetSize(16, 16)
        b:SetPoint("RIGHT", x, 0)
        local bg = b:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.55)
        local g = b:CreateTexture(nil, "ARTWORK")
        g:SetTexture(texture)
        g:SetSize(size, size)
        g:SetPoint("CENTER")
        g:SetVertexColor(1, 1, 1, 0.7)
        b:SetScript("OnEnter", function(self)
            hover_on()
            g:SetVertexColor(1, 0.82, 0.3, 1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tip(), 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function()
            g:SetVertexColor(1, 1, 1, 0.7)
            GameTooltip:Hide()
            hover_off()
        end)
        b:SetScript("OnClick", function()
            GameTooltip:Hide()
            if ns.previewUntil then
                ns.previewUntil = nil
                ns.Update()
            else
                onclick()
            end
        end)
        return b
    end
    f.closeBtn = tool(MEDIA .. "close", 10, 0, function() return L["Dismiss"] end, function() ns.Dismiss() end)
    f.snoozeBtn = tool(MEDIA .. "cd_hourglass", 14, -18, function()
        local m = ns.s.snoozeMinutes
        return m > 0 and L["Snooze %d minutes"]:format(m) or L["Dismiss"]
    end, function() ns.Snooze() end)

    f:SetScript("OnEnter", function(self)
        hover_on()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        ns.FillTooltip(GameTooltip, "popup")
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function()
        GameTooltip:Hide()
        hover_off()
    end)
    f:SetScript("OnHide", function(self)
        self.animMode = nil
        self.sig = nil
        self.dimmed = false
        self.animToken = (self.animToken or 0) + 1
        self.idleToken = (self.idleToken or 0) + 1
        self.hovered = false
        self.tools:Hide()
        stop_animations()
        self:SetAlpha(1)
    end)

    f:Hide()
end

-- state is nil to hide, or { own = {...}, alts = {...}, preview = bool }.
function ns.Popup_Set(state)
    if not f then return end
    if not state then
        f:Hide()
        return
    end
    local s = ns.s

    local primary = state.own[1] or state.alts[1]
    local named = primary and not primary.transmute
    local mainText = ns.title_for(primary)
    local craft = state.own[1] and ns.CraftInfo(state.own[1]) or nil

    -- Lines under the main text: what a click crafts, the other ready
    -- cooldowns, then alts. Each line is escaped on its own so the craft line
    -- can keep its color.
    local parts = {}
    if craft then
        local name = ns.escape_pipes(craft.name)
        if craft.missing then
            parts[#parts + 1] = "|cffff6666" .. L["Missing: %s"]:format(ns.escape_pipes(ns.missing_text(craft.missing))) .. "|r"
        elseif craft.awaiting then
            local fmt = craft.transmute and L["Shift-click again to transmute: %s"] or L["Shift-click again to craft: %s"]
            parts[#parts + 1] = "|cff66ff66" .. fmt:format(name) .. "|r"
        else
            local fmt = craft.transmute and L["Shift-click to transmute: %s"] or L["Shift-click to craft: %s"]
            parts[#parts + 1] = "|cff66ff66" .. fmt:format(name) .. "|r"
        end
    end
    local names = {}
    for _, it in ipairs(state.own) do
        if not it.fake and not ((named or craft) and it == primary) then
            names[#names + 1] = ns.short_label(it)
        end
    end
    if #names > 0 then
        local also = (named or craft) and state.own[1] == primary
        parts[#parts + 1] = ns.escape_pipes((also and L["Also ready: %s"] or L["Ready: %s"]):format(ns.short_list(names, MAX_LISTED)))
    end
    if #state.alts > 0 then
        local order, byChar = {}, {}
        for _, it in ipairs(state.alts) do
            if not byChar[it.char] then
                byChar[it.char] = {}
                order[#order + 1] = it.char
            end
            table.insert(byChar[it.char], ns.short_label(it))
        end
        -- One alt with one cooldown names it; otherwise a count per alt, so the
        -- box stays small. The tooltip lists every cooldown.
        local chunks = {}
        for _, c in ipairs(order) do
            local list = byChar[c]
            if #order == 1 and #list == 1 then
                chunks[#chunks + 1] = c .. " (" .. list[1] .. ")"
            else
                chunks[#chunks + 1] = c .. " (" .. #list .. ")"
            end
        end
        parts[#parts + 1] = ns.escape_pipes(L["Alts: %s"]:format(ns.short_list(chunks, MAX_LISTED)))
    end
    local subText = table.concat(parts, "\n")
    f.details = subText

    local showText = s.display ~= "icon"
    local showIcon = s.display ~= "text"
    local color = s.textColor
    local path = font_path()
    local texture = icon_texture(primary, craft)
    local size = math.max(10, math.min(32, tonumber(s.textSize) or 18))
    local iconSize = math.max(16, math.min(64, tonumber(s.iconSize) or 28))
    local iconPos = s.iconPos
    local outlineFlags = find_choice(ns.OUTLINE_CHOICES, s.textOutline).flags
    local compact = s.layout == "compact"
    local altOnly = (state.altOnly and s.altDim and not state.preview) and true or false
    local bg, bc = s.bgColor, s.borderColor

    -- Skip the rebuild when nothing visible changed (the 30 second check calls this).
    local sig = table.concat({ mainText, subText, s.display, tostring(texture), path,
        color[1], color[2], color[3], s.bgAlpha, tostring(s.border), s.animation,
        size, iconSize, iconPos, outlineFlags, tostring(s.textShadow), tostring(s.iconZoom),
        s.frame, s.layout, s.grow, bg[1], bg[2], bg[3], bc[1], bc[2], bc[3],
        tostring(s.animSpeed), tostring(s.animStop), tostring(s.idleAlpha), tostring(altOnly) }, "\031")
    if f.sig == sig and f:IsShown() then return end
    f.sig = sig
    if f:IsShown() then pin() end

    f.main:SetFont(path, size, outlineFlags)
    f.main:SetTextColor(color[1], color[2], color[3])
    f.main:SetText(ns.escape_pipes(mainText))
    f.sub:SetFont(path, math.max(9, math.floor(size * 2 / 3 + 0.5)), outlineFlags == "THICKOUTLINE" and "OUTLINE" or "")
    f.sub:SetWidth(SUB_WIDTH)
    f.sub:SetText(subText)
    local sx, sy = 0, 0
    if s.textShadow then sx, sy = 1, -1 end
    f.main:SetShadowOffset(sx, sy)
    f.sub:SetShadowOffset(sx, sy)
    f.main:SetShadowColor(0, 0, 0, 1)
    f.sub:SetShadowColor(0, 0, 0, 1)

    local subShown = showText and subText ~= "" and not compact
    local mainW = showText and f.main:GetStringWidth() or 0
    local subW = subShown and math.min(f.sub:GetStringWidth(), SUB_WIDTH) or 0
    if subShown and subW > 0 then f.sub:SetWidth(subW) end
    local textW = math.max(mainW, subW)
    local textH = showText and f.main:GetStringHeight() or 0
    local subH = subShown and f.sub:GetStringHeight() or 0
    local blockH = textH + (subShown and (subH + 4) or 0)

    local both = showIcon and showText
    local top = both and iconPos == "top"
    local width, contentH
    if top then
        width = PAD * 2 + math.max(iconSize, textW)
        contentH = iconSize + GAP + blockH
    else
        width = PAD * 2 + (showIcon and iconSize or 0) + (both and GAP or 0) + textW
        contentH = math.max(showIcon and iconSize or 0, blockH)
    end
    width = math.max(60, width)
    local height = math.max(40, contentH + PAD * 2)
    f:SetSize(width, height)

    f.icon:ClearAllPoints()
    if showIcon then
        f.icon:SetTexture(texture)
        f.icon:SetSize(iconSize, iconSize)
        if s.iconZoom and ns.IsGameIcon(texture) then f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else f.icon:SetTexCoord(0, 1, 0, 1) end
        if top then
            f.icon:SetPoint("TOP", f, "TOP", 0, -PAD)
        elseif both and iconPos == "right" then
            f.icon:SetPoint("RIGHT", f, "RIGHT", -PAD, 0)
        else
            f.icon:SetPoint("LEFT", f, "LEFT", PAD, 0)
        end
        f.icon:Show()
    else
        f.icon:Hide()
    end

    f.main:ClearAllPoints()
    f.sub:ClearAllPoints()
    if showText then
        f.main:Show()
        local justify = top and "CENTER" or "LEFT"
        f.main:SetJustifyH(justify)
        f.sub:SetJustifyH(justify)
        if top then
            f.main:SetPoint("TOP", f, "TOP", 0, -(PAD + iconSize + GAP))
        else
            local leftX = PAD + ((showIcon and iconPos ~= "right") and (iconSize + GAP) or 0)
            f.main:SetPoint("TOPLEFT", f, "TOPLEFT", leftX, -(PAD + (contentH - blockH) / 2))
        end
        if subShown then
            f.sub:SetPoint(top and "TOP" or "TOPLEFT", f.main, top and "BOTTOM" or "BOTTOMLEFT", 0, -4)
            f.sub:Show()
        else
            f.sub:Hide()
        end
    else
        f.main:Hide()
        f.sub:Hide()
    end

    -- Frame: Blizzard's tooltip look, or flat with a 1px border.
    local flat = s.frame == "flat"
    if flat then
        f:SetBackdrop({ bgFile = FLAT, edgeFile = s.border and FLAT or nil, edgeSize = 1 })
    else
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = s.border and "Interface\\Tooltips\\UI-Tooltip-Border" or nil,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
    end
    f:SetBackdropColor(bg[1], bg[2], bg[3], s.bgAlpha)
    -- The border keeps the player's color. Whether a click crafts or reagents
    -- are missing is said by the colored line under the title.
    local edge = bc
    f:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    if not flat and bc[1] == 1 and bc[2] == 1 and bc[3] == 1 then
        f.glow:SetBackdropBorderColor(1, 0.82, 0.1, 1)
    else
        f.glow:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    end
    if flat and s.border and s.bgAlpha > 0 then
        f.accent:SetVertexColor(edge[1], edge[2], edge[3], 0.25)
        f.accent:SetWidth(math.min(width - 2, 120))
        f.accent:Show()
    else
        f.accent:Hide()
    end
    f.shine:SetHeight(height)

    local wasShown = f:IsShown()
    f:Show()
    if not wasShown then pin() end
    f.animMode = nil   -- size may have changed; restart so the shine spans it
    f.altOnly = altOnly
    set_animation(altOnly and "none" or s.animation)
    if not wasShown and not f.hovered then schedule_dim() end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function place_minimap_button(b)
    local rad = math.rad(ns.s.minimapAngle)
    local r = (Minimap:GetWidth() / 2) + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

function ns.Minimap_Update()
    if ns.dbicon then
        if ns.s.minimapHide then ns.dbicon:Hide(ADDON_NAME) else ns.dbicon:Show(ADDON_NAME) end
        return
    end
    local b = ns.minimapButton
    if not b then return end
    if ns.s.minimapHide then
        b:Hide()
    else
        place_minimap_button(b)
        b:Show()
    end
end

-- Broker bars (Titan Panel, ElvUI and others) show this text.
function ns.Broker_Update()
    local obj = ns.ldbObject
    if not obj then return end
    local text = ns.s.brokerText and ns.BrokerText() or ADDON_NAME
    if obj.text ~= text then obj.text = text end
end

local function minimap_click(button)
    if button == "RightButton" then
        ns.PrintStatus()
    elseif ns.Settings_Toggle then
        ns.Settings_Toggle()
    end
end

-- When another addon has loaded LibDataBroker and LibDBIcon (Naowh, ElvUI,
-- Titan Panel and others bundle them), register through them so minimap
-- button collectors and broker bars pick the button up. Nothing is bundled here.
local function register_dbicon()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBI = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBI) then return false end
    local obj = LDB:NewDataObject(ADDON_NAME, {
        type = "data source",
        text = ADDON_NAME,
        label = ADDON_NAME,
        icon = LOGO_ICON,
        OnClick = function(_, button) minimap_click(button) end,
        OnTooltipShow = function(tt) ns.FillTooltip(tt, "minimap") end,
    })
    if not obj then return false end
    local db = rawget(ns.s, "minimapIcon")
    if type(db) ~= "table" then
        db = { minimapPos = ns.s.minimapAngle }
        ns.s.minimapIcon = db
    end
    db.hide = ns.s.minimapHide and true or false
    DBI:Register(ADDON_NAME, obj, db)
    ns.dbicon = DBI
    ns.ldbObject = obj
    ns.Broker_Update()
    return true
end

function ns.Minimap_Create()
    local ok, registered = pcall(register_dbicon)
    if ok and registered then return end
    local b = CreateFrame("Button", "TransmuteReminderMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(LOGO_ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -6)

    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    b:SetScript("OnClick", function(_, button) minimap_click(button) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        ns.FillTooltip(GameTooltip, "minimap")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            ns.s.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            place_minimap_button(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    ns.minimapButton = b
    ns.Minimap_Update()
end

---------------------------------------------------------------------------
-- AddOn Compartment (the globals are named in the TOC file)
---------------------------------------------------------------------------

function TransmuteReminder_OnAddonCompartmentClick(_, button)
    if button == "RightButton" then
        ns.PrintStatus()
    elseif ns.Settings_Toggle then
        ns.Settings_Toggle()
    end
end

function TransmuteReminder_OnAddonCompartmentEnter(_, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame, "ANCHOR_LEFT")
    ns.FillTooltip(GameTooltip, "compartment")
    GameTooltip:Show()
end

function TransmuteReminder_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end
