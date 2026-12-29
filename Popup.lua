-- TransmuteReminder: the reminder window and its tooltip.
--
-- ns.Update (Alerts.lua) calls ns.Popup_Set(state) whenever the reminder
-- should change; this file only draws. Choice lists and icons are in Look.lua.

local _, ns = ...
local L = ns.L
local FLAT = "Interface\\Buttons\\WHITE8x8"
local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local FADE = MEDIA .. "fade"
local PAD, GAP = 12, 8
local SNAP = 8          -- grid size for snapping, in pixels
local IDLE_DELAY = 5    -- seconds without the mouse before the reminder dims
local SUB_WIDTH = 300
local MAX_LISTED = ns.MAX_LISTED
local find_choice, font_path, icon_texture = ns.find_choice, ns.font_path, ns.icon_texture

local f

---------------------------------------------------------------------------
-- Position and size
---------------------------------------------------------------------------

-- Pins the edge the reminder grows from: the top-left corner when it grows
-- down, the bottom-left corner when it grows up. Then the saved spot stays put
-- however tall the reminder gets.
local function pin(snap)
    if f.dock then return end   -- docked in the Look page's preview strip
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
    if f.dock then return end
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

-- Largest size the reminder shows at in the preview strip, so it fits.
local DOCK_MAX_SCALE = 1.3

-- Puts the reminder back at its saved spot and size.
local function restore_position()
    f:SetScale(ns.get_scale())
    local p = ns.s.point
    f:ClearAllPoints()
    if p then
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        default_position()
    end
end

-- Docks the reminder in the middle of frame (the preview strip on the Look
-- page), where it can't be dragged and its saved spot is left alone. nil puts
-- it back where it belongs.
function ns.Popup_Dock(frame)
    frame = frame or false
    if not f or f.dock == frame then return end
    f.dock = frame
    if frame then
        f:SetScale(math.min(ns.get_scale(), DOCK_MAX_SCALE))
        f:ClearAllPoints()
        f:SetPoint("CENTER", frame, "CENTER", 0, -4)
    else
        restore_position()
    end
end

-- Re-pins after the grow direction changes.
function ns.Popup_Repin()
    if f and f:GetLeft() then save_position() end
end

-- Changes the size of the reminder while keeping it centered where it was.
function ns.Popup_ApplyScale()
    if not f then return end
    if f.dock then
        f:SetScale(math.min(ns.get_scale(), DOCK_MAX_SCALE))
        return
    end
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

-- The line for the second click of a craft, after the first opened the window.
function ns.CraftAgainText(craft)
    return craft.transmute and L["Click again to transmute"] or L["Click again to craft"]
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
    -- What the cooldown the reminder is about is worth, and who has its materials.
    if mode == "popup" and not ns.previewUntil and ns.lastState then
        if ns.AddDetails(tt, ns.lastState.own[1] or ns.lastState.alts[1]) then tt:AddLine(" ") end
    end
    -- What each click does: only what a click would really do right now.
    local s = ns.s
    if mode == "popup" then
        if ns.previewUntil then
            tt:AddLine(L["Click: close the preview"], 0.6, 0.8, 1)
            return
        end
        local primary = ns.lastState and ns.lastState.own[1]
        local craft = ns.CraftInfo(primary)
        if craft and craft.casting then
            tt:AddLine((craft.transmute and L["Transmuting: %s"] or L["Crafting: %s"]):format(craft.name), 0.6, 0.8, 1)
        elseif craft and craft.awaiting then
            tt:AddLine(ns.CraftAgainText(craft), 0.6, 0.8, 1)
        elseif craft then
            tt:AddLine(L["Left-click: craft"], 0.6, 0.8, 1)
        elseif ns.LeftAction(primary) == "open" then
            tt:AddLine(L["Left-click: open the recipe"], 0.6, 0.8, 1)
        else
            tt:AddLine(L["Left-click: dismiss"], 0.6, 0.8, 1)
        end
        if s.snoozeMinutes > 0 and ns.lastState and ns.lastState.altOnly then
            tt:AddLine(L["Right-click: snooze until you're on that character"], 0.6, 0.8, 1)
            tt:AddLine(L["Middle-click: dismiss"], 0.6, 0.8, 1)
        elseif s.snoozeMinutes > 0 then
            tt:AddLine(L["Right-click: snooze %d minutes"]:format(s.snoozeMinutes), 0.6, 0.8, 1)
            tt:AddLine(L["Middle-click: dismiss"], 0.6, 0.8, 1)
        else
            tt:AddLine(L["Right-click: dismiss"], 0.6, 0.8, 1)
        end
        tt:AddLine(L["Shift-right-click: choose a recipe, dismiss, more"], 0.6, 0.8, 1)
    elseif mode == "minimap" then
        if not s.minimapScanLeft then
            tt:AddLine(L["Left-click: options"], 0.6, 0.8, 1)
            tt:AddLine(L["Right-click: scan and list timers"], 0.6, 0.8, 1)
        else
            tt:AddLine(L["Left-click: scan and list timers"], 0.6, 0.8, 1)
            tt:AddLine(L["Right-click: options"], 0.6, 0.8, 1)
        end
    else
        if not s.minimapScanLeft then
            tt:AddLine(L["Left-click: options"], 0.6, 0.8, 1)
            tt:AddLine(L["Right-click: scan and list timers"], 0.6, 0.8, 1)
        else
            tt:AddLine(L["Left-click: scan and list timers"], 0.6, 0.8, 1)
            tt:AddLine(L["Right-click: options"], 0.6, 0.8, 1)
        end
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
        if not f.animDone and not f.calm and ns.s.animation ~= "none" then play_animation(ns.s.animation) end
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
    f.dock = false   -- the frame it is docked in while the Look page previews it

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
        if not ns.s.locked and not self.dock then self:StartMoving() end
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
            -- Left-click crafts: the first click opens the profession window
            -- to the recipe (the game only crafts from a click once it is
            -- open), the second crafts. With crafting off it just opens.
            if ns.Craft(primary) then return end
            if ns.LeftAction(primary) == "open" and (ns.OpenPick(primary) or ns.OpenProfession()) then return end
            ns.Dismiss()
        end
    end)
    local function hover_on()
        if not f.hovered then
            f.hovered = true
            wake()
        end
    end
    local function hover_off()
        f.hovered = false
        schedule_dim()
    end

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
        stop_animations()
        self:SetAlpha(1)
    end)

    ns.Popup_CreateCastBar()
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
    -- While one of them casts, the title says what is being made.
    local castTitle = not state.preview and ns.CastTitle(state.own)
    if castTitle then
        mainText = castTitle
    elseif craft and craft.awaiting and not craft.missing then
        -- Second step: the title asks for the click, the line under it names
        -- what it makes.
        mainText = ns.CraftAgainText(craft)
    end

    -- Lines under the main text: what a click crafts, the other ready
    -- cooldowns, then alts. Each line is escaped on its own so the craft line
    -- can keep its color.
    local parts = {}
    if craft then
        local name = ns.escape_pipes(craft.name)
        if craft.missing then
            parts[#parts + 1] = "|cffff6666" .. L["Missing: %s"]:format(ns.escape_pipes(ns.missing_text(craft.missing))) .. "|r"
        elseif craft.casting then   -- luacheck: ignore 542
            -- the title already says "Transmuting: Gold Bar"
        elseif craft.awaiting then
            -- Step two reads as a new step, in gold: the first click opened
            -- the window, this one starts the craft.
            parts[#parts + 1] = "|cffffd24d" .. name .. "|r"
        else
            local fmt = craft.transmute and L["Click to transmute: %s"] or L["Click to craft: %s"]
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
            local owner = it.charKey or it.char
            if not byChar[owner] then
                byChar[owner] = { char = it.char }
                order[#order + 1] = owner
            end
            table.insert(byChar[owner], ns.short_label(it))
        end
        -- One alt with one cooldown names it; otherwise a count per alt, so the
        -- box stays small. The tooltip lists every cooldown.
        -- When the title already names that one cooldown ("Check Mooncloth"),
        -- the alt line only says whose it is.
        local titled = state.own[1] == nil and named and mainText == ns.title_for(primary)
            and not ns.custom_message() and not (s.cdTexts and s.cdTexts[primary.key])
        local chunks = {}
        for _, owner in ipairs(order) do
            local list = byChar[owner]
            local c = list.char
            if #order == 1 and #list == 1 and titled then
                chunks[#chunks + 1] = c
            elseif #order == 1 and #list == 1 then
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
    ns.Popup_PlaceCastBar(flat)

    local wasShown = f:IsShown()
    f:Show()
    if not wasShown then pin() end
    f.animMode = nil   -- size may have changed; restart so the shine spans it
    f.altOnly = altOnly
    -- The animation says "look at me". It rests when only alts are ready, and
    -- once the player is on it: the click opened the recipe, or it is casting.
    local busy = castTitle or (not state.preview and craft and craft.awaiting and not craft.missing)
    f.calm = (altOnly or busy) and true or false
    set_animation(f.calm and "none" or s.animation)
    if not wasShown and not f.hovered then schedule_dim() end
end


---------------------------------------------------------------------------
-- Cast bar: a thin gold line along the bottom edge that fills while a craft
-- started from the reminder is casting, so the click visibly did something.
---------------------------------------------------------------------------
local BAR_H = 2
local GOLD = { 1, 0.82, 0.1 }
local castbar

-- The cast's start and end in milliseconds, from the game's cast info.
-- Falls back to the spell's cast time if the cast info can't be read.
local function cast_times(spellID)
    local ok, _, _, _, startMS, endMS, isTrade = pcall(UnitCastingInfo, "player")
    if ok and type(startMS) == "number" and type(endMS) == "number"
        and not ns.is_secret(startMS) and not ns.is_secret(endMS) and endMS > startMS then
        return startMS, endMS, isTrade
    end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
    local castMS = info and tonumber(info.castTime)
    if castMS and castMS > 0 then
        local now = GetTime() * 1000
        return now, now + castMS, nil
    end
end

local function bar_update(self)
    local w = self:GetWidth()
    if not w or w <= 0 then return end
    local frac = (GetTime() * 1000 - self.startMS) / (self.endMS - self.startMS)
    if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
    self.fill:SetWidth(math.max(0.01, w * frac))
end

local function bar_start(startMS, endMS)
    castbar.fadeOut:Stop()
    castbar.startMS, castbar.endMS = startMS, endMS
    castbar.done = false
    castbar:SetAlpha(1)
    castbar.fill:SetWidth(0.01)
    castbar:SetScript("OnUpdate", bar_update)
    castbar:Show()
end

-- Ends the bar: filled and faded out on success, just faded on a cancel.
local function bar_finish(success)
    if not castbar:IsShown() or castbar.done then return end
    castbar.done = true
    castbar.spell = nil
    castbar:SetScript("OnUpdate", nil)
    if success then castbar.fill:SetWidth(math.max(0.01, castbar:GetWidth())) end
    castbar.fadeOut:Play()
end

function ns.Popup_CreateCastBar()
    castbar = CreateFrame("Frame", nil, f)
    castbar:SetHeight(BAR_H)
    castbar:SetFrameLevel(f:GetFrameLevel() + 3)

    castbar.track = castbar:CreateTexture(nil, "BACKGROUND")
    castbar.track:SetAllPoints()
    castbar.track:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)

    castbar.fill = castbar:CreateTexture(nil, "ARTWORK")
    castbar.fill:SetPoint("TOPLEFT")
    castbar.fill:SetPoint("BOTTOMLEFT")
    castbar.fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.85)
    castbar.fill:SetWidth(0.01)

    -- A soft glint trailing the leading edge.
    castbar.spark = castbar:CreateTexture(nil, "OVERLAY")
    castbar.spark:SetTexture(FADE)
    castbar.spark:SetTexCoord(1, 0, 0, 1)
    castbar.spark:SetBlendMode("ADD")
    castbar.spark:SetVertexColor(1, 0.95, 0.6, 0.9)
    castbar.spark:SetSize(16, BAR_H)
    castbar.spark:SetPoint("RIGHT", castbar.fill, "RIGHT")

    castbar.fadeOut = castbar:CreateAnimationGroup()
    local a = castbar.fadeOut:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0)
    a:SetStartDelay(0.25)
    a:SetDuration(0.5)
    castbar.fadeOut:SetScript("OnFinished", function() castbar:Hide() end)
    castbar:Hide()

    local watch = CreateFrame("Frame")
    for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_STOP",
        "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
        watch:RegisterUnitEvent(ev, "player")
    end
    watch:SetScript("OnEvent", function(_, event, _, _, spellID)
        if spellID == nil or ns.is_secret(spellID) then return end
        if event == "UNIT_SPELLCAST_START" then
            -- Only a craft the reminder started.
            if not ns.craftingNow then return end
            local startMS, endMS, isTrade = cast_times(spellID)
            if not startMS then return end
            if spellID ~= ns.craftingNow and not isTrade then return end
            castbar.spell = spellID
            bar_start(startMS, endMS)
        elseif spellID ~= castbar.spell then
            return
        elseif event == "UNIT_SPELLCAST_DELAYED" then
            local startMS, endMS = cast_times(spellID)
            if startMS then castbar.startMS, castbar.endMS = startMS, endMS end
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
            bar_finish(true)
        elseif event == "UNIT_SPELLCAST_STOP" then
            -- STOP also comes with a finished cast: count it done if the bar ran out.
            bar_finish(GetTime() * 1000 >= (castbar.endMS or 0) - 150)
        else
            bar_finish(false)
        end
    end)
end

-- Lays the bar inside the border along the bottom, as wide as the reminder.
function ns.Popup_PlaceCastBar(flat)
    if not castbar then return end
    local inset = flat and 1 or 4
    castbar:ClearAllPoints()
    castbar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", inset, inset)
    castbar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -inset, inset)
end
