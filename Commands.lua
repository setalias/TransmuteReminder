-- TransmuteReminder: the /tmr slash commands.

local _, ns = ...
local L = ns.L
local print_msg = ns.print
local short_name = ns.short_name
local s, me, mykey -- settings, this character's record, its key (set at login)
ns.OnInit(function() s, me, mykey = ns.s, ns.me, ns.mykey end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

-- The saved character a typed name means: its full name, or a first or last
-- name only one of them has. The second value is true when several match.
local function find_char(query)
    query = query:lower()
    local found, several
    for ckey in pairs(ns.acct.chars) do
        local full = ns.full_name(ckey):lower()
        if ckey:lower() == query or full == query then return ckey end
        local first, last = full:match("^(%S+) (.+)$")
        if first == query or last == query then
            several = found ~= nil
            found = found or ckey
        end
    end
    if several then return nil, true end
    return found
end

SLASH_TRANSMUTEREMINDER1 = "/tmr"
SlashCmdList["TRANSMUTEREMINDER"] = function(input)
    if not s then return end
    local cmd, arg = (input or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    arg = arg:match("^%s*(.-)%s*$")

    if cmd == "test" then
        ns.Preview()
    elseif cmd == "show" then
        -- Brings back every reminder you dismissed or snoozed.
        wipe(ns.acct.dismissed)
        if ns.acct.altSnoozed then wipe(ns.acct.altSnoozed) end
        ns.snoozeUntil, ns.acct.snoozeUntil, ns.acct.snoozeChar = nil, nil, nil
        ns.Update()
        print_msg(L["dismissed and snoozed reminders are back."])
    elseif cmd == "options" or cmd == "config" then
        if ns.OpenOptions then ns.OpenOptions() end
    elseif cmd == "welcome" then
        ns.Welcome_Show()
    elseif cmd == "notes" or cmd == "new" then
        ns.Notes_Show()
    elseif cmd == "scan" then
        ns.scan(true)
    elseif cmd == "whatsnext" or cmd == "next" then
        ns.WhatsNext()
    elseif cmd == "summary" then
        print_msg(ns.SummaryLine() or L["nothing recorded yet."])
    elseif cmd == "guild" then
        ns.Guild_Print()
    elseif cmd == "reset" then
        s.point = nil
        ns.Popup_ResetPosition()
        print_msg(L["position reset."])
    elseif cmd == "clear" then
        ns.ClearOwn()
        print_msg(L["stored cooldowns cleared for this character."])
    elseif cmd == "lock" or cmd == "unlock" then
        s.locked = (cmd == "lock")
        print_msg(s.locked and L["position locked."] or L["position unlocked. Drag the reminder to move it."])
    elseif cmd == "minimap" then
        s.minimapHide = not s.minimapHide
        if ns.Minimap_Update then ns.Minimap_Update() end
        print_msg(s.minimapHide and L["minimap button hidden."] or L["minimap button shown."])
    elseif cmd == "message" then
        if arg == "" then
            print_msg(L["reminder text is \"%s\". Use /tmr message <text> to change it, or /tmr message default to reset."]:format(
                ns.escape_pipes(ns.get_message())))
        else
            ns.set_message(arg)
        end
    elseif cmd == "scale" then
        if arg == "" then
            print_msg(L["reminder size is %.1f. Use /tmr scale <%s to %s> to change it, or /tmr scale default to reset."]:format(
                ns.get_scale(), ns.MIN_SCALE, ns.MAX_SCALE))
        elseif arg:lower() == "default" then
            s.scale = nil
            ns.Popup_ApplyScale()
            ns.Preview()
            print_msg(L["reminder size reset to 1.0."])
        else
            local n = tonumber(arg)
            if n and n >= ns.MIN_SCALE and n <= ns.MAX_SCALE then
                s.scale = n
                ns.Popup_ApplyScale()
                ns.Preview()
                print_msg(L["reminder size set to %.1f."]:format(n))
            else
                print_msg(L["usage: /tmr scale <number from %s to %s>"]:format(ns.MIN_SCALE, ns.MAX_SCALE))
            end
        end
    elseif cmd == "hours" then
        local hours = tonumber(arg)
        if hours and hours > 0 then
            s.hours = hours
            print_msg(L["manual cooldown set to %s hours."]:format(hours))
        else
            print_msg(L["usage: /tmr hours <number>"])
        end
    elseif cmd == "alts" then
        local alts = ns.alt_items()
        if #alts == 0 then
            print_msg(L["no cooldowns recorded on other characters yet."])
        else
            local now = GetServerTime()
            for _, it in ipairs(alts) do
                print_msg("  " .. ns.status_line(it, now, false))
            end
        end
    elseif cmd == "forget" then
        local ckey, several = find_char(arg)
        if arg == "" then
            print_msg(L["usage: /tmr forget <character name>"])
        elseif several then
            print_msg(L["more than one character has that name. Type the first and last name."])
        elseif not ckey then
            print_msg(L["no saved character matches that name. Use /tmr alts to see who is saved."])
        elseif ckey == mykey then
            print_msg(L["that is this character. Use /tmr clear instead."])
        else
            local name = short_name(ckey)
            ns.acct.chars[ckey] = nil
            ns.prune_flags()
            ns.Update()
            print_msg(L["%s forgotten."]:format(name))
        end
    elseif cmd == "debug" then
        if arg == "on" then
            s.debug = true
            print_msg(L["debug on: every cast you make is printed with its spell ID."])
        elseif arg == "off" then
            s.debug = false
            print_msg(L["debug off."])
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
        print_msg(L["commands: /tmr options, test, show, scan, whatsnext, summary, guild, reset, clear, lock, unlock, minimap, message <text>, scale <n>, hours <n>, alts, forget <name>, debug [on|off]"])
    end
end

