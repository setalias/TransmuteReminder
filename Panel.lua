-- TransmuteReminder: the always-on notification panel ("Show the notification
-- panel" on the Notifications page, off by default).
--
-- A small list of every tracked cooldown and its time left, in the flat style
-- of the settings window. Drag to move unless locked.

local _, ns = ...
local L = ns.L

local W, ROW_H, PAD, MAX_ROWS = 230, 18, 8, 12
local FLAT = "Interface\\Buttons\\WHITE8x8"
local GOLD, TEXT, GREEN = { 1, 0.80, 0.30 }, { 0.92, 0.90, 0.95 }, { 0.45, 0.90, 0.45 }

local panel
local rows = {}

local function save_position()
    local point, _, relPoint, x, y = panel:GetPoint()
    ns.s.panelPoint = { point, relPoint, x, y }
end

local function items()
    local list = ns.own_items()
    if ns.s.panelAlts then
        for _, it in ipairs(ns.alt_items()) do list[#list + 1] = it end
    end
    return list
end

local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, panel)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", PAD, -(22 + (i - 1) * ROW_H))
    r:SetPoint("TOPRIGHT", -PAD, -(22 + (i - 1) * ROW_H))
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(14, 14)
    r.icon:SetPoint("LEFT")
    r.time = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.time:SetPoint("RIGHT")
    r.time:SetJustifyH("RIGHT")
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.time, "LEFT", -6, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    rows[i] = r
    return r
end

-- Redraws the list. Hidden when turned off, empty, or in combat with hiding on.
function ns.Panel_Update()
    if not panel then return end
    local s = ns.s
    if not s.panel or (s.hideCombat and InCombatLockdown()) then
        panel:Hide()
        return
    end
    local list = items()
    if #list == 0 then
        panel:Hide()
        return
    end
    table.sort(list, function(a, b) return a.expiry < b.expiry end)
    local now = GetServerTime()
    local n = math.min(#list, MAX_ROWS)
    for i = 1, n do
        local it, r = list[i], row(i)
        local icon = ns.ListIcon(it)
        r.icon:SetTexture(icon)
        if ns.IsGameIcon(icon) then r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else r.icon:SetTexCoord(0, 1, 0, 1) end
        local label = ns.short_label(it)
        if it.char then label = label .. " |cff999999" .. it.char .. "|r" end
        r.name:SetText(label)
        if it.ready then
            r.time:SetText(L["Ready"])
            r.time:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
        else
            r.time:SetText(ns.format_duration(it.expiry - now))
            r.time:SetTextColor(TEXT[1], TEXT[2], TEXT[3])
        end
        r:Show()
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    panel:SetHeight(22 + n * ROW_H + PAD)
    panel:Show()
end

-- While the settings window is open the panel sits above it (its Notifications page moves and resets
-- it); back to MEDIUM when settings close.
function ns.Panel_OverSettings(on)
    if panel then panel:SetFrameStrata(on and "FULLSCREEN_DIALOG" or "MEDIUM") end
end

function ns.Panel_Create()
    if panel then return end
    local s = ns.s
    panel = CreateFrame("Frame", "TransmuteReminderPanel", UIParent, "BackdropTemplate")
    panel:SetSize(W, 60)
    panel:SetFrameStrata(ns.Settings_IsShown and ns.Settings_IsShown() and "FULLSCREEN_DIALOG" or "MEDIUM")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetBackdrop({ bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    panel:SetBackdropColor(0.067, 0.055, 0.094, 0.85)
    panel:SetBackdropBorderColor(0.32, 0.27, 0.40, 1)
    local p = s.panelPoint
    if p then
        panel:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        panel:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
    end

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", PAD, -6)
    title:SetText("TransmuteReminder")
    title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", PAD, -19)
    line:SetPoint("TOPRIGHT", -PAD, -19)

    panel:SetScript("OnDragStart", function(self)
        if not ns.s.panelLocked then self:StartMoving() end
    end)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        save_position()
    end)
    -- Time left counts down every second while shown.
    local elapsed = 0
    panel:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            ns.Panel_Update()
        end
    end)
    panel:Hide()
    ns.Panel_Update()
end

function ns.Panel_ResetPosition()
    if not panel then return end
    ns.s.panelPoint = nil
    panel:ClearAllPoints()
    panel:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
end
