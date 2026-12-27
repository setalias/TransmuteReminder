-- TransmuteReminder: cooldown tracking.
--
-- Cooldown records and lists, reading cooldowns from the game, grouping
-- recipes that share a timer, casts, item cooldowns (Salt Shaker), Dedicated
-- Study, other long cooldowns, your own cooldowns, this character's professions and the profession window scan.
-- Nothing here reads the game while you are in combat.

local _, ns = ...
local L = ns.L
local print_msg = ns.print
local flag_key, is_secret, short_name = ns.flag_key, ns.is_secret, ns.short_name
local DEDICATED_KEY = ns.DEDICATED_KEY
local MIN_REAL_COOLDOWN = 120  -- seconds; shorter spell cooldowns are treated as global cooldowns
local AUTO_SCAN_THROTTLE = 10  -- seconds between automatic profession scans
local TOLERANCE = 90           -- seconds; smaller changes to a cooldown are not announced again
local GROUP_TOLERANCE = 3      -- seconds; recipes sharing a cooldown report identical times
local DEDICATED_NAME = "Dedicated Study"   -- legacy perk with a 23 hour cooldown
local DEDICATED_HOURS = 23
local custom_spell -- defined with your own cooldowns below
local s, me, mykey -- settings, this character's record, its key (set at login)
ns.OnInit(function() s, me, mykey = ns.s, ns.me, ns.mykey end)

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

-- The transmutes that share the long cooldown (Arcanite, the elemental ones,
-- Legionite). Iron to Gold and Mithril to Truesilver have short timers of their own.
local SHARED_TRANSMUTES = {
    [17187] = true, [17559] = true, [17560] = true, [17561] = true, [17562] = true, [17563] = true,
    [17564] = true, [17565] = true, [17566] = true, [1317279] = true,
}

-- Other recipes known to have a cooldown, by recipe ID, with its length in
-- hours. A recipe that is ready reports no cooldown, so without this list one
-- that was ready when its window was first read would never be tracked.
local KNOWN_COOLDOWNS = {
    [18560] = { item = 14342, hours = 92 },   -- Mooncloth
}

-- The known cooldown of a recipe, by its ID or by the item it makes, or nil.
local function known_cooldown(id, output)
    if KNOWN_COOLDOWNS[id] then return KNOWN_COOLDOWNS[id] end
    if not output then return nil end
    for _, k in pairs(KNOWN_COOLDOWNS) do
        if k.item == output then return k end
    end
    return nil
end

local function is_transmute_name(name)
    return type(name) == "string" and not is_secret(name) and name:find("^Transmut") ~= nil
end

local function is_transmute(id, name)
    return KNOWN_TRANSMUTES[id] == true or is_transmute_name(name)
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

-- One cooldown can end up recorded twice for a character, for example
-- Mooncloth found as a long cooldown when it was cast before the Tailoring
-- window was ever read, and again as a recipe once it was. A list never names
-- the same cooldown twice: per character, entries with the same name are one,
-- and the recipe, item or your own entry wins over a "long cooldown" find,
-- then the newest time.
local function better(a, b)
    if (a.long and true or false) ~= (b.long and true or false) then return not a.long end
    return (a.expiry or 0) > (b.expiry or 0)
end

function ns.merge_twins(list, ownerField)
    ownerField = ownerField or "charKey"
    local keep, out = {}, {}
    for _, it in ipairs(list) do
        local id = tostring(it[ownerField] or "") .. "\031" .. tostring(it.name or it.key or ""):lower()
        local prev = keep[id]
        if not prev then
            keep[id] = it
            out[#out + 1] = it
        elseif better(it, prev) then
            for i, v in ipairs(out) do
                if v == prev then out[i] = it break end
            end
            keep[id] = it
        end
    end
    return out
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
    if e.long and not s.longCooldowns then return false end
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
                long = e.long,
            }
        end
    end
    return sort_items(ns.merge_twins(list))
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
                        long = e.long,
                    }
                end
            end
        end
    end
    return sort_items(ns.merge_twins(list))
end

-- Ready cooldowns of your other characters, leaving out dismissed ones and
-- ones snoozed from another character (those only come back on their owner).
function ns.ready_alts()
    local list = {}
    for _, it in ipairs(ns.alt_items()) do
        if it.ready and not it.dismissed
            and ns.acct.altSnoozed[flag_key(it.charKey, it.key)] ~= it.expiry then
            list[#list + 1] = it
        end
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
    if it.ready then return L["%s: ready"]:format(label) end
    local line = L["%s: ready in %s"]:format(label, ns.format_duration(it.expiry - now))
    if withTime then line = line .. " (" .. time_label(it.expiry) .. ")" end
    return line
end
ns.status_line = status_line

-- A status line for chat, with what the cooldown is worth at its end. Tooltips
-- use the plain line: they have their own lines about that.
function ns.chat_line(it, now, withTime)
    local line, worth = status_line(it, now, withTime), ns.ItemWorthText(it)
    return worth and line .. " - " .. worth or line
end
ns.time_label = time_label

-- One line per tracked timer. make (optional) writes a line: status_line unless
-- given.
function ns.StatusLines(make)
    make = make or status_line
    local lines = {}
    local now = GetServerTime()
    local own = ns.own_items()
    local alts = ns.alt_items()
    if #own == 0 and #alts == 0 then
        return { L["No cooldowns recorded yet. Open your profession windows (Alchemy, Tailoring) once on each crafter to start tracking."] }
    end
    for _, it in ipairs(own) do
        lines[#lines + 1] = make(it, now, true)
    end
    for i, it in ipairs(alts) do
        if i > 8 then
            lines[#lines + 1] = L["...and %d more on other characters."]:format(#alts - 8)
            break
        end
        lines[#lines + 1] = make(it, now, false)
    end
    return lines
end

-- Every tracked timer in chat (minimap right-click and /tmr).
function ns.PrintStatus()
    for _, line in ipairs(ns.StatusLines(ns.chat_line)) do print_msg(line) end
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
    if ns.Guild_Changed then ns.Guild_Changed(key) end
    if quiet then
        if ns.Options_Refresh then ns.Options_Refresh() end
        return
    end
    -- No chat line for a new cooldown: the reminder, panel and /tmr show it.
    -- Debug mode still says where the time came from.
    if s.debug then
        print_msg(L["next %s ready in %s%s."]:format(ns.short_label(e),
            ns.format_duration(expiry - GetServerTime()), " (" .. L[source] .. ")"))
    end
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

-- The game keeps cooldown starts in 32-bit milliseconds, so a cooldown that
-- began before the PC's timer wrapped comes back with a start about 49.7 days
-- in the future ("next Arcanite ready in 50d 0h"). Take the wrap back out.
local WRAP = 2 ^ 32 / 1000
local function unwrap_start(start)
    if start > GetTime() + 86400 then start = start - WRAP end
    return start
end

-- Seconds left from a start and a duration, or nil when it is over or makes
-- no sense (more left than the whole cooldown).
local function time_left(start, duration)
    local remaining = (unwrap_start(start) + duration) - GetTime()
    if remaining <= 0 or remaining > duration + 60 then return nil end
    return remaining
end

-- Returns an expiry timestamp (server time) and the full duration from a
-- spell's cooldown, or nil.
local function read_expiry(spellID)
    if InCombatLockdown() then return nil end
    local start, duration = get_spell_cooldown(spellID)
    if not start or not duration then return nil end
    if is_secret(start) or is_secret(duration) then return nil end
    if duration < MIN_REAL_COOLDOWN or start <= 0 then return nil end
    local remaining = time_left(start, duration)
    if not remaining then return nil end
    return GetServerTime() + remaining, duration
end

-- True only when the game clearly says a cooldown is over: readable, out of
-- combat, and nothing longer than a global cooldown running.
local function is_over(start, duration)
    if InCombatLockdown() or start == nil or duration == nil then return false end
    if is_secret(start) or is_secret(duration) then return false end
    return start <= 0 or duration < MIN_REAL_COOLDOWN or time_left(start, duration) == nil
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

-- A spell first found as a "long cooldown" (cast before its profession
-- window was read, or before it was added as your own cooldown) is dropped
-- once the addon knows what it really is, so it is not tracked twice.
local function drop_long_twin(spellID)
    if type(me.longSpells) == "table" then me.longSpells[spellID] = nil end
    me.cooldowns["s:" .. spellID] = nil
end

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
        if key:find("^g:") and not used[key] then
            me.cooldowns[key] = nil
        end
    end
end

-- The shared transmute timer when it is ready and was never tracked (every
-- transmute was ready the first time Alchemy was opened): ready now, as one entry.
local function add_ready_shared(readings, source)
    local rep, members = nil, {}
    for _, r in ipairs(readings) do
        if SHARED_TRANSMUTES[r.id] then
            local rec = me.recipes[r.id]
            if r.remaining or custom_spell(r.id) or (rec.group and me.cooldowns[rec.group]) then return end
            members[#members + 1] = rec
            if not rep or r.id < rep.id then rep = r end
        end
    end
    if not rep then return end
    local key = "g:" .. rep.id
    for _, rec in ipairs(members) do rec.group = key end
    local rec = me.recipes[rep.id]
    ns.set_cooldown(key, rec.name, GetServerTime(), source, {
        icon = rec.icon, recipeID = rep.id, count = #members, transmute = true, duration = rec.duration,
    }, true)
end

local function regroup(readings, source, manual, quiet)
    local now = GetServerTime()
    local oncd = {}
    for _, r in ipairs(readings) do
        local rec = me.recipes[r.id] or {}
        rec.name, rec.icon = r.name, r.icon or rec.icon
        rec.transmute = r.transmute or nil
        if r.output then rec.output, rec.outIcon, rec.outCount = r.output, r.outIcon, r.outCount end
        if r.reagents then rec.reagents = r.reagents end
        rec.skillLine = r.skillLine or rec.skillLine
        if r.duration and r.duration >= MIN_REAL_COOLDOWN then rec.duration = r.duration end
        me.recipes[r.id] = rec
        drop_long_twin(r.id)
        if r.remaining then oncd[#oncd + 1] = r end
        -- A known cooldown that is ready and was never tracked: ready now.
        if r.known and not r.remaining and not (rec.group and me.cooldowns[rec.group]) then
            local key = "g:" .. r.id
            rec.group = key
            rec.duration = rec.duration or r.known.hours * 3600
            ns.set_cooldown(key, r.name, now, source, {
                icon = rec.icon, recipeID = r.id, count = 1, transmute = false, duration = rec.duration,
            }, true)
        end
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

    if quiet then add_ready_shared(readings, source) end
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
    local known = known_cooldown(spellID)
    local duration = rec.duration or (old and old.duration) or (known and known.hours * 3600)
    local source
    if duration then
        source = "using the last cooldown length seen"
    else
        duration = (s.hours or 36) * 3600
        source = L["fallback of %s hours, game gave no cooldown"]:format(s.hours or 36)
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
    [15846] = { name = "Salt Shaker", hours = 72, skillLine = 165 },   -- Leatherworking: Salt to Refined Deeprock Salt
    [17716] = { name = "Snowmaster 9000", hours = 24 }, -- Engineering: one snowball a day
}
ns.ITEM_COOLDOWNS = ITEM_COOLDOWNS

-- Seconds left and the full length, or nil. The third value is true when the
-- game clearly says the item is ready.
local function item_cooldown(itemID)
    local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if type(fn) ~= "function" then return nil end
    local ok, start, duration = pcall(fn, itemID)
    if not ok or type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if is_over(start, duration) then return nil, nil, true end
    if is_secret(start) or is_secret(duration) then return nil end
    if duration < MIN_REAL_COOLDOWN or start <= 0 then return nil end
    local remaining = time_left(start, duration)
    if not remaining then return nil end
    return remaining, duration
end

local function has_item(itemID)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if type(fn) ~= "function" then return false end
    local ok, n = pcall(fn, itemID)
    return ok and type(n) == "number" and n > 0
end

-- True when this character has the profession with this skill line.
local function has_profession(skillLine)
    for _, p in pairs(me.profs or {}) do
        if p.skillLine == skillLine then return true end
    end
    return false
end

-- The spell an item casts when used, so a cast can be matched to its item.
local function item_spell(itemID)
    local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if type(fn) ~= "function" then return nil end
    local ok, _, spellID = pcall(fn, itemID)
    if ok and type(spellID) == "number" then return spellID end
    return nil
end
ns.item_spell = item_spell

-- Every item to read: { [itemID] = { key, name, hours, long } }. The known
-- list, long cooldowns found in your bags (while that option is on) and your
-- own item IDs from the Timers page. Your own entries can share one timer.
local function items_to_read()
    local list = {}
    for itemID, info in pairs(ITEM_COOLDOWNS) do
        list[itemID] = { key = "i:" .. itemID, name = info.name, hours = info.hours, skillLine = info.skillLine }
    end
    if s.longCooldowns and type(me.longItems) == "table" then
        for itemID, hours in pairs(me.longItems) do
            if not list[itemID] then list[itemID] = { key = "i:" .. itemID, hours = hours, long = true } end
        end
    end
    for _, c in ipairs(ns.custom_list()) do
        if c.kind == "item" then
            for _, id in ipairs(c.ids) do
                list[id] = { key = ns.custom_key(c), name = c.name, custom = true }
            end
        end
    end
    return list
end

-- Reads each tracked item in your bags. Quiet unless announce is set (after
-- use). usedSpell is the spell just cast: only its item gets the known length
-- when the game reports no cooldown.
function ns.check_items(announce, usedSpell)
    if not s or InCombatLockdown() then return end
    for itemID, info in pairs(items_to_read()) do
        if info.custom and type(me.longItems) == "table" and me.longItems[itemID] then
            -- Found as a long cooldown before you added it yourself.
            me.longItems[itemID] = nil
            local old = me.cooldowns["i:" .. itemID]
            if old and old.long then me.cooldowns["i:" .. itemID] = nil end
        end
        -- A Salt Shaker still in the bags of someone who dropped Leatherworking
        -- is left alone, even while it cools down. Using it proves the profession.
        local dropped = info.skillLine and not has_profession(info.skillLine)
            and not (usedSpell and item_spell(itemID) == usedSpell)
        if has_item(itemID) and not dropped then
            local key = info.key
            local e = me.cooldowns[key]
            local name = (info.custom and info.name)
                or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
                or info.name or L["item %d"]:format(itemID)
            local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
            local extra = { icon = icon, itemID = itemID, count = 1, long = info.long or nil,
                custom = info.custom or nil }
            local remaining, duration, ready = item_cooldown(itemID)
            if remaining then
                local expiry = GetServerTime() + remaining
                if not e or math.abs(e.expiry - expiry) > TOLERANCE then
                    extra.duration = duration
                    ns.set_cooldown(key, name, expiry, "read from the item", extra, not announce)
                end
            elseif ready and not e and not announce
                and (info.custom or info.skillLine) then
                -- Never tracked and ready: an item you added, or the Salt Shaker
                -- on a leatherworker. Other items wait for their first use.
                ns.set_cooldown(key, name, GetServerTime(), "read from the item", extra, true)
            elseif announce and info.hours and usedSpell and item_spell(itemID) == usedSpell then
                -- Just used, but the game gave no cooldown: use the known length.
                extra.estimated = true
                ns.set_cooldown(key, name, GetServerTime() + info.hours * 3600,
                    "known item cooldown, game gave none", extra)
            end
        end
    end
end

local function is_item_spell(spellID)
    for itemID in pairs(items_to_read()) do
        if item_spell(itemID) == spellID then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Other long cooldowns: any spell you cast or item in your bags with a
-- cooldown of 20 hours or more (Mage's Study, a daily item). Found when you
-- use it, then read like the known ones. Off with s.longCooldowns.
---------------------------------------------------------------------------

local LONG_COOLDOWN = 20 * 3600

-- Looks through your bags for items cooling down for 20 hours or more and
-- remembers them in me.longItems, then reads them.
function ns.find_long_items(announce)
    if not s or not s.longCooldowns or InCombatLockdown() then return end
    local cont = C_Container
    if not (cont and cont.GetContainerNumSlots and cont.GetContainerItemID and cont.GetContainerItemCooldown) then return end
    me.longItems = me.longItems or {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local okN, slots = pcall(cont.GetContainerNumSlots, bag)
        for slot = 1, (okN and type(slots) == "number") and slots or 0 do
            local okID, itemID = pcall(cont.GetContainerItemID, bag, slot)
            if okID and type(itemID) == "number" and not ITEM_COOLDOWNS[itemID] and not me.longItems[itemID] then
                local ok, start, duration = pcall(cont.GetContainerItemCooldown, bag, slot)
                if ok and type(start) == "number" and type(duration) == "number"
                    and not is_secret(start) and not is_secret(duration)
                    and start > 0 and duration >= LONG_COOLDOWN then
                    me.longItems[itemID] = math.floor(duration / 3600 + 0.5)
                end
            end
        end
    end
    ns.check_items(announce)
end

-- After a cast nothing else claimed: a spell with a 20 hour or longer
-- cooldown is remembered in me.longSpells and tracked from now on.
local function track_long_spell(spellID, announce)
    local expiry, duration = read_expiry(spellID)
    if not expiry or not duration or duration < LONG_COOLDOWN then return false end
    me.longSpells = me.longSpells or {}
    me.longSpells[spellID] = true
    local key = "s:" .. spellID
    local e = me.cooldowns[key]
    if announce or not e or math.abs(e.expiry - expiry) > TOLERANCE then
        ns.set_cooldown(key, get_spell_name(spellID) or L["spell %d"]:format(spellID), expiry, "read from game",
            { icon = get_spell_texture(spellID), spellID = spellID, count = 1, duration = duration, long = true },
            not announce)
    end
    return true
end

-- At login: re-reads the long spells found before (quiet).
function ns.read_long_spells()
    if not s.longCooldowns or type(me.longSpells) ~= "table" then return end
    for spellID in pairs(me.longSpells) do
        if me.recipes[spellID] or spellID == me.dedicatedID then
            drop_long_twin(spellID)
        else
            track_long_spell(spellID, false)
        end
    end
end

---------------------------------------------------------------------------
-- Your own cooldowns: spell or item IDs added on the Timers page, saved
-- account-wide in s.custom = { { kind = "spell"|"item", ids = { ... }, name } }.
-- Several IDs in one entry share one timer.
---------------------------------------------------------------------------

function ns.custom_list()
    return type(s.custom) == "table" and s.custom or {}
end

function ns.custom_key(c)
    return (c.kind == "item" and "ci:" or "cs:") .. tostring(c.ids[1])
end

-- The entry a spell ID belongs to, or nil.
function custom_spell(spellID)
    for _, c in ipairs(ns.custom_list()) do
        if c.kind == "spell" then
            for _, id in ipairs(c.ids) do if id == spellID then return c end end
        end
    end
    return nil
end

local function knows_spell(spellID)
    if not (C_SpellBook and C_SpellBook.IsSpellKnown) then return false end
    local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
    return ok and not is_secret(known) and known == true
end

local function add_ready_custom(c, spellID)
    ns.set_cooldown(ns.custom_key(c), c.name or get_spell_name(spellID) or L["spell %d"]:format(spellID),
        GetServerTime(), "read from game",
        { icon = get_spell_texture(spellID), spellID = spellID, count = 1, custom = true }, true)
end

local function track_custom_spell(c, spellID, announce)
    drop_long_twin(spellID)
    local key = ns.custom_key(c)
    local e = me.cooldowns[key]
    local expiry, duration = read_expiry(spellID)
    if not expiry then
        -- Never tracked and ready, on a character that knows the spell.
        if not e and not announce and knows_spell(spellID) and is_over(get_spell_cooldown(spellID)) then
            add_ready_custom(c, spellID)
        end
        return
    end
    if announce or not e or math.abs(e.expiry - expiry) > TOLERANCE then
        ns.set_cooldown(key, c.name or get_spell_name(spellID) or L["spell %d"]:format(spellID), expiry, "read from game",
            { icon = get_spell_texture(spellID), spellID = spellID, count = 1, duration = duration, custom = true },
            not announce)
    end
end

-- At login: reads each of your own spells this character knows (quiet).
function ns.read_custom_spells()
    for _, c in ipairs(ns.custom_list()) do
        if c.kind == "spell" then
            for _, id in ipairs(c.ids) do track_custom_spell(c, id, false) end
        end
    end
end

-- Parses "123, 456" into { 123, 456 }; nil when any part is not a number.
function ns.parse_ids(text)
    local ids = {}
    for part in tostring(text or ""):gmatch("[^,%s]+") do
        local n = tonumber(part)
        if not n or n <= 0 or n ~= math.floor(n) then return nil end
        ids[#ids + 1] = n
    end
    return #ids > 0 and ids or nil
end

-- Adds your own cooldown from the text typed on the Timers page. Returns
-- true, or false and the reason.
function ns.AddCustom(kind, text)
    local ids = ns.parse_ids(text)
    if not ids then return false, L["type one or more numbers, separated by commas."] end
    local name
    for _, id in ipairs(ids) do
        local found
        if kind == "spell" then
            found = get_spell_name(id)
        else
            found = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id))
                or (C_Item and C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(id) and L["item %d"]:format(id))
        end
        if type(found) ~= "string" or is_secret(found) then
            return false, (kind == "spell" and L["the game doesn't know spell %d."] or L["the game doesn't know item %d."]):format(id)
        end
        name = name or found
    end
    for _, c in ipairs(ns.custom_list()) do
        for _, have in ipairs(c.ids) do
            for _, id in ipairs(ids) do
                if c.kind == kind and have == id then
                    return false, (kind == "spell" and L["spell %d is already on the list."] or L["item %d is already on the list."]):format(id)
                end
            end
        end
    end
    if type(rawget(s, "custom")) ~= "table" then s.custom = {} end
    local c = { kind = kind, ids = ids, name = name }
    table.insert(s.custom, c)
    if kind == "item" then ns.check_items(false) else ns.read_custom_spells() end
    ns.Update()
    return true
end

-- Removes your own cooldown number i and its timer on every character.
function ns.RemoveCustom(i)
    local c = ns.custom_list()[i]
    if not c then return end
    local key = ns.custom_key(c)
    table.remove(s.custom, i)
    for _, ch in pairs(ns.acct.chars) do
        if type(ch.cooldowns) == "table" then ch.cooldowns[key] = nil end
    end
    ns.prune_flags()
    ns.Update()
end

---------------------------------------------------------------------------
-- Dedicated Study: a legacy perk with a 23 hour cooldown. Matched by its
-- English name the first time; after that by the spell ID seen.
---------------------------------------------------------------------------

local function track_dedicated(spellID, announce)
    if not s.dedicatedStudy then return end
    drop_long_twin(spellID)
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
        if removed == 1 then
            print_msg(L["removed 1 recipe from a profession you dropped."])
        else
            print_msg(removed > 0 and L["removed %d recipes from professions you dropped."]:format(removed)
                or L["nothing to clean up on this character."])
        end
    end
    return removed
end

function ns.on_cast(spellID)
    local name = get_spell_name(spellID)
    if s.debug then
        print_msg(L["cast: %s (%s)"]:format(tostring(name), tostring(spellID)))
    end
    if ns.OnCraftCast then ns.OnCraftCast(spellID) end
    if s.dedicatedStudy and is_dedicated(spellID, name) then
        me.dedicatedID = spellID
        C_Timer.After(1.5, function() track_dedicated(spellID, true) end)
        return
    end
    local custom = custom_spell(spellID)
    if custom then
        C_Timer.After(1.5, function() track_custom_spell(custom, spellID, true) end)
        return
    end
    if is_item_spell(spellID) then
        C_Timer.After(1.5, function() ns.check_items(true, spellID) end)
        return
    end
    if me.recipes[spellID] or is_transmute(spellID, name) or known_cooldown(spellID) then
        -- Give the game a moment to apply the cooldown before reading it.
        C_Timer.After(1.5, function() after_cast(spellID) end)
        return
    end
    -- Anything else: a spell or bag item with a cooldown of 20 hours or more.
    if s.longCooldowns then
        C_Timer.After(1.5, function()
            if InCombatLockdown() then return end
            if not track_long_spell(spellID, true) then ns.find_long_items(true) end
        end)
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

-- Reads this character's two main professions into me.profs[name]. Returns
-- true when the game answered in full.
function ns.read_professions()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return false end
    local ok, first, second = pcall(GetProfessions)
    if not ok then return false end
    me.profs = me.profs or {}
    local seen, complete = {}, true
    for _, index in ipairs({ first or false, second or false }) do
        if index then
            local okInfo, name, icon, _, _, _, _, skillLine = pcall(GetProfessionInfo, index)
            if not okInfo or type(name) ~= "string" or is_secret(name) or type(skillLine) ~= "number" then
                complete = false
            else
                seen[name] = true
                local p = me.profs[name] or {}
                p.icon, p.skillLine = icon, skillLine
                me.profs[name] = p
            end
        end
    end
    if not complete then return false end
    for name in pairs(me.profs) do
        if not seen[name] then me.profs[name] = nil end
    end
    return true
end

-- The profession a recipe belongs to, or nil when it can't be told. rec is
-- its saved record, if there is one.
local function recipe_profession(id, rec)
    if rec and rec.skillLine then return rec.skillLine end
    if KNOWN_TRANSMUTES[id] or (rec and rec.transmute) then return 171 end
    return known_cooldown(id) and 197 or nil
end

-- The profession a saved cooldown belongs to, or nil when it can't be told.
-- recipes is the saved recipes of the same character.
local function profession_of(key, e, recipes)
    if e.transmute then return 171 end
    local id = e.recipeID or e.spellID
    if id then return recipe_profession(id, type(recipes) == "table" and recipes[id] or nil) end
    local item = ITEM_COOLDOWNS[tonumber(key:match("^i:(%d+)$"))]
    return item and item.skillLine
end

---------------------------------------------------------------------------
-- Dropped professions: their timers go, on this character and on others.
---------------------------------------------------------------------------

local DROP_CONFIRM = 10   -- seconds between the two looks before anything is cleared
local DROP_RETRY = 30     -- seconds until the next try when in combat

-- Clears a character's cooldowns and recipes of professions it doesn't have.
-- With dryRun it only looks. Returns true when there are any.
local function clear_dropped(c, dryRun)
    local has = {}
    for _, p in pairs(c.profs or {}) do
        if p.skillLine then has[p.skillLine] = true end
    end
    local lost, lostRecipes = {}, {}
    for key, e in pairs(c.cooldowns or {}) do
        local line = profession_of(key, e, c.recipes)
        if line and not has[line] then lost[#lost + 1] = key end
    end
    for id, rec in pairs(c.recipes or {}) do
        local line = recipe_profession(id, rec)
        if line and not has[line] then lostRecipes[#lostRecipes + 1] = id end
    end
    local any = #lost > 0 or #lostRecipes > 0
    if dryRun or not any then return any end
    for _, key in ipairs(lost) do
        c.cooldowns[key] = nil
        if type(c.picks) == "table" then c.picks[key] = nil end
    end
    for _, id in ipairs(lostRecipes) do c.recipes[id] = nil end
    if not has[171] then c.transmutes = nil end
    return true
end

local function after_clearing()
    ns.prune_flags()
    ns.Update()
    if ns.Options_Refresh then ns.Options_Refresh() end
end

-- This character. The game can report no professions for a moment while it
-- loads, so a profession has to be missing twice, DROP_CONFIRM apart.
local drop_check_queued = false
local function queue_drop_check(delay, confirmed)
    if drop_check_queued then return end
    drop_check_queued = true
    C_Timer.After(delay, function()
        drop_check_queued = false
        ns.CheckDropped(confirmed)
    end)
end

function ns.CheckDropped(confirmed)
    if InCombatLockdown() then return queue_drop_check(DROP_RETRY) end
    if not ns.read_professions() or not clear_dropped(me, true) then return end
    if not confirmed then return queue_drop_check(DROP_CONFIRM, true) end
    clear_dropped(me)
    after_clearing()
end

-- Your other characters, from the professions they had when last played. One
-- saved with no professions at all waits until you play it, because that can
-- also mean the game had not reported them yet. So does a record from 2.7.0 or
-- older, which characters with the same first name shared.
function ns.ClearDroppedAlts()
    local lastNames = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()
    local cleared = false
    for ckey, c in pairs(ns.acct.chars) do
        local shared = lastNames and not ckey:match("^%S+ [^%-]+%-")
        if ckey ~= mykey and not shared and type(c.profs) == "table" and next(c.profs) then
            cleared = clear_dropped(c) or cleared
        end
    end
    if cleared then after_clearing() end
end

-- Up to 2.7.0 every character with the same first name shared one record.
-- This character takes over the cooldowns that can be its own: those of a
-- profession it has, and others when the class fits. The rest stays for the
-- characters they belong to. Runs at login and again when the game reports
-- the professions late.
function ns.adopt_old_record()
    local acct, oldKey = ns.acct, ns.oldKey
    if not oldKey or oldKey == mykey then return end
    local old = acct.chars[oldKey]
    if type(old) ~= "table" then return end
    local cooldowns = type(old.cooldowns) == "table" and old.cooldowns or {}
    local recipes = type(old.recipes) == "table" and old.recipes or {}
    local sameClass = old.class == nil or old.class == me.class
    local moved = {}
    for key, e in pairs(cooldowns) do
        local line = profession_of(key, e, recipes)
        if (line and has_profession(line)) or (not line and sameClass) then moved[key] = e end
    end
    for key, e in pairs(moved) do
        cooldowns[key] = nil
        if not me.cooldowns[key] then
            me.cooldowns[key] = e
            for _, flags in ipairs({ acct.dismissed, acct.alerted, acct.warned, acct.altSnoozed }) do
                flags[flag_key(mykey, key)] = flags[flag_key(oldKey, key)]
            end
        end
        if type(old.picks) == "table" and me.picks[key] == nil then me.picks[key] = old.picks[key] end
    end
    for id, rec in pairs(recipes) do
        if rec.group and moved[rec.group] then
            me.recipes[id] = me.recipes[id] or rec
            recipes[id] = nil
        end
    end
    -- When each profession window was last read, so it isn't asked for again.
    for name, p in pairs(type(old.profs) == "table" and old.profs or {}) do
        local mineToo = me.profs and me.profs[name]
        if mineToo and not mineToo.scanned then
            mineToo.scanned, mineToo.hasCooldowns = p.scanned, mineToo.hasCooldowns or p.hasCooldowns
        end
    end
    if sameClass then
        me.longSpells = me.longSpells or old.longSpells
        me.longItems = me.longItems or old.longItems
        me.dedicatedID = me.dedicatedID or old.dedicatedID
    end
    if next(cooldowns) == nil then acct.chars[oldKey] = nil end
    ns.prune_flags()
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
    if #names == 0 then return L["Open the window of a profession with cooldowns (Alchemy, Tailoring) once"] end
    if #names == 1 then return L["Open your %s window once"]:format(names[1]) end
    return L["Open your %s windows once"]:format(table.concat(names, L[" and "]))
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

-- True when a spell is already tracked as a long cooldown or as your own.
local function tracked_elsewhere(id)
    return custom_spell(id) ~= nil or (s.longCooldowns and me.cooldowns["s:" .. id] ~= nil)
end

-- Readings for each transmute recipe, each recipe known to have a cooldown and
-- each recipe currently on cooldown.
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
                local d = ns.recipe_details and ns.recipe_details(id)
                local known = known_cooldown(id, d and d.output)
                -- A recipe you added by its ID: ready and never tracked.
                local own = not remaining and custom_spell(id)
                if own and not me.cooldowns[ns.custom_key(own)] then add_ready_custom(own, id) end
                if known and not remaining and tracked_elsewhere(id) then known = nil end
                if transmute or remaining or known then
                    results[#results + 1] = {
                        id = id, name = info.name, icon = info.icon, transmute = transmute,
                        remaining = remaining, duration = duration,
                        viaRecipe = viaRecipe, viaSpell = viaSpell, known = known,
                    }
                    if d then
                        local r = results[#results]
                        r.output, r.outIcon, r.outCount, r.reagents = d.output, d.outIcon, d.outCount, d.reagents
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
        if manual then print_msg(L["can't scan in combat."]) end
        return
    end
    if viewing_someone_else() then
        if manual then print_msg(L["that is someone else's profession, so it was not scanned."]) end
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
        -- Only one of the two main professions says which profession a recipe
        -- belongs to (read_professions gave it an icon). Others, like Cooking, can't be told apart when dropped.
        if p.icon then
            for _, r in ipairs(results) do r.skillLine = p.skillLine end
        end
    end

    if manual then
        if #results == 0 then
            if #ns.alt_items() > 0 then
                print_msg(L["no profession cooldowns found on this character. /tmr alts lists your other characters."])
            else
                print_msg(L["no profession cooldowns found. Open the window of a profession with cooldowns (Alchemy, Tailoring) first."])
            end
            return
        end
        print_msg(#results == 1 and L["scan found 1 recipe:"] or L["scan found %d recipes:"]:format(#results))
        for _, r in ipairs(results) do
            if s.debug then
                print_msg(string.format("  %s (%s): recipe cooldown=%s, spell cooldown=%s",
                    r.name, tostring(r.id), tostring(r.viaRecipe), tostring(r.viaSpell)))
            else
                local suffix = ""
                if r.remaining then
                    suffix = " - " .. ns.format_duration(r.remaining)
                elseif r.transmute or r.known then
                    suffix = " - " .. L["ready"]
                end
                local worth = ns.WorthText(r)
                if worth then suffix = suffix .. " - " .. worth end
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
        print_msg(L["nothing is on cooldown, or the game gave no readable cooldown."])
    end
    if ns.Options_Refresh then ns.Options_Refresh() end
end

function ns.queue_scan()
    if scan_queued then return end
    scan_queued = true
    C_Timer.After(1, function()
        scan_queued = false
        ns.scan(false)
    end)
end

