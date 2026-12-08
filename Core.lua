-- TransmuteReminder: core logic
--
-- Tracks profession cooldowns as groups. Recipes that report the same cooldown
-- share one entry (the Arcanite transmutes on Forever), while separate timers
-- (Iron to Gold, Mithril to Truesilver) get their own. Data is saved
-- account-wide so alts can be reported.
--
-- Flow:
--   1. Opening a profession window runs scan(), which reads every recipe's
--      cooldown and builds the groups (regroup).
--   2. Casting a known recipe runs after_cast(), which re-reads every known
--      recipe so all groups stay correct.
--   3. Update() decides whether the reminder shows; Popup.lua draws it.
--
-- Combat comes first: nothing here reads cooldowns, scans, or does work beyond
-- a cheap visibility check while you are in combat.
--
-- Files: Locale.lua (translations), Core.lua (this), Craft.lua (click to craft,
-- menu), Popup.lua (reminder, tooltip, minimap button), Reagents.lua (reagents
-- across characters), Panel.lua (countdown panel), Options.lua (Options >
-- AddOns entry), Settings.lua (settings window). Shared state lives on the
-- addon namespace (ns).

local ADDON_NAME, ns = ...

ns.DEFAULT_MESSAGE = ns.L["Check transmutes"]
ns.MAX_MESSAGE_LENGTH = 40
ns.MIN_SCALE = 0.5
ns.MAX_SCALE = 3
ns.DATA_VERSION = 2

local MIN_REAL_COOLDOWN = 120  -- seconds; shorter spell cooldowns are treated as global cooldowns
local CHECK_INTERVAL = 30      -- seconds between safety checks
local AUTO_SCAN_THROTTLE = 10  -- seconds between automatic profession scans
local TOLERANCE = 90           -- seconds; smaller changes to a cooldown are not announced again
local GROUP_TOLERANCE = 3      -- seconds; recipes sharing a cooldown report identical times
local PREVIEW_SECONDS = 10
local FORGET_DAYS = 90
local DEDICATED_KEY = "s:dedicated"
local DEDICATED_NAME = "Dedicated Study"   -- legacy perk with a 23 hour cooldown
local DEDICATED_HOURS = 23
ns.DEDICATED_KEY, ns.FORGET_DAYS = DEDICATED_KEY, FORGET_DAYS
local L = ns.L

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
    ignore = "",               -- comma separated parts of cooldown names to ignore
    autoForget = false,        -- forget characters not seen for FORGET_DAYS
    sound = "none",
    repeatMinutes = 0,         -- 0 = do not repeat
    snoozeMinutes = 20,        -- 0 = right-click dismisses
    chat = false,
    hideCombat = true,
    hideInstance = false,
    hideGroup = false,
    minimapHide = false,
    minimapAngle = 215,
    remindAlts = true,
    clickOpens = true,         -- left-click opens the profession window to the chosen recipe
    clickCrafts = true,        -- shift-left-click crafts the chosen recipe
    hoverButtons = true,       -- small snooze and close buttons fade in while the mouse is over the reminder
    hours = 36,                -- manual cooldown, used when the game reports none and none was seen before
    debug = false,
}

-- Heads-up choices (seconds before ready).
ns.EARLY_CHOICES = {
    { key = 0, name = "Off" },
    { key = 900, name = "15 minutes" },
    { key = 1800, name = "30 minutes" },
    { key = 3600, name = "1 hour" },
    { key = 7200, name = "2 hours" },
}

local s, me, mykey -- settings, this character's record, its key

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

function ns.format_duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then
        return string.format("%dd %dh", d, h)
    elseif h > 0 then
        return string.format("%dh %dm", h, m)
    end
    return string.format("%dm", m)
end

function ns.text_length(str)
    return (strlenutf8 and strlenutf8(str)) or #str
end

-- Pipes start escape codes in WoW text, so show them literally.
function ns.escape_pipes(str)
    return (str:gsub("|", "||"))
end

local function get_spell_name(spellID)
    if C_Spell and C_Spell.GetSpellName then
        return C_Spell.GetSpellName(spellID)
    end
    return (GetSpellInfo(spellID))
end

local function get_spell_texture(spellID)
    if C_Spell and C_Spell.GetSpellTexture then
        return C_Spell.GetSpellTexture(spellID)
    end
    if GetSpellTexture then return GetSpellTexture(spellID) end
    return nil
end

local function get_spell_cooldown(spellID)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(spellID)
        if info then return info.startTime, info.duration end
        return nil
    end
    if GetSpellCooldown then
        local start, duration = GetSpellCooldown(spellID)
        return start, duration
    end
    return nil
end

-- Transmute recipe IDs seen on Forever. Used so detection does not depend on the
-- client language; the English name check covers anything not listed.
local KNOWN_TRANSMUTES = {
    [11479] = true, [11480] = true, [17187] = true, [17559] = true, [17560] = true,
    [17561] = true, [17562] = true, [17563] = true, [17564] = true, [17565] = true,
    [17566] = true, [25146] = true, [1317279] = true,
}

local function is_transmute_name(name)
    return type(name) == "string" and not is_secret(name) and name:find("^Transmut") ~= nil
end

local function is_transmute(id, name)
    return KNOWN_TRANSMUTES[id] == true or is_transmute_name(name)
end

-- "Transmute: Arcanite" -> "Arcanite" for short lists.
function ns.short_label(item)
    local name = item.name or "?"
    if item.transmute then
        return (name:gsub("^[^:]+:%s*", ""))
    end
    return name
end

local function short_name(ckey)
    local name, realm = ckey:match("^(.-)%-(.*)$")
    if name and realm == GetRealmName() then return name end
    return ckey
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

    s = setmetatable(acct.settings, { __index = ns.DEFAULTS })
    if type(rawget(s, "disabled")) ~= "table" then s.disabled = {} end
    if type(rawget(s, "cdIcons")) ~= "table" then s.cdIcons = {} end   -- [groupKey] = icon choice for that cooldown
    if type(rawget(s, "cdTexts")) ~= "table" then s.cdTexts = {} end   -- [groupKey] = reminder text for that cooldown

    mykey = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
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
    ns.prune_flags()
end

-- Dismissed and alerted entries only matter while they match a stored expiry.
function ns.prune_flags()
    local acct = ns.acct
    for _, t in ipairs({ acct.dismissed, acct.alerted, acct.warned }) do
        for k, expiry in pairs(t) do
            local ckey, key = k:match("^(.-)|(.*)$")
            local c = ckey and acct.chars[ckey]
            local e = c and type(c.cooldowns) == "table" and c.cooldowns[key]
            if not e or e.expiry ~= expiry then t[k] = nil end
        end
    end
end

local function flag_key(ckey, key) return ckey .. "|" .. key end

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
        print_msg(string.format("reminder text reset to \"%s\".", ns.DEFAULT_MESSAGE))
        ns.Preview()
        return true
    end
    local len = ns.text_length(text)
    if len > ns.MAX_MESSAGE_LENGTH then
        print_msg(string.format("that is %d characters. The limit is %d.", len, ns.MAX_MESSAGE_LENGTH))
        return false
    end
    s.message = text
    print_msg(string.format("reminder text set to \"%s\".", ns.escape_pipes(text)))
    ns.Preview()
    return true
end

function ns.get_scale()
    local n = s and tonumber(s.scale) or 1
    return math.min(ns.MAX_SCALE, math.max(ns.MIN_SCALE, n))
end

---------------------------------------------------------------------------
-- Cooldown records
---------------------------------------------------------------------------

local function sort_items(list)
    table.sort(list, function(a, b)
        if (a.char or "") ~= (b.char or "") then return (a.char or "") < (b.char or "") end
        local at, bt = a.transmute == true, b.transmute == true
        if at ~= bt then return at end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

-- True when a cooldown's name contains one of the comma separated parts in
-- the ignore setting (case does not matter).
function ns.is_ignored(name)
    local list = s and s.ignore
    if type(list) ~= "string" or list == "" or type(name) ~= "string" then return false end
    local lower = name:lower()
    for part in list:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$"):lower()
        if part ~= "" and lower:find(part, 1, true) then return true end
    end
    return false
end

-- Whether a cooldown is reminded about at all: ticked, not ignored, and
-- Dedicated Study only while tracking is on.
local function wanted(key, e)
    if s.disabled[key] or type(e.expiry) ~= "number" then return false end
    if key == DEDICATED_KEY and not s.dedicatedStudy then return false end
    return not ns.is_ignored(e.name or key)
end
ns.wanted = wanted

-- Every enabled cooldown for this character, ready or not.
function ns.own_items()
    local now = GetServerTime()
    local list = {}
    for key, e in pairs(me.cooldowns) do
        if wanted(key, e) then
            list[#list + 1] = {
                key = key,
                name = e.name or key,
                expiry = e.expiry,
                ready = e.expiry <= now,
                charKey = mykey,
                dismissed = ns.acct.dismissed[flag_key(mykey, key)] == e.expiry,
                icon = e.icon,
                recipeID = e.recipeID,
                itemID = e.itemID,
                spellID = e.spellID,
                transmute = e.transmute,
                count = e.count,
                duration = e.duration,
            }
        end
    end
    return sort_items(list)
end

function ns.ready_own()
    local list = {}
    for _, it in ipairs(ns.own_items()) do
        if it.ready and not it.dismissed then list[#list + 1] = it end
    end
    return list
end

-- Enabled cooldowns on the other characters.
function ns.alt_items()
    local now = GetServerTime()
    local list = {}
    for ckey, c in pairs(ns.acct.chars) do
        if ckey ~= mykey and type(c.cooldowns) == "table" then
            for key, e in pairs(c.cooldowns) do
                if wanted(key, e) then
                    list[#list + 1] = {
                        char = short_name(ckey),
                        charKey = ckey,
                        key = key,
                        name = e.name or key,
                        expiry = e.expiry,
                        ready = e.expiry <= now,
                        dismissed = ns.acct.dismissed[flag_key(ckey, key)] == e.expiry,
                        icon = e.icon,
                        transmute = e.transmute,
                        duration = e.duration,
                    }
                end
            end
        end
    end
    return sort_items(list)
end

function ns.ready_alts()
    local list = {}
    for _, it in ipairs(ns.alt_items()) do
        if it.ready and not it.dismissed then list[#list + 1] = it end
    end
    return list
end

-- Every cooldown name known on any character.
function ns.all_keys()
    local byKey = {}
    for _, c in pairs(ns.acct.chars) do
        if type(c.cooldowns) == "table" then
            for key, e in pairs(c.cooldowns) do
                local prev = byKey[key]
                if not prev or (e.count or 1) > (prev.count or 1) then
                    byKey[key] = { key = key, name = e.name or key, count = e.count or 1, transmute = e.transmute }
                end
            end
        end
    end
    local list = {}
    for _, it in pairs(byKey) do list[#list + 1] = it end
    sort_items(list)
    return list
end

local function time_label(expiry)
    return date("%a %I:%M %p", expiry)
end

-- One line per cooldown: "Arcanite: ready in 1d 9h" for this character,
-- "Arcanite (Rated): ready in 1d 9h" for alts.
local function status_line(it, now, withTime)
    local label = ns.short_label(it)
    if it.char then label = label .. " (" .. it.char .. ")" end
    if it.ready then return label .. ": ready" end
    local line = label .. ": ready in " .. ns.format_duration(it.expiry - now)
    if withTime then line = line .. " (" .. time_label(it.expiry) .. ")" end
    return line
end
ns.status_line = status_line

function ns.StatusLines()
    local lines = {}
    local now = GetServerTime()
    local own = ns.own_items()
    local alts = ns.alt_items()
    if #own == 0 and #alts == 0 then
        return { "No cooldowns recorded yet. Open your profession windows (Alchemy, Tailoring) once on each crafter to start tracking." }
    end
    for _, it in ipairs(own) do
        lines[#lines + 1] = status_line(it, now, true)
    end
    for i, it in ipairs(alts) do
        if i > 8 then
            lines[#lines + 1] = string.format("...and %d more on other characters.", #alts - 8)
            break
        end
        lines[#lines + 1] = status_line(it, now, false)
    end
    return lines
end

-- Every tracked timer in chat (minimap right-click and /tmr).
function ns.PrintStatus()
    for _, line in ipairs(ns.StatusLines()) do print_msg(line) end
end

function ns.set_cooldown(key, name, expiry, source, extra, quiet)
    local e = me.cooldowns[key] or {}
    e.name = name
    e.expiry = expiry
    if extra then
        for k, v in pairs(extra) do
            if v ~= nil and k ~= "estimated" then e[k] = v end
        end
    end
    me.cooldowns[key] = e
    ns.acct.dismissed[flag_key(mykey, key)] = nil
    ns.acct.alerted[flag_key(mykey, key)] = nil
    ns.schedule(expiry)
    ns.Update()
    if quiet then
        if ns.Options_Refresh then ns.Options_Refresh() end
        return
    end
    local note = ""
    if s.debug then
        note = " (" .. source .. ")"
    elseif extra and extra.estimated then
        note = " (estimated)"
    end
    print_msg(string.format("next %s ready in %s%s.",
        ns.short_label(e), ns.format_duration(expiry - GetServerTime()), note))
    if ns.Options_Refresh then ns.Options_Refresh() end
end

local scheduled = {}
function ns.schedule(expiry)
    local remaining = expiry - GetServerTime()
    if remaining > 0 and remaining < 86400 * 30 and not scheduled[expiry] then
        scheduled[expiry] = true
        C_Timer.After(remaining + 1, function()
            scheduled[expiry] = nil
            ns.Update()
        end)
    end
end

function ns.ClearOwn()
    wipe(me.cooldowns)
    wipe(me.recipes)
    me.transmutes = nil
    ns.prune_flags()
    ns.Update()
    if ns.Options_Refresh then ns.Options_Refresh() end
end

---------------------------------------------------------------------------
-- Reading cooldowns from the game (never in combat)
---------------------------------------------------------------------------

-- Returns an expiry timestamp (server time) and the full duration from a
-- spell's cooldown, or nil.
local function read_expiry(spellID)
    if InCombatLockdown() then return nil end
    local start, duration = get_spell_cooldown(spellID)
    if not start or not duration then return nil end
    if is_secret(start) or is_secret(duration) then return nil end
    if duration < MIN_REAL_COOLDOWN or start <= 0 then return nil end
    local remaining = (start + duration) - GetTime()
    if remaining <= 0 then return nil end
    return GetServerTime() + remaining, duration
end

local function recipe_cooldown_seconds(recipeID)
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown) then return nil end
    local ok, cd = pcall(C_TradeSkillUI.GetRecipeCooldown, recipeID)
    if not ok or type(cd) ~= "number" or is_secret(cd) then return nil end
    return cd
end

---------------------------------------------------------------------------
-- Grouping
-- A reading is { id, name, icon, transmute, remaining, duration }. Recipes
-- whose remaining time matches within GROUP_TOLERANCE share a cooldown (the
-- game reports identical values for them) and become one
-- group, keyed by its representative recipe (the lowest transmute ID, else the
-- lowest ID). Recipes that are ready keep the group they were last seen in.
---------------------------------------------------------------------------

local function apply_group(key, info, expiry, source, manual, quiet)
    local e = me.cooldowns[key]
    if manual or not e or math.abs(e.expiry - expiry) > TOLERANCE then
        ns.set_cooldown(key, info.name, expiry, source, info, quiet)
    else
        for k, v in pairs(info) do
            if v ~= nil then e[k] = v end
        end
    end
end

local function prune_groups()
    local used = {}
    for _, rec in pairs(me.recipes) do
        if rec.group then used[rec.group] = true end
    end
    for key in pairs(me.cooldowns) do
        if not used[key] and not key:find("^[is]:") then
            me.cooldowns[key] = nil
        end
    end
end

local function regroup(readings, source, manual, quiet)
    local now = GetServerTime()
    local oncd = {}
    for _, r in ipairs(readings) do
        local rec = me.recipes[r.id] or {}
        rec.name, rec.icon = r.name, r.icon or rec.icon
        rec.transmute = r.transmute or nil
        if r.output then rec.output, rec.outIcon = r.output, r.outIcon end
        if r.reagents then rec.reagents = r.reagents end
        if r.duration and r.duration >= MIN_REAL_COOLDOWN then rec.duration = r.duration end
        me.recipes[r.id] = rec
        if r.remaining then oncd[#oncd + 1] = r end
    end

    table.sort(oncd, function(x, y) return x.remaining < y.remaining end)
    local clusters = {}
    for _, r in ipairs(oncd) do
        local c = clusters[#clusters]
        if c and math.abs(r.remaining - c.base) <= GROUP_TOLERANCE then
            c.members[#c.members + 1] = r
        else
            clusters[#clusters + 1] = { base = r.remaining, members = { r } }
        end
    end

    for _, c in ipairs(clusters) do
        local rep, repT
        for _, r in ipairs(c.members) do
            if r.transmute and (not repT or r.id < repT.id) then repT = r end
            if not rep or r.id < rep.id then rep = r end
        end
        rep = repT or rep
        local key = "g:" .. rep.id
        for _, r in ipairs(c.members) do me.recipes[r.id].group = key end
        local old = me.cooldowns[key]
        local duration = me.recipes[rep.id].duration or (old and old.duration)
        apply_group(key, {
            name = rep.name,
            icon = rep.icon,
            recipeID = rep.id,
            count = #c.members,
            transmute = repT ~= nil,
            duration = duration,
        }, now + rep.remaining, source, manual, quiet)
    end

    prune_groups()
end

---------------------------------------------------------------------------
-- Casting
---------------------------------------------------------------------------

local function read_recipe(id, rec)
    local name = (rec and rec.name) or get_spell_name(id)
    local expiry, duration = read_expiry(id)
    return {
        id = id,
        name = name,
        icon = (rec and rec.icon) or get_spell_texture(id),
        transmute = (rec and rec.transmute) or is_transmute(id, name),
        remaining = expiry and (expiry - GetServerTime()) or nil,
        duration = duration,
    }
end

local function after_cast(spellID)
    if InCombatLockdown() then return end
    -- Re-read every recipe we know, so every group sharing the cooldown moves.
    local readings, castReading = {}, nil
    for id, rec in pairs(me.recipes) do
        local r = read_recipe(id, rec)
        readings[#readings + 1] = r
        if id == spellID then castReading = r end
    end
    if not castReading then
        castReading = read_recipe(spellID, nil)
        readings[#readings + 1] = castReading
    end
    if not castReading.name then return end

    if castReading.remaining then
        regroup(readings, "read from game", false)
        return
    end

    -- No readable cooldown: use the length seen last time, then the setting.
    for i = #readings, 1, -1 do
        if readings[i].id == spellID then table.remove(readings, i) end
    end
    regroup(readings, "read from game", false)
    local rec = me.recipes[spellID] or {}
    rec.name = castReading.name
    rec.icon = rec.icon or castReading.icon
    rec.transmute = castReading.transmute or nil
    me.recipes[spellID] = rec
    local key = rec.group or ("g:" .. spellID)
    rec.group = key
    local old = me.cooldowns[key]
    local duration = rec.duration or (old and old.duration)
    local source
    if duration then
        source = "using the last cooldown length seen"
    else
        duration = (s.hours or 36) * 3600
        source = string.format("fallback of %s hours, game gave no cooldown", s.hours or 36)
    end
    ns.set_cooldown(key, (old and old.name) or rec.name, GetServerTime() + duration, source, {
        icon = rec.icon,
        recipeID = (old and old.recipeID) or spellID,
        count = (old and old.count) or 1,
        transmute = (old and old.transmute) or rec.transmute,
        duration = old and old.duration,
        estimated = true,
    })
end

---------------------------------------------------------------------------
-- Item cooldowns
-- Some profession cooldowns belong to an item, not a recipe, so the profession
-- window never shows them. They are read from the item while it is in your bags.
---------------------------------------------------------------------------

local ITEM_COOLDOWNS = {
    [15846] = { name = "Salt Shaker", hours = 72 },   -- Leatherworking: Salt to Refined Deeprock Salt
}
ns.ITEM_COOLDOWNS = ITEM_COOLDOWNS

local function item_cooldown(itemID)
    local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if type(fn) ~= "function" then return nil end
    local ok, start, duration = pcall(fn, itemID)
    if not ok or type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if is_secret(start) or is_secret(duration) then return nil end
    if duration < MIN_REAL_COOLDOWN or start <= 0 then return nil end
    local remaining = (start + duration) - GetTime()
    if remaining <= 0 then return nil end
    return remaining, duration
end

local function has_item(itemID)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if type(fn) ~= "function" then return false end
    local ok, n = pcall(fn, itemID)
    return ok and type(n) == "number" and n > 0
end

-- The spell an item casts when used, so a cast can be matched to its item.
local function item_spell(itemID)
    local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if type(fn) ~= "function" then return nil end
    local ok, _, spellID = pcall(fn, itemID)
    if ok and type(spellID) == "number" then return spellID end
    return nil
end

-- Reads each tracked item in your bags. Quiet unless announce is set (after use).
function ns.check_items(announce)
    if not s or InCombatLockdown() then return end
    for itemID, info in pairs(ITEM_COOLDOWNS) do
        if has_item(itemID) then
            local key = "i:" .. itemID
            local e = me.cooldowns[key]
            local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or info.name
            local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
            local extra = { icon = icon, itemID = itemID, count = 1 }
            local remaining, duration = item_cooldown(itemID)
            if remaining then
                local expiry = GetServerTime() + remaining
                if not e or math.abs(e.expiry - expiry) > TOLERANCE then
                    extra.duration = duration
                    ns.set_cooldown(key, name, expiry, "read from the item", extra, not announce)
                end
            elseif announce then
                -- Just used, but the game gave no cooldown: use the known length.
                extra.estimated = true
                ns.set_cooldown(key, name, GetServerTime() + info.hours * 3600,
                    "known item cooldown, game gave none", extra)
            end
        end
    end
end

local function is_item_spell(spellID)
    for itemID in pairs(ITEM_COOLDOWNS) do
        if item_spell(itemID) == spellID then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Dedicated Study: a legacy perk with a 23 hour cooldown. Matched by its
-- English name the first time; after that by the spell ID seen.
---------------------------------------------------------------------------

local function track_dedicated(spellID, announce)
    if not s.dedicatedStudy then return end
    local expiry, duration = read_expiry(spellID)
    local extra = { icon = get_spell_texture(spellID), spellID = spellID, count = 1,
        duration = duration or DEDICATED_HOURS * 3600 }
    local e = me.cooldowns[DEDICATED_KEY]
    if expiry then
        if announce or not e or math.abs(e.expiry - expiry) > TOLERANCE then
            ns.set_cooldown(DEDICATED_KEY, get_spell_name(spellID) or DEDICATED_NAME, expiry,
                "read from game", extra, not announce)
        end
    elseif announce then
        extra.estimated = true
        ns.set_cooldown(DEDICATED_KEY, get_spell_name(spellID) or DEDICATED_NAME,
            GetServerTime() + DEDICATED_HOURS * 3600, "known 23 hour cooldown, game gave none", extra)
    end
end
ns.track_dedicated = track_dedicated

local function is_dedicated(spellID, name)
    return spellID == me.dedicatedID or name == DEDICATED_NAME
end

---------------------------------------------------------------------------
-- Cleanup: recipes of a profession this character dropped.
---------------------------------------------------------------------------

function ns.CleanupRecipes(manual)
    local ui = C_TradeSkillUI
    local removed = 0
    if ui and ui.IsRecipeProfessionLearned then
        for id in pairs(me.recipes) do
            local ok, learned = pcall(ui.IsRecipeProfessionLearned, id)
            if ok and learned == false then
                me.recipes[id] = nil
                removed = removed + 1
            end
        end
    end
    if removed > 0 then
        prune_groups()
        ns.prune_flags()
        ns.Update()
        if ns.Options_Refresh then ns.Options_Refresh() end
    end
    if manual then
        print_msg(removed > 0 and string.format("removed %d recipes from professions you dropped.", removed)
            or "nothing to clean up on this character.")
    end
    return removed
end

local function on_cast(spellID)
    local name = get_spell_name(spellID)
    if s.debug then
        print_msg(string.format("cast: %s (%s)", tostring(name), tostring(spellID)))
    end
    if ns.OnCraftCast then ns.OnCraftCast(spellID) end
    if s.dedicatedStudy and is_dedicated(spellID, name) then
        me.dedicatedID = spellID
        C_Timer.After(1.5, function() track_dedicated(spellID, true) end)
        return
    end
    if is_item_spell(spellID) then
        C_Timer.After(1.5, function() ns.check_items(true) end)
        return
    end
    if me.recipes[spellID] or is_transmute(spellID, name) then
        -- Give the game a moment to apply the cooldown before reading it.
        C_Timer.After(1.5, function() after_cast(spellID) end)
    end
end

---------------------------------------------------------------------------
-- Professions
-- Which of this character's professions have cooldowns, and when each one's
-- window was last read. Shown on the Timers page so nothing is left unread.
---------------------------------------------------------------------------

-- Skill lines with cooldowns: Alchemy (transmutes), Tailoring (Mooncloth and
-- other cloth) and Leatherworking (the Salt Shaker, an item in your bags).
ns.COOLDOWN_PROFESSIONS = { [171] = "recipes", [197] = "recipes", [165] = "item" }
ns.SALT_SHAKER = 15846

-- Reads this character's two main professions into me.profs[name].
function ns.read_professions()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return end
    local ok, first, second = pcall(GetProfessions)
    if not ok then return end
    me.profs = me.profs or {}
    local seen = {}
    for _, index in ipairs({ first or false, second or false }) do
        if index then
            local okInfo, name, icon, _, _, _, _, skillLine = pcall(GetProfessionInfo, index)
            if okInfo and type(name) == "string" and not is_secret(name) then
                seen[name] = true
                local p = me.profs[name] or {}
                p.icon, p.skillLine = icon, skillLine
                me.profs[name] = p
            end
        end
    end
    for name in pairs(me.profs) do
        if not seen[name] then me.profs[name] = nil end
    end
end

-- Name and skill line of the profession window that is open, or nil.
local function open_profession()
    local ui = C_TradeSkillUI
    if not (ui and ui.GetBaseProfessionInfo) then return nil end
    local ok, info = pcall(ui.GetBaseProfessionInfo)
    if not ok or type(info) ~= "table" then return nil end
    local profs = me.profs or {}
    for _, name in ipairs({ info.professionName, info.parentProfessionName }) do
        if type(name) == "string" and not is_secret(name) and profs[name] then return name, profs[name].skillLine end
    end
    local name = info.parentProfessionName or info.professionName
    if type(name) ~= "string" or is_secret(name) or name == "" then return nil end
    return name, info.parentProfessionID or info.professionID
end
ns.open_profession = open_profession

-- This character's professions that have cooldowns (or ever showed one), for
-- the Timers page: { name, icon, skillLine, item, scanned }, sorted by name.
function ns.ProfessionStatus()
    local list = {}
    for name, p in pairs(me.profs or {}) do
        local kind = ns.COOLDOWN_PROFESSIONS[p.skillLine]
        if kind or p.hasCooldowns then
            list[#list + 1] = { name = name, icon = p.icon, skillLine = p.skillLine,
                item = kind == "item", scanned = p.scanned }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- "Open your Alchemy and Tailoring windows once" for this character, or a
-- general line when it has no profession with cooldowns.
function ns.OpenHint()
    local names = {}
    for _, p in ipairs(ns.ProfessionStatus()) do
        if not p.item then names[#names + 1] = p.name end
    end
    if #names == 0 then return "Open the window of a profession with cooldowns (Alchemy, Tailoring) once" end
    if #names == 1 then return "Open your " .. names[1] .. " window once" end
    return "Open your " .. table.concat(names, " and ") .. " windows once"
end

-- Opens a profession's window from the Timers page. Returns true if the game took it.
function ns.OpenProfessionWindow(skillLine)
    if InCombatLockdown() or not skillLine then return false end
    local ui = C_TradeSkillUI
    if not (ui and ui.OpenTradeSkill) then return false end
    local ok, opened = pcall(ui.OpenTradeSkill, skillLine)
    return ok and opened ~= false
end

---------------------------------------------------------------------------
-- Profession window scan
-- Picks up cooldowns that started before install. Needs the profession window
-- open, and only scans your own professions.
---------------------------------------------------------------------------

local last_scan = 0
local scan_queued = false

local function flag(fn)
    if type(fn) ~= "function" then return false end
    local ok, v = pcall(fn)
    return ok and v and true or false
end

local function viewing_someone_else()
    local ui = C_TradeSkillUI
    if ui and (flag(ui.IsTradeSkillLinked) or flag(ui.IsTradeSkillGuild)
        or flag(ui.IsNPCCrafting) or flag(ui.IsTradeSkillGuildMember)) then
        return true
    end
    return flag(_G.IsTradeSkillLinked) or flag(_G.IsTradeSkillGuild)
end

-- Every recipe ID in the open profession window, or nil. GetAllRecipeIDs comes
-- first; GetFilteredRecipeIDs, which Blizzard's own profession window uses, is
-- the backup.
function ns.recipe_ids()
    local ui = C_TradeSkillUI
    if not ui then return nil end
    for _, fn in ipairs({ ui.GetAllRecipeIDs, ui.GetFilteredRecipeIDs }) do
        if type(fn) == "function" then
            local ok, ids = pcall(fn)
            if ok and type(ids) == "table" and #ids > 0 then return ids end
        end
    end
    return nil
end

-- Readings for each transmute recipe and each recipe currently on cooldown.
local function collect()
    local results = {}

    local ids = ns.recipe_ids()
    if ids and C_TradeSkillUI.GetRecipeInfo then
        for _, id in ipairs(ids) do
            local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
            if okInfo and type(info) == "table" and type(info.name) == "string" and not is_secret(info.name)
                and info.learned ~= false then
                local viaRecipe = recipe_cooldown_seconds(id)
                local viaSpell, duration
                local expiry, dur = read_expiry(id)
                if expiry then viaSpell, duration = expiry - GetServerTime(), dur end
                local remaining = viaRecipe
                if not remaining or remaining <= 0 then remaining = viaSpell end
                if not remaining or remaining <= 0 then remaining = nil end
                local transmute = is_transmute(id, info.name)
                if transmute or remaining then
                    results[#results + 1] = {
                        id = id, name = info.name, icon = info.icon, transmute = transmute,
                        remaining = remaining, duration = duration,
                        viaRecipe = viaRecipe, viaSpell = viaSpell,
                    }
                    local d = ns.recipe_details and ns.recipe_details(id)
                    if d then
                        local r = results[#results]
                        r.output, r.outIcon, r.reagents = d.output, d.outIcon, d.reagents
                    end
                end
            end
        end
    end

    return results
end

function ns.scan(manual)
    if not s then return end
    if InCombatLockdown() then
        if manual then print_msg("can't scan in combat.") end
        return
    end
    if viewing_someone_else() then
        if manual then print_msg("that is someone else's profession, so it was not scanned.") end
        return
    end
    if not manual and (GetTime() - last_scan) < AUTO_SCAN_THROTTLE then return end
    last_scan = GetTime()

    local results = collect()

    local profName, skillLine = open_profession()
    if profName then
        me.profs = me.profs or {}
        local p = me.profs[profName] or { skillLine = skillLine }
        p.scanned = GetServerTime()
        for _, r in ipairs(results) do
            if r.remaining then p.hasCooldowns = true end
        end
        me.profs[profName] = p
    end

    if manual then
        if #results == 0 then
            if #ns.alt_items() > 0 then
                print_msg("no profession cooldowns found on this character. /tmr alts lists your other characters.")
            else
                print_msg("no profession cooldowns found. Open the window of a profession with cooldowns (Alchemy, Tailoring) first.")
            end
            return
        end
        print_msg(string.format("scan found %d recipes:", #results))
        for _, r in ipairs(results) do
            if s.debug then
                print_msg(string.format("  %s (%s): recipe cooldown=%s, spell cooldown=%s",
                    r.name, tostring(r.id), tostring(r.viaRecipe), tostring(r.viaSpell)))
            else
                local suffix = ""
                if r.remaining then
                    suffix = " - " .. ns.format_duration(r.remaining)
                elseif r.transmute then
                    suffix = " - ready"
                end
                print_msg("  " .. r.name .. suffix)
            end
        end
    end

    local names, anyCooldown = {}, false
    for _, r in ipairs(results) do
        if r.transmute then names[#names + 1] = r.name end
        if r.remaining then anyCooldown = true end
    end
    if #names > 0 then
        table.sort(names)
        me.transmutes = names
    end

    -- Scans only list what was found; /tmr whatsnext reports the next cooldown.
    regroup(results, "scanned from profession window", manual, true)
    ns.CleanupRecipes(false)

    if manual and not anyCooldown then
        print_msg("nothing is on cooldown, or the game gave no readable cooldown.")
    end
    if ns.Options_Refresh then ns.Options_Refresh() end
end

local function queue_scan()
    if scan_queued then return end
    scan_queued = true
    C_Timer.After(1, function()
        scan_queued = false
        ns.scan(false)
    end)
end

---------------------------------------------------------------------------
-- Alerts, snooze, dismiss
---------------------------------------------------------------------------

local SOUND_CHOICES = {
    { key = "none", name = "None" },
    { key = "alarm", name = "Alarm bell", kit = "ALARM_CLOCK_WARNING_3" },
    { key = "alarm2", name = "Alarm clock", kit = "ALARM_CLOCK_WARNING_2" },
    { key = "raid", name = "Raid warning", kit = "RAID_WARNING" },
    { key = "ready", name = "Ready check", kit = "READY_CHECK" },
    { key = "quest", name = "Quest complete", kit = "IG_QUEST_LIST_COMPLETE" },
    { key = "toast", name = "Toast", kit = "UI_BNET_TOAST" },
    { key = "ping", name = "Map ping", kit = "MAP_PING" },
    { key = "whisper", name = "Whisper", kit = "TELL_MESSAGE" },
}

-- Only sounds this client actually has.
function ns.available_sounds()
    local list = {}
    for _, c in ipairs(SOUND_CHOICES) do
        if not c.kit or (SOUNDKIT and SOUNDKIT[c.kit]) then
            list[#list + 1] = c
        end
    end
    return list
end

function ns.play_sound(key)
    for _, c in ipairs(SOUND_CHOICES) do
        if c.key == key and c.kit and SOUNDKIT and SOUNDKIT[c.kit] then
            PlaySound(SOUNDKIT[c.kit], "Master")
            return
        end
    end
end

local function alert(own, alts)
    ns.lastAlert = GetServerTime()
    if s.sound ~= "none" then ns.play_sound(s.sound) end
    if s.chat then
        local names = {}
        for _, it in ipairs(own) do names[#names + 1] = ns.short_label(it) end
        for _, it in ipairs(alts) do names[#names + 1] = it.char .. " (" .. ns.short_label(it) .. ")" end
        print_msg(L["ready: %s"]:format(table.concat(names, ", ")))
    end
end

function ns.Dismiss()
    for _, it in ipairs(ns.ready_own()) do
        ns.acct.dismissed[flag_key(mykey, it.key)] = it.expiry
    end
    for _, it in ipairs(ns.ready_alts()) do
        ns.acct.dismissed[flag_key(it.charKey, it.key)] = it.expiry
    end
    ns.snoozeUntil, ns.acct.snoozeUntil = nil, nil
    ns.previewUntil = nil
    ns.Update()
end

-- Snoozes for the given minutes, or the snooze setting.
function ns.Snooze(minutes)
    minutes = minutes or s.snoozeMinutes
    if not minutes or minutes <= 0 then
        ns.Dismiss()
        return
    end
    -- Saved, so a snooze lasts through a reload or relog.
    ns.snoozeUntil = GetServerTime() + minutes * 60
    ns.acct.snoozeUntil = ns.snoozeUntil
    ns.previewUntil = nil
    -- After a snooze the ready cooldowns alert again.
    for _, it in ipairs(ns.ready_own()) do ns.acct.alerted[flag_key(mykey, it.key)] = nil end
    for _, it in ipairs(ns.ready_alts()) do ns.acct.alerted[flag_key(it.charKey, it.key)] = nil end
    ns.lastAlert = nil
    ns.Update()
    C_Timer.After(minutes * 60 + 1, ns.Update)
    print_msg(string.format("snoozed for %s.", minutes == 60 and "1 hour" or (minutes .. " minutes")))
end

-- Stops reminding about one cooldown group (from the Shift-right-click menu).
function ns.StopReminding(key, name)
    s.disabled[key] = true
    ns.Update()
    if ns.Options_Refresh then ns.Options_Refresh() end
    print_msg(string.format("no more reminders for %s. Turn it back on with its checkbox on the Timers page of /tmr options.", name))
end

-- One line: what is ready now, or the next cooldown to finish.
function ns.WhatsNext()
    local now = GetServerTime()
    local function pick(items)
        local ready, nextItem = {}, nil
        for _, it in ipairs(items) do
            if it.ready then
                ready[#ready + 1] = it
            elseif not nextItem or it.expiry < nextItem.expiry then
                nextItem = it
            end
        end
        return ready, nextItem
    end
    local function label(it)
        local l = ns.short_label(it)
        if it.char then l = l .. " (" .. it.char .. ")" end
        return l
    end

    -- This character first; if it has nothing, look at the alts.
    local items = ns.own_items()
    if #items == 0 then items = ns.alt_items() end
    local ready, nextItem = pick(items)
    if #ready > 0 then
        local names = {}
        for _, it in ipairs(ready) do names[#names + 1] = label(it) end
        print_msg("ready now: " .. table.concat(names, ", ") .. ".")
    elseif nextItem then
        print_msg(string.format("next: %s in %s (%s).", label(nextItem),
            ns.format_duration(nextItem.expiry - now), time_label(nextItem.expiry)))
    else
        print_msg("nothing recorded yet. Open your profession windows (Alchemy, Tailoring) once on each crafter.")
    end
end

function ns.OpenProfession()
    if InCombatLockdown() then return false end
    local id
    for _, it in ipairs(ns.ready_own()) do
        if it.recipeID then id = it.recipeID; break end
    end
    if not id then
        for _, it in ipairs(ns.own_items()) do
            if it.transmute and it.recipeID then id = it.recipeID; break end
        end
    end
    if not id then return false end
    if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
        return (pcall(C_TradeSkillUI.OpenRecipe, id))
    end
    return false
end

---------------------------------------------------------------------------
-- Deciding what to show
---------------------------------------------------------------------------

local function allowed_now()
    if s.hideCombat and InCombatLockdown() then return false end
    if s.hideInstance and IsInInstance() then return false end
    if s.hideGroup and IsInGroup() then return false end
    return true
end

local function set_popup(state)
    ns.lastState = state
    if ns.Popup_Set then ns.Popup_Set(state) end
end

-- What the preview shows: "single" (your real reminder, or a sample), "several"
-- (three cooldowns) or "alts" (yours plus two alts).
ns.PREVIEW_CHOICES = {
    { key = "single", name = "One reminder" },
    { key = "several", name = "Several cooldowns" },
    { key = "alts", name = "With alts" },
}

local SAMPLES = { "Transmute: Arcanite", "Transmute: Iron to Gold", "Transmute: Mithril to Truesilver" }

function ns.preview_state(mode)
    local own = ns.ready_own()
    local alts = {}
    local one = ns.previewItem
    if one then
        own = { { key = one.key, name = one.name, icon = one.icon, transmute = one.transmute, fake = true } }
    elseif mode == "several" or mode == "alts" then
        own = {}
        local n = mode == "several" and #SAMPLES or 1
        for i = 1, n do
            own[i] = { key = "sample" .. i, name = SAMPLES[i], transmute = true, sample = true }
        end
        if mode == "alts" then
            alts = {
                { key = "sample2", name = SAMPLES[2], transmute = true, char = "Alchemist", sample = true },
                { key = "sample3", name = SAMPLES[3], transmute = true, char = "Bankalt", sample = true },
            }
        end
    elseif #own == 0 then
        own = { { key = "preview", name = "Transmutes", transmute = true, fake = true } }
    end
    return { own = own, alts = alts, preview = true }
end

function ns.Preview(item)
    if not s then return end
    ns.previewItem = item
    ns.previewUntil = GetTime() + PREVIEW_SECONDS
    C_Timer.After(PREVIEW_SECONDS + 0.5, ns.Update)
    ns.Update()
end

-- Heads-up: one chat line when a cooldown gets within the chosen time of
-- ready. Only for cooldowns seen outside that window or known to be long, so a
-- short cooldown doesn't warn on every cast.
local armed = {}
local function early_warnings()
    local w = tonumber(s.earlyWarn) or 0
    if w <= 0 then return end
    local now = GetServerTime()
    local names = {}
    local lists = { ns.own_items() }
    if s.remindAlts then lists[2] = ns.alt_items() end
    for _, list in ipairs(lists) do
        for _, it in ipairs(list) do
            local k = flag_key(it.charKey, it.key)
            local left = it.expiry - now
            if left > w then
                armed[k] = it.expiry
            elseif left > 0 and ns.acct.warned[k] ~= it.expiry
                and (armed[k] == it.expiry or (it.duration and it.duration > w * 2)) then
                ns.acct.warned[k] = it.expiry
                local label = ns.short_label(it)
                if it.char then label = label .. " (" .. it.char .. ")" end
                names[#names + 1] = L["%s in %s"]:format(label, ns.format_duration(left))
            end
        end
    end
    if #names > 0 then print_msg(L["heads-up: %s"]:format(table.concat(names, ", "))) end
end
ns.early_warnings = early_warnings

-- Ready cooldowns and the next one to finish, on every character.
local function overview()
    local now = GetServerTime()
    local items = ns.own_items()
    if s.remindAlts then
        for _, it in ipairs(ns.alt_items()) do items[#items + 1] = it end
    end
    local ready, nextItem = {}, nil
    for _, it in ipairs(items) do
        if it.ready then
            ready[#ready + 1] = it
        elseif not nextItem or it.expiry < nextItem.expiry then
            nextItem = it
        end
    end
    return ready, nextItem, now, #items
end

local function char_label(it)
    local l = ns.short_label(it)
    if it.char then l = l .. " (" .. it.char .. ")" end
    return l
end

-- "2 ready: Arcanite, Iron to Gold (Bob). Next: Mooncloth in 3h 10m." or nil.
function ns.SummaryLine()
    local ready, nextItem, now, total = overview()
    if total == 0 then return nil end
    local parts = {}
    if #ready > 0 then
        local names = {}
        for _, it in ipairs(ready) do names[#names + 1] = char_label(it) end
        parts[#parts + 1] = L["%d ready: %s."]:format(#ready, ns.short_list(names, 4))
    end
    if nextItem then
        parts[#parts + 1] = L["Next: %s in %s."]:format(char_label(nextItem), ns.format_duration(nextItem.expiry - now))
    end
    return table.concat(parts, " ")
end

-- Short text for broker bars: "2 ready, next 3h 10m".
function ns.BrokerText()
    local ready, nextItem, now = overview()
    local wait = nextItem and ns.format_duration(nextItem.expiry - now)
    if #ready > 0 and wait then
        return L["%d ready"]:format(#ready) .. ", " .. L["next %s"]:format(wait)
    elseif #ready > 0 then
        return L["%d ready"]:format(#ready)
    elseif wait then
        return L["Next %s"]:format(wait)
    end
    return L["No cooldowns"]
end

function ns.Update()
    if not s then return end
    if ns.Broker_Update then ns.Broker_Update() end
    if ns.Panel_Update then ns.Panel_Update() end
    early_warnings()
    if ns.previewUntil and GetTime() >= ns.previewUntil then ns.previewUntil, ns.previewItem = nil, nil end

    -- In combat with hiding on, do the minimum and stop.
    if s.hideCombat and InCombatLockdown() then
        set_popup(nil)
        return
    end

    if ns.previewUntil then
        set_popup(ns.preview_state(ns.previewMode))
        return
    end

    local now = GetServerTime()
    local own = ns.ready_own()
    -- The group picked in the menu goes first.
    if ns.focusKey then
        for i, it in ipairs(own) do
            if it.key == ns.focusKey then
                table.insert(own, 1, table.remove(own, i))
                break
            end
        end
    end
    local alts = s.remindAlts and ns.ready_alts() or {}
    local snoozed = ns.snoozeUntil and now < ns.snoozeUntil
    if ns.snoozeUntil and not snoozed then ns.snoozeUntil, ns.acct.snoozeUntil = nil, nil end

    local show = (#own > 0 or #alts > 0) and allowed_now() and not snoozed
    if not show then
        set_popup(nil)
        return
    end

    -- Each cooldown alerts once, even across reloads and characters.
    local need = false
    for _, list in ipairs({ own, alts }) do
        for _, it in ipairs(list) do
            local k = flag_key(it.charKey or mykey, it.key)
            if ns.acct.alerted[k] ~= it.expiry then
                ns.acct.alerted[k] = it.expiry
                need = true
            end
        end
    end
    -- After a reload the repeat timer starts again from now.
    if not need and not ns.lastAlert then ns.lastAlert = now end
    if s.repeatMinutes > 0 and ns.lastAlert and (now - ns.lastAlert) >= s.repeatMinutes * 60 then
        need = true
    end
    if need then alert(own, alts) end

    set_popup({ own = own, alts = alts, altOnly = #own == 0 })
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")

events:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_LOGIN" then
        init_db()
        ns.Popup_Create()

        local ok, err = pcall(ns.Options_Create)
        if not ok then print_msg("the Options > AddOns entry failed to load: " .. tostring(err)) end
        ok, err = pcall(ns.Minimap_Create)
        if not ok then print_msg("minimap button failed to load: " .. tostring(err)) end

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

        for _, c in pairs(ns.acct.chars) do
            for _, e in pairs(c.cooldowns or {}) do
                if type(e.expiry) == "number" then ns.schedule(e.expiry) end
            end
        end
        -- A snooze from before the reload still holds.
        local snooze = ns.acct.snoozeUntil
        if type(snooze) == "number" and snooze > GetServerTime() then
            ns.snoozeUntil = snooze
            C_Timer.After(snooze - GetServerTime() + 1, ns.Update)
        else
            ns.acct.snoozeUntil = nil
        end
        C_Timer.NewTicker(CHECK_INTERVAL, ns.Update)
        ns.Update()
        ns.Welcome()
        C_Timer.After(5, ns.check_items)
        if me.dedicatedID then
            C_Timer.After(5, function() track_dedicated(me.dedicatedID, false) end)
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
        on_cast(spellID)

    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        if event == "TRADE_SKILL_SHOW" then
            ns.tradeOpen = true
            if ns.Settings_Behind then ns.Settings_Behind(true) end
        end
        queue_scan()

    elseif event == "TRADE_SKILL_CLOSE" then
        ns.OnTradeSkillClosed()

    elseif event == "SKILL_LINES_CHANGED" then
        if not InCombatLockdown() then pcall(ns.read_professions) end

    else
        -- PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_ENTERING_WORLD, ZONE_CHANGED_NEW_AREA, GROUP_ROSTER_UPDATE
        ns.Update()
    end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

-- First run: one short message saying how to start. Players upgrading from an
-- earlier version already have cooldowns saved and see nothing.
function ns.Welcome()
    local acct = ns.acct
    if acct.welcomed then return end
    acct.welcomed = true
    for _, c in pairs(acct.chars) do
        if type(c.cooldowns) == "table" and next(c.cooldowns) then return end
    end
    C_Timer.After(5, function()
        for _, c in pairs(acct.chars) do
            if type(c.cooldowns) == "table" and next(c.cooldowns) then return end
        end
        print_msg("thanks for installing! Open your profession windows (Alchemy, Tailoring) once on each crafter so the addon can read your cooldowns. "
            .. "A reminder then pops up when one is ready, on any of your characters.")
        print_msg("/tmr shows your cooldowns, /tmr test previews the reminder, /tmr options opens the settings.")
    end)
end

local function find_char(query)
    query = query:lower()
    for ckey in pairs(ns.acct.chars) do
        if ckey:lower() == query or short_name(ckey):lower() == query then return ckey end
    end
    return nil
end

SLASH_TRANSMUTEREMINDER1 = "/tmr"
SlashCmdList["TRANSMUTEREMINDER"] = function(input)
    if not s then return end
    local cmd, arg = (input or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    arg = arg:match("^%s*(.-)%s*$")

    if cmd == "test" then
        ns.Preview()
    elseif cmd == "options" or cmd == "config" then
        if ns.OpenOptions then ns.OpenOptions() end
    elseif cmd == "scan" then
        ns.scan(true)
    elseif cmd == "whatsnext" or cmd == "next" then
        ns.WhatsNext()
    elseif cmd == "summary" then
        print_msg(ns.SummaryLine() or "nothing recorded yet.")
    elseif cmd == "reset" then
        s.point = nil
        ns.Popup_ResetPosition()
        print_msg("position reset.")
    elseif cmd == "clear" then
        ns.ClearOwn()
        print_msg("stored cooldowns cleared for this character.")
    elseif cmd == "lock" or cmd == "unlock" then
        s.locked = (cmd == "lock")
        print_msg(s.locked and "position locked." or "position unlocked. Drag the reminder to move it.")
    elseif cmd == "minimap" then
        s.minimapHide = not s.minimapHide
        if ns.Minimap_Update then ns.Minimap_Update() end
        print_msg(s.minimapHide and "minimap button hidden." or "minimap button shown.")
    elseif cmd == "message" then
        if arg == "" then
            print_msg(string.format("reminder text is \"%s\". Use /tmr message <text> to change it, or /tmr message default to reset.",
                ns.escape_pipes(ns.get_message())))
        else
            ns.set_message(arg)
        end
    elseif cmd == "scale" then
        if arg == "" then
            print_msg(string.format("reminder size is %.1f. Use /tmr scale <%s to %s> to change it, or /tmr scale default to reset.",
                ns.get_scale(), ns.MIN_SCALE, ns.MAX_SCALE))
        elseif arg:lower() == "default" then
            s.scale = nil
            ns.Popup_ApplyScale()
            ns.Preview()
            print_msg("reminder size reset to 1.0.")
        else
            local n = tonumber(arg)
            if n and n >= ns.MIN_SCALE and n <= ns.MAX_SCALE then
                s.scale = n
                ns.Popup_ApplyScale()
                ns.Preview()
                print_msg(string.format("reminder size set to %.1f.", n))
            else
                print_msg(string.format("usage: /tmr scale <number from %s to %s>", ns.MIN_SCALE, ns.MAX_SCALE))
            end
        end
    elseif cmd == "hours" then
        local hours = tonumber(arg)
        if hours and hours > 0 then
            s.hours = hours
            print_msg(string.format("manual cooldown set to %s hours.", hours))
        else
            print_msg("usage: /tmr hours <number>")
        end
    elseif cmd == "alts" then
        local alts = ns.alt_items()
        if #alts == 0 then
            print_msg("no cooldowns recorded on other characters yet.")
        else
            local now = GetServerTime()
            for _, it in ipairs(alts) do
                print_msg("  " .. status_line(it, now, false))
            end
        end
    elseif cmd == "forget" then
        local ckey = find_char(arg)
        if arg == "" then
            print_msg("usage: /tmr forget <character name>")
        elseif not ckey then
            print_msg("no saved character matches that name. Use /tmr alts to see who is saved.")
        elseif ckey == mykey then
            print_msg("that is this character. Use /tmr clear instead.")
        else
            ns.acct.chars[ckey] = nil
            ns.prune_flags()
            ns.Update()
            print_msg(short_name(ckey) .. " forgotten.")
        end
    elseif cmd == "debug" then
        if arg == "on" then
            s.debug = true
            print_msg("debug on: every cast you make is printed with its spell ID.")
        elseif arg == "off" then
            s.debug = false
            print_msg("debug off.")
        else
            print_msg("debug state:")
            for key, e in pairs(me.cooldowns) do
                print_msg(string.format("  %s (%s): expiry=%s duration=%s recipes=%s transmute=%s",
                    key, tostring(e.name), tostring(e.expiry), tostring(e.duration),
                    tostring(e.count), tostring(e.transmute)))
            end
            print_msg("  C_TradeSkillUI present: " .. tostring(C_TradeSkillUI ~= nil))
            print_msg("  issecretvalue present: " .. tostring(issecretvalue ~= nil))
            print_msg("  tip: open your profession window and run /tmr scan to see what the game reports.")
        end
    else
        ns.PrintStatus()
        print_msg("commands: /tmr options, test, scan, whatsnext, summary, reset, clear, lock, unlock, minimap, message <text>, scale <n>, hours <n>, alts, forget <name>, debug [on|off]")
    end
end
