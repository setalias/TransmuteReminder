-- TransmuteReminder: core logic
--
-- Tracks profession cooldowns as groups. Recipes that report the same cooldown
-- share one entry (the Arcanite transmutes on Forever), while separate timers
-- (Iron to Gold, Mithril to Truesilver) get their own. Data is saved
-- account-wide so alts can be reported.
--
-- Flow:
--   1. Opening a profession window runs scan() (Track.lua), which reads every recipe's
--      cooldown and builds the groups (regroup).
--   2. Casting a known recipe runs after_cast(), which re-reads every known
--      recipe so all groups stay correct.
--   3. Update() decides whether the reminder shows; Popup.lua draws it.
--
-- Combat comes first: nothing here reads cooldowns, scans, or does work beyond
-- a cheap visibility check while you are in combat.
--
-- Files: Locale.lua (translations), Core.lua (this: saved data, helpers,
-- events), Track.lua (cooldown tracking and scans), Alerts.lua (alerts and
-- deciding what shows), Craft.lua (click to craft, menu), Look.lua (choice
-- lists, presets, icons), Popup.lua (reminder, tooltip), Minimap.lua (minimap
-- button, broker text), Reagents.lua (reagents across characters), Panel.lua
-- (countdown panel), Worth.lua (prices and who has the materials, from
-- auction addons and Syndicator), Options.lua (Options > AddOns entry), Settings.lua
-- (settings window), Welcome.lua (first-login card), Guild.lua (guild sync),
-- Commands.lua (/tmr). Shared state lives on the addon
-- namespace (ns).

local _, ns = ...
local L = ns.L

ns.DEFAULT_MESSAGE = ns.L["Check transmutes"]
ns.MAX_MESSAGE_LENGTH = 40
ns.MIN_SCALE = 0.5
ns.MAX_SCALE = 3
ns.DATA_VERSION = 2

local CHECK_INTERVAL = 30      -- seconds between safety checks
local FORGET_DAYS = 90
local DEDICATED_KEY = "s:dedicated"
ns.DEDICATED_KEY, ns.FORGET_DAYS = DEDICATED_KEY, FORGET_DAYS

ns.DEFAULTS = {
    scale = 1,
    locked = false,
    display = "both",          -- both | text | icon
    icon = "recipe",
    textColor = { 1, 0.82, 0 },
    font = "default",
    bgAlpha = 0.85,
    border = true,
    animation = "pulse",       -- pulse | glow | shine | bounce | none
    animSpeed = 1,
    animStop = 0,              -- seconds until the animation stops; 0 = never
    textSize = 18,
    textOutline = "outline",   -- none | outline | thick
    textShadow = false,
    frame = "classic",         -- classic | flat
    bgColor = { 0, 0, 0 },
    borderColor = { 1, 1, 1 },
    iconSize = 28,
    iconPos = "left",          -- left | right | top
    iconZoom = false,
    layout = "stacked",        -- stacked | compact
    grow = "down",             -- down | up
    idleAlpha = 1,             -- opacity after 5 seconds without the mouse; 1 = never dim
    snap = false,
    -- Quiet options default on; anything that adds alerts, chat lines or panels is off.
    earlyWarn = 0,             -- seconds before ready for a heads-up chat line; 0 = off
    loginSummary = false,      -- one chat line at login covering every character
    brokerText = true,         -- broker bars show "2 ready, next 3h 10m"
    panel = false,             -- always-on countdown panel
    panelAlts = true,
    panelLocked = false,
    reagentCheck = true,       -- remember reagents on each character and say who is short
    altDim = true,             -- quieter reminder when only alts are ready
    dedicatedStudy = true,     -- track the Dedicated Study legacy perk
    longCooldowns = true,      -- any spell or bag item with a cooldown of 20 hours or more
    guildSync = false,         -- share cooldowns with guildmates who run the addon (Guild.lua)
    ignore = "",               -- comma separated parts of cooldown names to ignore
    autoForget = false,        -- forget characters not seen for FORGET_DAYS
    sound = "none",
    soundFile = "",            -- the "custom" sound: a game sound file ID or a file path
    repeatMinutes = 0,         -- 0 = do not repeat
    snoozeMinutes = 20,        -- 0 = right-click dismisses
    chat = false,
    hideCombat = true,
    hideInstance = false,
    hideGroup = false,
    minimapHide = false,
    minimapAngle = 215,
    minimapScanLeft = false,   -- true: left-click scans and lists timers, right-click opens settings
    remindAlts = true,
    charNames = "full",        -- first | last | full: how characters are named everywhere
    showWorth = true,          -- show what a cooldown is worth (needs an auction addon)
    showMaterials = true,      -- tooltips say which characters have the materials
    clickOpens = true,         -- left-click opens the chosen recipe (when clickCrafts is off)
    clickCrafts = true,        -- left-click crafts: the first click opens the recipe, the second crafts
    hours = 36,                -- manual cooldown, used when the game reports none and none was seen before
    debug = false,
}

-- Heads-up choices (seconds before ready).
ns.EARLY_CHOICES = {
    { key = 0, name = L["Off"] },
    { key = 900, name = L["15 minutes"] },
    { key = 1800, name = L["30 minutes"] },
    { key = 3600, name = L["1 hour"] },
    { key = 7200, name = L["2 hours"] },
}

local s, me, mykey -- settings, this character's record, its key

-- The other files keep their own s/me/mykey locals; they register here and
-- are handed the values once the saved data is ready at login.
local inits = {}
function ns.OnInit(fn) inits[#inits + 1] = fn end

-- Runtime state (not saved). Which cooldowns already alerted, and which were
-- dismissed, is saved account-wide (acct.alerted, acct.dismissed) so a reload
-- or another character doesn't alert or remind again.
ns.snoozeUntil = nil
ns.lastAlert = nil
ns.previewUntil = nil

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

function ns.print(msg)
    print("|cff33ff99TransmuteReminder:|r " .. msg)
end
local print_msg = ns.print

-- Midnight-era clients can hand addons "secret" values that cannot be read or
-- compared. Anything secret is treated as unknown.
local function is_secret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end
ns.is_secret = is_secret

function ns.format_duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then
        return string.format(L["%dd %dh"], d, h)
    elseif h > 0 then
        return string.format(L["%dh %dm"], h, m)
    end
    return string.format(L["%dm"], m)
end

function ns.text_length(str)
    return (strlenutf8 and strlenutf8(str)) or #str
end

-- Pipes start escape codes in WoW text, so show them literally.
function ns.escape_pipes(str)
    return (str:gsub("|", "||"))
end

-- "Transmute: Arcanite" -> "Arcanite" for short lists.
function ns.short_label(item)
    local name = item.name or "?"
    if item.transmute then
        return (name:gsub("^[^:]+:%s*", ""))
    end
    return name
end

---------------------------------------------------------------------------
-- Character names
-- A character is saved under "Name-Realm". On Forever a character has a first
-- and a last name, only both together are unique, and there is no realm name,
-- so the key is "First Last-". Up to 2.7.0 it was "First-", which two
-- characters with the same first name shared (see ns.adopt_old_record).
---------------------------------------------------------------------------

ns.NAME_CHOICES = {
    { key = "full", name = L["First and last name"] },
    { key = "first", name = L["First name"] },
    { key = "last", name = L["Last name"] },
}

-- This character's key, and the key 2.7.0 and older used (the same
-- where characters have no last name).
local function character_keys()
    local first, last = UnitName("player")
    first = first or "?"
    local realm = GetRealmName() or "?"
    local old = first .. "-" .. realm
    -- UnitName's second value is the last name only where the game has them.
    if not (RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()) then return old, old end
    if type(last) ~= "string" or last == "" then return old, old end
    return first .. " " .. last .. "-" .. realm, old
end

-- "Im", "Main", and the realm when it is another one than yours.
local function name_parts(ckey)
    local name, realm = ckey:match("^(.-)%-(.*)$")
    if not name then return ckey end
    if realm == "" or realm == "?" or realm == GetRealmName() then realm = nil end
    local first, last = name:match("^(%S+) (.+)$")
    return first or name, last, realm
end

local function name_as(style, ckey)
    local first, last, realm = name_parts(ckey)
    local name = first
    if last and style == "last" then
        name = last
    elseif last and style ~= "first" then
        name = first .. " " .. last
    end
    return realm and (name .. "-" .. realm) or name
end

-- The whole name, as the mailbox wants it.
function ns.full_name(ckey) return name_as("full", ckey) end

-- A character's name the way the player wants names shown (s.charNames). When
-- that would be the same for two characters, both are shown in full. among is
-- the table of keys it must be told apart from (your characters if left out).
function ns.short_name(ckey, among)
    local style = s and s.charNames or "full"
    local name = name_as(style, ckey)
    if style == "full" then return name end
    for other in pairs(among or ns.acct.chars) do
        if other ~= ckey and name_as(style, other) == name then return name_as("full", ckey) end
    end
    return name
end

---------------------------------------------------------------------------
-- Saved data
--   TransmuteReminderAccountDB.settings  look and behavior, shared by all characters
--   TransmuteReminderAccountDB.chars     one record per character with its cooldowns
---------------------------------------------------------------------------

local function init_db()
    TransmuteReminderAccountDB = TransmuteReminderAccountDB or {}
    local acct = TransmuteReminderAccountDB
    acct.settings = acct.settings or {}
    acct.chars = acct.chars or {}
    acct.dismissed = acct.dismissed or {}  -- ["Char-Realm|groupKey"] = expiry dismissed, for every character
    acct.alerted = acct.alerted or {}      -- ["Char-Realm|groupKey"] = expiry that already alerted
    acct.warned = acct.warned or {}        -- ["Char-Realm|groupKey"] = expiry that already got a heads-up
    acct.altSnoozed = acct.altSnoozed or {} -- ["Char-Realm|groupKey"] = expiry snoozed on other characters

    -- Until 2.6 the scan was on the left click, and minimapSwap turned that around. Now
    -- everyone starts with settings on the left click (minimapScanLeft).
    acct.settings.minimapSwap = nil
    s = setmetatable(acct.settings, { __index = ns.DEFAULTS })
    if type(rawget(s, "disabled")) ~= "table" then s.disabled = {} end
    if type(rawget(s, "cdIcons")) ~= "table" then s.cdIcons = {} end   -- [groupKey] = icon choice for that cooldown
    if type(rawget(s, "cdTexts")) ~= "table" then s.cdTexts = {} end   -- [groupKey] = reminder text for that cooldown

    mykey, ns.oldKey = character_keys()
    me = acct.chars[mykey] or {}
    acct.chars[mykey] = me

    -- When the saved data format changes, stored cooldowns are cleared so old
    -- entries can't be misread. Settings are kept.
    if acct.version ~= ns.DATA_VERSION then
        for _, c in pairs(acct.chars) do
            c.cooldowns, c.dismissed, c.altDismissed, c.recipes = nil, nil, nil, nil
            c.transmutes, c.recipeID = nil, nil
        end
        s.disabled = {}
        acct.version = ns.DATA_VERSION
    end

    me.cooldowns = me.cooldowns or {}     -- [groupKey] = { name, expiry, recipeID, icon, count, transmute, duration }
    me.recipes = me.recipes or {}         -- [recipeID] = { name, icon, transmute, group, duration }
    -- Dismissals used to be saved per character; they now count for every character.
    if type(me.dismissed) == "table" then
        for key, expiry in pairs(me.dismissed) do acct.dismissed[mykey .. "|" .. key] = expiry end
    end
    if type(me.altDismissed) == "table" then
        for k, expiry in pairs(me.altDismissed) do acct.dismissed[k] = expiry end
    end
    me.dismissed, me.altDismissed = nil, nil
    me.picks = me.picks or {}             -- [groupKey] = recipeID that left-click crafts
    me.class = select(2, UnitClass("player"))
    me.lastSeen = GetServerTime()

    -- Characters not seen for a long time (likely deleted), when turned on.
    if s.autoForget then
        local cutoff = GetServerTime() - FORGET_DAYS * 86400
        for ckey, c in pairs(acct.chars) do
            if ckey ~= mykey then
                if type(c.lastSeen) ~= "number" then
                    c.lastSeen = GetServerTime()   -- start counting from now
                elseif c.lastSeen < cutoff then
                    acct.chars[ckey] = nil
                end
            end
        end
    end

    ns.acct, ns.s, ns.me, ns.mykey = acct, s, me, mykey
    for _, fn in ipairs(inits) do fn() end
    ns.prune_flags()
end

-- Dismissed and alerted entries only matter while they match a stored expiry.
function ns.prune_flags()
    local acct = ns.acct
    for _, t in ipairs({ acct.dismissed, acct.alerted, acct.warned, acct.altSnoozed }) do
        for k, expiry in pairs(t) do
            local ckey, key = k:match("^(.-)|(.*)$")
            local c = ckey and acct.chars[ckey]
            local e = c and type(c.cooldowns) == "table" and c.cooldowns[key]
            if not e or e.expiry ~= expiry then t[k] = nil end
        end
    end
end

function ns.flag_key(ckey, key) return ckey .. "|" .. key end

---------------------------------------------------------------------------
-- Settings that need validation
---------------------------------------------------------------------------

function ns.get_message()
    local m = s and s.message
    if type(m) == "string" and m ~= "" then return m end
    return ns.DEFAULT_MESSAGE
end

-- Your own reminder text from the Look page, or nil when it is automatic.
function ns.custom_message()
    local m = s and s.message
    if type(m) == "string" and m ~= "" and m ~= ns.DEFAULT_MESSAGE then return m end
    return nil
end

-- The reminder's title for a cooldown: its own text from the Timers page,
-- else your Look page text, else "Check transmutes" or "Check <name>".
function ns.title_for(item)
    local own = item and s.cdTexts and s.cdTexts[item.key]
    if type(own) == "string" and own ~= "" then return own end
    local custom = ns.custom_message()
    if custom then return custom end
    if item and not item.transmute then return ns.L["Check %s"]:format(item.name) end
    return ns.DEFAULT_MESSAGE
end

function ns.set_message(text)
    text = (text or ""):match("^%s*(.-)%s*$")
    if text == "" or text:lower() == "default" then
        s.message = nil
        print_msg(L["reminder text reset to \"%s\"."]:format(ns.DEFAULT_MESSAGE))
        ns.Preview()
        return true
    end
    local len = ns.text_length(text)
    if len > ns.MAX_MESSAGE_LENGTH then
        print_msg(L["that is %d characters. The limit is %d."]:format(len, ns.MAX_MESSAGE_LENGTH))
        return false
    end
    s.message = text
    print_msg(L["reminder text set to \"%s\"."]:format(ns.escape_pipes(text)))
    ns.Preview()
    return true
end

function ns.get_scale()
    local n = s and tonumber(s.scale) or 1
    return math.min(ns.MAX_SCALE, math.max(ns.MIN_SCALE, n))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")

events:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        -- A player on the kit's block list: TransmuteReminder never starts (Kit.BLOCKED).
        if LibStub("ForeverKit-1").IsBlocked() then
            self:UnregisterAllEvents()
            return
        end
        init_db()
        ns.Popup_Create()

        local ok, err = pcall(ns.Options_Create)
        if not ok then print_msg(L["the Options > AddOns entry failed to load: %s"]:format(tostring(err))) end
        ok, err = pcall(ns.Minimap_Create)
        if not ok then print_msg(L["minimap button failed to load: %s"]:format(tostring(err))) end

        self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("TRADE_SKILL_SHOW")
        self:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
        self:RegisterEvent("TRADE_SKILL_CLOSE")
        self:RegisterEvent("SKILL_LINES_CHANGED")
        pcall(ns.read_professions)
        ns.adopt_old_record()
        ns.ClearDroppedAlts()

        for _, c in pairs(ns.acct.chars) do
            for _, e in pairs(c.cooldowns or {}) do
                if type(e.expiry) == "number" then ns.schedule(e.expiry) end
            end
        end
        -- A snooze from before the reload still holds.
        local snooze = ns.acct.snoozeUntil
        local snoozeHere = ns.acct.snoozeChar == nil or ns.acct.snoozeChar == mykey
        if type(snooze) == "number" and snooze > GetServerTime() and snoozeHere then
            ns.snoozeUntil = snooze
            C_Timer.After(snooze - GetServerTime() + 1, ns.Update)
        elseif type(snooze) ~= "number" or snooze <= GetServerTime() then
            ns.acct.snoozeUntil, ns.acct.snoozeChar = nil, nil
        end
        C_Timer.NewTicker(CHECK_INTERVAL, ns.Update)
        ns.Update()
        ns.Welcome()
        C_Timer.After(5, function()
            ns.check_items()
            ns.find_long_items()
            ns.read_long_spells()
            ns.read_custom_spells()
            ns.CheckDropped()
        end)
        if me.dedicatedID then
            C_Timer.After(5, function() ns.track_dedicated(me.dedicatedID, false) end)
        end
        C_Timer.After(6, function()
            local line = s.loginSummary and ns.SummaryLine()
            if line then print_msg(line) end
        end)
        if ns.Reagents_Init then ns.Reagents_Init() end
        if ns.Panel_Create then pcall(ns.Panel_Create) end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if InCombatLockdown() then return end
        local _, _, spellID = ...
        if spellID == nil or is_secret(spellID) then return end
        ns.on_cast(spellID)

    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        if event == "TRADE_SKILL_SHOW" then
            ns.tradeOpen = true
            if ns.Settings_Behind then ns.Settings_Behind(true) end
        end
        ns.queue_scan()

    elseif event == "TRADE_SKILL_CLOSE" then
        ns.OnTradeSkillClosed()

    elseif event == "SKILL_LINES_CHANGED" then
        if not InCombatLockdown() then
            pcall(ns.read_professions)
            ns.adopt_old_record()
        end
        ns.CheckDropped()

    else
        -- PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_ENTERING_WORLD, ZONE_CHANGED_NEW_AREA, GROUP_ROSTER_UPDATE
        ns.Update()
    end
end)

