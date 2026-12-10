-- TransmuteReminder: the first-login card.
--
-- Shown once, the first time the addon loads on an account with no cooldowns
-- saved (players upgrading from an earlier version never see it). It says the
-- one thing a new player has to do, open each profession window once, and
-- lists this character's professions with an Open button each. /tmr welcome
-- shows it again. Nothing is printed to chat.

local _, ns = ...
local Kit = LibStub("ForeverKit-1")

local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local W, PAD, ROW_H = 400, 16, 30
local BANNER_W, BANNER_H = 200, 200 * 127 / 512

local card
local rows = {}

-- True when any character already has a cooldown saved.
local function has_cooldowns()
    for _, c in pairs(ns.acct.chars) do
        if type(c.cooldowns) == "table" and next(c.cooldowns) then return true end
    end
    return false
end

-- Loads the profession rows and sizes the card to fit them.
local function fill()
    local C = ns.COLORS
    local list = ns.ProfessionStatus()
    for i, p in ipairs(list) do
        local r = rows[i]
        if not r then
            r = ns.profession_row(card)
            rows[i] = r
        end
        ns.fill_profession_row(r, p)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card.intro, "BOTTOMLEFT", 0, -(12 + (i - 1) * (ROW_H + 2)))
        r:SetPoint("RIGHT", card, "RIGHT", -PAD, 0)
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    card.none:SetShown(#list == 0)
    local done = #list > 0
    for _, p in ipairs(list) do
        if not p.item and not p.scanned then done = false end
    end
    card.done:SetShown(done)
    card.done:SetTextColor(C.green[1], C.green[2], C.green[3])
    local listH = #list > 0 and (#list * (ROW_H + 2)) or 34
    card:SetHeight(PAD + BANNER_H + 12 + math.ceil(card.intro:GetStringHeight() or 28) + 12 + listH
        + (done and 22 or 0) + 12 + 26 + PAD)
end

local function build()
    local C = ns.COLORS
    card = CreateFrame("Frame", "TransmuteReminderWelcome", UIParent)
    card:SetSize(W, 240)
    card:SetPoint("TOP", UIParent, "TOP", 0, -140)
    card:SetFrameStrata("MEDIUM")
    card:SetClampedToScreen(true)
    card:SetMovable(true)
    card:EnableMouse(true)
    card:RegisterForDrag("LeftButton")
    card:SetScript("OnDragStart", function(self) self:StartMoving() end)
    card:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames, "TransmuteReminderWelcome") end
    Kit.Tex(card, C.bg):SetAllPoints()
    Kit.Outline(card, C.border)

    local banner = card:CreateTexture(nil, "ARTWORK")
    banner:SetTexture(MEDIA .. "banner")
    banner:SetTexCoord(0, 1, 0, 127 / 128)
    banner:SetSize(BANNER_W, BANNER_H)
    banner:SetPoint("TOP", 0, -PAD)

    card.intro = Kit.Text(card, 12, C.text)
    card.intro:SetWordWrap(true)
    card.intro:SetWidth(W - 2 * PAD)
    card.intro:SetPoint("TOPLEFT", PAD, -(PAD + BANNER_H + 12))
    card.intro:SetText("Open each profession window once so your cooldowns can be read. "
        .. "After that a reminder shows when one is ready, on any of your characters.")

    card.none = Kit.Text(card, 11, C.dim)
    card.none:SetWordWrap(true)
    card.none:SetWidth(W - 2 * PAD)
    card.none:SetPoint("TOPLEFT", card.intro, "BOTTOMLEFT", 0, -12)
    card.none:SetText("This character has no profession with cooldowns. Log in on a crafter and open its profession window once.")

    card.done = Kit.Text(card, 11, C.green)
    card.done:SetPoint("BOTTOMLEFT", PAD, PAD + 26 + 10)
    card.done:SetText("All read. You're set.")

    local close = Kit.FlatButton(card, "Close", 90, function() card:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    local settings = Kit.FlatButton(card, "Settings", 90, function()
        card:Hide()
        ns.Settings_Open("timers")
    end)
    settings:SetPoint("RIGHT", close, "LEFT", -8, 0)
    card:Hide()
end

-- Shows the card (built in the settings window's colors the first time).
function ns.Welcome_Show()
    if InCombatLockdown() then return false end
    if not card then Kit.Themed(ns.SettingsWindow, build) end
    Kit.Themed(ns.SettingsWindow, fill)
    card:Show()
    return true
end

-- Brings the card up to date after a profession window was read.
function ns.Welcome_Refresh()
    if card and card:IsShown() then Kit.Themed(ns.SettingsWindow, fill) end
end

-- First login ever on this account: shows the card a few seconds in, once out
-- of combat. Never again after that, and never for players who already have
-- cooldowns saved.
function ns.Welcome()
    local acct = ns.acct
    if acct.welcomed then
        ns.Notes(false)
        return
    end
    acct.welcomed = true
    if has_cooldowns() then
        ns.Notes(false)   -- upgrading from before the welcome card
        return
    end
    ns.Notes(true)
    local tries = 0
    local function show()
        if has_cooldowns() then return end
        tries = tries + 1
        if not ns.Welcome_Show() and tries < 60 then C_Timer.After(5, show) end
    end
    C_Timer.After(5, show)
end

---------------------------------------------------------------------------
-- What's new: a small card shown once per account at the first login after
-- an update that carries notes. To announce a release, write its points in
-- NOTES and raise NOTES.version; leave it alone for releases with nothing to
-- announce. New players never see it (the welcome card covers them).
-- /tmr notes shows it again.
---------------------------------------------------------------------------

local NOTES = {
    version = "2.4.1",   -- never shown; raise it to announce a release
    points = {
        "Guild sync: see guildmates' transmutes (off by default)",
        "Snooze an alt's reminder until you log into that alt",
        "Add your own cooldowns by spell or item ID",
        "Mage's Study, Snowmaster 9000 and other long cooldowns",
    },
}
ns.NOTES = NOTES

local NOTES_W = 300
local notes

local function build_notes()
    local C = ns.COLORS
    notes = CreateFrame("Frame", "TransmuteReminderNotes", UIParent)
    notes:SetWidth(NOTES_W)
    notes:SetPoint("TOP", UIParent, "TOP", 0, -140)
    notes:SetFrameStrata("MEDIUM")
    notes:SetClampedToScreen(true)
    notes:SetMovable(true)
    notes:EnableMouse(true)
    notes:RegisterForDrag("LeftButton")
    notes:SetScript("OnDragStart", function(self) self:StartMoving() end)
    notes:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    if UISpecialFrames then table.insert(UISpecialFrames, "TransmuteReminderNotes") end
    Kit.Tex(notes, C.bg):SetAllPoints()
    Kit.Outline(notes, C.border)

    local icon = notes:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "icon")
    icon:SetSize(16, 16)
    icon:SetPoint("TOPLEFT", 12, -10)
    local title = Kit.Text(notes, 12, C.gold)
    title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    title:SetText("TransmuteReminder")
    local aside = Kit.Text(notes, 10, C.dim)
    aside:SetPoint("LEFT", title, "RIGHT", 6, 0)
    aside:SetText("what's new")

    local y = 10 + 16 + 10
    for _, point in ipairs(NOTES.points) do
        local dot = Kit.Text(notes, 11, C.accent)
        dot:SetPoint("TOPLEFT", 14, -y)
        dot:SetText("•")
        local line = Kit.Text(notes, 11, C.text)
        line:SetWordWrap(true)
        line:SetWidth(NOTES_W - 40)
        line:SetPoint("TOPLEFT", 26, -y)
        line:SetText(point)
        y = y + math.ceil(line:GetStringHeight() or 13) + 5
    end

    local ok = Kit.FlatButton(notes, "Got it", 70, function() notes:Hide() end)
    ok:SetHeight(20)
    ok:SetPoint("BOTTOMRIGHT", -10, 10)
    local settings = Kit.FlatButton(notes, "Settings", 70, function()
        notes:Hide()
        ns.Settings_Open("timers")
    end)
    settings:SetHeight(20)
    settings:SetPoint("RIGHT", ok, "LEFT", -6, 0)
    notes:SetHeight(y + 8 + 20 + 10)
    notes:Hide()
end

-- Shows the card. False in combat, so the caller can try later.
function ns.Notes_Show()
    if InCombatLockdown() then return false end
    if not notes then Kit.Themed(ns.SettingsWindow, build_notes) end
    notes:Show()
    return true
end

-- At login: once per account per NOTES.version, a few seconds in and out of
-- combat. wasNew: this login is the account's first ever, so it is skipped.
function ns.Notes(wasNew)
    local acct = ns.acct
    if acct.notesSeen == NOTES.version then return end
    acct.notesSeen = NOTES.version
    if wasNew then return end
    local tries = 0
    local function show()
        tries = tries + 1
        if not ns.Notes_Show() and tries < 60 then C_Timer.After(5, show) end
    end
    C_Timer.After(6, show)
end
