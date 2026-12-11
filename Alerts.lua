-- TransmuteReminder: alerts and deciding what shows.
--
-- Sounds, dismiss and snooze, the preview, heads-up lines, the summary and
-- broker text, and ns.Update(), which decides whether the reminder shows and
-- hands the state to Popup.lua to draw.

local _, ns = ...
local L = ns.L
local print_msg = ns.print
local flag_key = ns.flag_key
local PREVIEW_SECONDS = 10
local s, mykey -- settings and this character's key (set at login)
ns.OnInit(function() s, mykey = ns.s, ns.mykey end)

---------------------------------------------------------------------------
-- Alerts, snooze, dismiss
---------------------------------------------------------------------------

local SOUND_CHOICES = {
    { key = "none", name = L["None"] },
    { key = "alarm", name = L["Alarm bell"], kit = "ALARM_CLOCK_WARNING_3" },
    { key = "alarm2", name = L["Alarm clock"], kit = "ALARM_CLOCK_WARNING_2" },
    { key = "raid", name = L["Raid warning"], kit = "RAID_WARNING" },
    { key = "ready", name = L["Ready check"], kit = "READY_CHECK" },
    { key = "quest", name = L["Quest complete"], kit = "IG_QUEST_LIST_COMPLETE" },
    { key = "toast", name = L["Toast"], kit = "UI_BNET_TOAST" },
    { key = "ping", name = L["Map ping"], kit = "MAP_PING" },
    { key = "whisper", name = L["Whisper"], kit = "TELL_MESSAGE" },
    { key = "custom", name = L["Custom sound"] },   -- s.soundFile: a game sound file ID or a file path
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

-- Plays the custom sound: a number is a game sound file ID, anything else a
-- file path such as Interface\AddOns\MySounds\ready.ogg. Returns true when
-- the game will play it.
function ns.play_custom_sound()
    local file = s.soundFile
    if type(file) ~= "string" or file == "" or type(PlaySoundFile) ~= "function" then return false end
    local id = tonumber(file)
    local ok, willPlay = pcall(PlaySoundFile, id or file, "Master")
    return ok and willPlay and true or false
end

function ns.play_sound(key)
    if key == "custom" then return ns.play_custom_sound() end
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
    ns.snoozeUntil, ns.acct.snoozeUntil, ns.acct.snoozeChar = nil, nil, nil
    ns.previewUntil = nil
    ns.Update()
end

-- Snoozes for the given minutes, or the snooze setting. Your own ready
-- cooldowns snooze for that long on this character. Ready cooldowns of your
-- other characters go quiet on every character but their own, until they are
-- used: logging into the character that owns one brings its reminder back.
function ns.Snooze(minutes)
    minutes = minutes or s.snoozeMinutes
    if not minutes or minutes <= 0 then
        ns.Dismiss()
        return
    end
    ns.previewUntil = nil
    local own, alts = ns.ready_own(), s.remindAlts and ns.ready_alts() or {}
    local owners = {}
    for _, it in ipairs(alts) do
        ns.acct.altSnoozed[flag_key(it.charKey, it.key)] = it.expiry
        owners[it.char] = true
    end
    local timed = #own > 0 or #alts == 0
    if timed then
        -- Saved for this character, so a snooze lasts through a reload or relog.
        ns.snoozeUntil = GetServerTime() + minutes * 60
        ns.acct.snoozeUntil, ns.acct.snoozeChar = ns.snoozeUntil, mykey
        -- After a snooze the ready cooldowns alert again.
        for _, it in ipairs(own) do ns.acct.alerted[flag_key(mykey, it.key)] = nil end
        C_Timer.After(minutes * 60 + 1, ns.Update)
    end
    ns.lastAlert = nil
    ns.Update()
    local names = {}
    for name in pairs(owners) do names[#names + 1] = name end
    table.sort(names)
    if timed then
        print_msg(L["snoozed for %s."]:format(minutes == 60 and L["1 hour"] or L["%d minutes"]:format(minutes)))
    end
    if #names > 0 then
        print_msg((#names == 1 and L["%s's cooldown snoozed until you log into that character."]
            or L["%s's cooldowns snoozed until you log into those characters."]):format(table.concat(names, ", ")))
    end
end

-- Stops reminding about one cooldown group (from the Shift-right-click menu).
function ns.StopReminding(key, name)
    s.disabled[key] = true
    ns.Update()
    if ns.Options_Refresh then ns.Options_Refresh() end
    print_msg(L["no more reminders for %s. Turn it back on with its checkbox on the Timers page of /tmr options."]:format(name))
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
        print_msg(L["ready now: %s."]:format(table.concat(names, ", ")))
    elseif nextItem then
        print_msg(L["next: %s in %s (%s)."]:format(label(nextItem),
            ns.format_duration(nextItem.expiry - now), ns.time_label(nextItem.expiry)))
    else
        print_msg(L["nothing recorded yet. Open your profession windows (Alchemy, Tailoring) once on each crafter."])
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
    { key = "single", name = L["One reminder"] },
    { key = "several", name = L["Several cooldowns"] },
    { key = "alts", name = L["With alts"] },
}

local SAMPLES = { L["Transmute: Arcanite"], L["Transmute: Iron to Gold"], L["Transmute: Mithril to Truesilver"] }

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
        own = { { key = "preview", name = L["Transmutes"], transmute = true, fake = true } }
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

