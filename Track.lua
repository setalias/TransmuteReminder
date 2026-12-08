-- TransmuteReminder: cooldown tracking.
--
-- Cooldown records and lists, reading cooldowns from the game, grouping
-- recipes that share a timer, casts, item cooldowns (Salt Shaker), Dedicated
-- Study, this character's professions and the profession window scan.
-- Nothing here reads the game while you are in combat.

local _, ns = ...
local print_msg = ns.print
local flag_key, is_secret, short_name = ns.flag_key, ns.is_secret, ns.short_name
local DEDICATED_KEY = ns.DEDICATED_KEY
local MIN_REAL_COOLDOWN = 120  -- seconds; shorter spell cooldowns are treated as global cooldowns
local AUTO_SCAN_THROTTLE = 10  -- seconds between automatic profession scans
local TOLERANCE = 90           -- seconds; smaller changes to a cooldown are not announced again
local GROUP_TOLERANCE = 3      -- seconds; recipes sharing a cooldown report identical times
local DEDICATED_NAME = "Dedicated Study"   -- legacy perk with a 23 hour cooldown
local DEDICATED_HOURS = 23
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
ns.time_label = time_label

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

function ns.on_cast(spellID)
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

function ns.queue_scan()
    if scan_queued then return end
    scan_queued = true
    C_Timer.After(1, function()
        scan_queued = false
        ns.scan(false)
    end)
end

