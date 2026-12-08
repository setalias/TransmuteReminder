-- TransmuteReminder: the first-run welcome and the /tmr slash commands.

local _, ns = ...
local print_msg = ns.print
local short_name = ns.short_name
local s, me, mykey -- settings, this character's record, its key (set at login)
ns.OnInit(function() s, me, mykey = ns.s, ns.me, ns.mykey end)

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
                print_msg("  " .. ns.status_line(it, now, false))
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

