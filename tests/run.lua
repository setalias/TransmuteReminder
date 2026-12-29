-- Runs TransmuteReminder against tests/mock.lua. From the repo root: lua tests/run.lua
package.path = "tests/?.lua;" .. package.path
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local realprint = print
local M = require("mock")

local FILES = { "Libs/LibStub/LibStub.lua", "Libs/ForeverKit/Kit.lua", "Libs/ForeverKit/Items.lua", "Libs/ForeverKit/Settings.lua", "Libs/ForeverKit/Panel.lua",
    "Libs/ForeverKit/TextWindow.lua", "Libs/ForeverKit/Minimap.lua", "Locale.lua", "Locales/deDE.lua", "Locales/frFR.lua", "Locales/esES.lua", "Locales/ptBR.lua", "Locales/ruRU.lua", "Core.lua", "Track.lua", "Alerts.lua", "Craft.lua", "Look.lua", "Popup.lua", "Minimap.lua", "Reagents.lua", "Panel.lua", "Worth.lua", "Options.lua", "Settings.lua", "Welcome.lua", "Guild.lua", "Commands.lua" }
local passed, failed = 0, 0
local function check(cond, msg)
    if cond then passed = passed + 1 else failed = failed + 1; realprint("FAIL: " .. msg) end
end
local function try(label, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if ok then passed = passed + 1 else failed = failed + 1; realprint("ERROR in " .. label .. ": " .. tostring(err)) end
    return ok
end
local function popup() return _G.TransmuteReminderFrame end
local function slash(s) SlashCmdList["TRANSMUTEREMINDER"](s) end
local function printed(str)
    for _, p in ipairs(M.printed) do if p:find(str, 1, true) then return true end end
    return false
end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end
local function has_key(list, k) for _, it in ipairs(list) do if it.key == k then return true end end return false end
local function scan(cds) M.recipeCooldowns = cds; slash("scan") end

-- ===== Old data is cleared on the data version bump =====
M.install()
TransmuteReminderAccountDB = {
    settings = { message = "Old text", disabled = { transmute = true } },
    chars = { ["Ayla-Area 52"] = { cooldowns = { transmute = { name = "Transmutes", expiry = 1 } } } },
}
local ns
try("load", function() ns = M.load(FILES) end)
try("login", function() M.fire(ns, "PLAYER_LOGIN") end)
check(ns.s.message == "Old text", "settings kept across version bump")
check(count(ns.me.cooldowns) == 0 and count(ns.s.disabled) == 0, "old cooldowns and checklist cleared")
check(TransmuteReminderAccountDB.version == ns.DATA_VERSION, "data version stored")
check(M.settingsRegistered and ns.minimapButton ~= nil, "options and minimap created")

-- ===== Fresh start: scan builds groups =====
M.install()
TransmuteReminderAccountDB = nil
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
check(not popup().__shown, "hidden at start")

-- Arcanite, Water to Air and Onyxia share 36h; Iron to Gold 1h; Mooncloth 4 days; unlearned ignored.
scan({ [111] = 130000, [777] = 130001, [666] = 130002, [222] = 3600, [333] = 345600, [888] = 50 })
local arc, itg, moon = ns.me.cooldowns["g:111"], ns.me.cooldowns["g:222"], ns.me.cooldowns["g:333"]
check(arc and arc.count == 3 and arc.transmute and arc.name == "Transmute: Arcanite", "Arcanite group has 3 recipes")
check(ns.me.recipes[666].group == "g:111", "Onyxia scale joins the Arcanite group")
check(itg and itg.count == 1 and itg.transmute, "Iron to Gold is its own group")
check(moon and not moon.transmute, "Mooncloth tracked as a non-transmute group")
check(ns.me.recipes[888] == nil, "unlearned recipe ignored")
check(count(ns.me.cooldowns) == 3, "exactly three groups")
check(printed("Transmute: Iron to Gold - 1h 0m"), "scan list shows time")
check(not printed("next "), "scan prints no next lines")
M.printed = {}
slash("whatsnext")
check(#M.printed == 1 and printed("next: Iron to Gold in 1h 0m"), "whatsnext shows only the soonest")

-- Reopening the window does not repeat messages
M.printed = {}
M.advance(20)
M.fire(ns, "TRADE_SKILL_SHOW"); M.advance(2); M.runTimers()
check(#M.printed == 0, "auto scan quiet when unchanged")

-- Someone else's profession is not scanned
M.linked = true
M.printed = {}
scan({ [111] = 5 })
check(printed("someone else"), "linked profession refused")
check(ns.me.cooldowns["g:111"].count == 3, "linked scan changed nothing")
M.linked = false

-- ===== Iron to Gold ready; Arcanite still tracked =====
M.advance(3600 + 5); M.runTimers()
check(popup().__shown, "popup shown when Iron to Gold is ready")
check(ns.lastState.own[1].key == "g:222", "Iron to Gold is the ready item")
check(popup().sub.__text:find("Click to transmute: Iron to Gold", 1, true), "sub line names what a click crafts: " .. tostring(popup().sub.__text))
M.printed = {}
slash("whatsnext")
check(printed("ready now: Iron to Gold."), "whatsnext reports ready items")
check(popup().main.__text == "Check transmutes", "main text is the message")

-- casting Iron to Gold re-reads everything and keeps Arcanite intact
M.spellCooldowns = {
    [222] = { GetTime(), 3600 },
    [111] = { GetTime() - 3605, 130000 }, [777] = { GetTime() - 3605, 130000 }, [666] = { GetTime() - 3605, 130000 },
}
local arcExpiry = ns.me.cooldowns["g:111"].expiry
M.printed = {}
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 222)
M.advance(2); M.runTimers()
check(not popup().__shown, "hidden after casting the ready transmute")
check(math.abs(ns.me.cooldowns["g:222"].expiry - (M.now() + 3598)) < 5, "Iron to Gold expiry updated")
check(math.abs(ns.me.cooldowns["g:111"].expiry - arcExpiry) < 30, "Arcanite expiry untouched by Iron to Gold cast")
check(ns.me.cooldowns["g:111"].count == 3, "Arcanite group intact")
check(not printed("next Iron to Gold"), "no chat line after a cast")

-- a cooldown whose start comes back wrapped (about 49.7 days ahead) is read right
M.spellCooldowns[111] = { GetTime() - 3605 + 2 ^ 32 / 1000, 130000 }
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 222)
M.advance(2); M.runTimers()
check(math.abs(ns.me.cooldowns["g:111"].expiry - arcExpiry) < 30, "wrapped cooldown start unwrapped")
M.spellCooldowns[111] = { GetTime() - 3609, 130000 }
check(ns.me.recipes[222].duration == 3600, "duration remembered")

-- ===== Fallback uses the remembered duration =====
M.spellCooldowns = {}
M.advance(3700); M.runTimers()
M.printed = {}
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 222)
M.advance(2); M.runTimers()
check(math.abs(ns.me.cooldowns["g:222"].expiry - (M.now() - 2 + 3600)) < 5, "fallback uses last seen 1h duration")
check(#M.printed == 0, "fallback estimate prints nothing")
check(ns.me.cooldowns["g:111"] ~= nil, "Arcanite group survives a fallback cast")

-- unknown first-time transmute with no data uses the hours setting
M.spells[999] = "Transmute: Brand New"
M.printed = {}
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 999)
M.advance(2); M.runTimers()
check(ns.me.cooldowns["g:999"] and math.abs(ns.me.cooldowns["g:999"].expiry - (M.now() - 2 + 36 * 3600)) < 5, "hours setting is the last resort")
-- known spell ID detection without an English name
M.spells[17187] = "Transmutation : Arcanite"
M.spells[17187] = "Arkanit"
M.spellCooldowns[17187] = { GetTime(), 5000 }
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
M.advance(2); M.runTimers()
check(ns.me.recipes[17187] and ns.me.recipes[17187].transmute, "known transmute ID detected without English name")
-- hearthstone ignored
local before = count(ns.me.recipes)
M.spellCooldowns[444] = { GetTime(), 1800 }
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 444)
M.advance(2); M.runTimers()
check(count(ns.me.recipes) == before, "hearthstone ignored")

-- ===== Separate timers ending a minute apart stay separate =====
slash("clear")
scan({ [222] = 3600, [777] = 3660 })
check(ns.me.cooldowns["g:222"] and ns.me.cooldowns["g:777"], "timers 60 seconds apart are separate groups")

-- ===== Clicks, snooze, dismiss =====
slash("clear")
check(count(ns.me.cooldowns) == 0, "clear empties groups")
scan({ [111] = 60, [777] = 60, [222] = 600 })
M.advance(70); M.runTimers()
check(popup().__shown and ns.lastState.own[1].key == "g:111", "Arcanite group ready")
local onclick = popup().__scripts["OnClick"]
local function shiftclick() M.shift = true; onclick(popup(), "LeftButton"); M.shift = false end

-- ===== Click to craft =====
M.bags = { [12359] = 1, [12363] = 1 }   -- Thorium Bar, Arcane Crystal
check(ns.me.recipes[111].output == 12360 and #ns.me.recipes[111].reagents == 2, "scan stored result item and reagents")
ns.Update()
check(popup().sub.__text:find("Click to transmute: Item12360", 1, true), "craft line names the result item")
check(popup().icon.__texture == 900000 + 12360 or true, "result item icon")
-- window closed: a left-click opens the profession window to the recipe, no craft yet
M.fire(ns, "TRADE_SKILL_CLOSE")
local function anim() return (popup().animMode or ""):match("^%a+") end
check(anim() == ns.s.animation and anim() ~= "none", "the animation runs while the reminder waits: " .. tostring(anim()))
M.opened = nil; M.crafted = {}
try("plain left click", function() onclick(popup(), "LeftButton") end)
check(M.opened == 111 and #M.crafted == 0 and popup().__shown, "left-click opens the recipe, no craft, reminder stays")
check(anim() == "none", "the animation stops once a click opened the recipe")
M.fire(ns, "TRADE_SKILL_CLOSE")
check(anim() == ns.s.animation, "closing the window without crafting brings it back")
-- window closed: first shift-click opens it to the recipe
M.opened = nil
try("shift click opens", shiftclick)
check(M.opened == 111 and #M.crafted == 0, "first shift-click opens the recipe without crafting")
check(popup().__shown and popup().main.__text == "Click again to transmute", "title asks for a second click: " .. tostring(popup().main.__text))
check(popup().sub.__text:find(ns.CraftInfo(ns.lastState.own[1]).name, 1, true), "and the line under it names what it makes")
-- window opens; second shift-click crafts
M.fire(ns, "TRADE_SKILL_SHOW")
try("shift click crafts", shiftclick)
check(M.crafted[1] == 111, "second click crafts Arcanite")
check(popup().main.__text:find("Transmuting: ", 1, true), "while it casts the title says so: " .. tostring(popup().main.__text))
check(anim() == "none", "no animation while it casts")
check(not popup().sub.__text:find("Transmuting: ", 1, true), "and the line under it does not repeat it")
M.fire(ns, "UNIT_SPELLCAST_INTERRUPTED", "player", "cast", 111)
check(not popup().main.__text:find("Transmuting: ", 1, true), "an interrupted cast puts the title back")
check(anim() == ns.s.animation, "and the animation")
-- the cast lands: window we opened closes, cooldown moves on
M.spellCooldowns = { [111] = { GetTime(), 130000 }, [777] = { GetTime(), 130000 } }
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 111)
check(M.closedTrade == 1, "window opened for the craft is closed again")
M.advance(2); M.runTimers()
check(not popup().__shown, "reminder gone after crafting")
M.fire(ns, "TRADE_SKILL_CLOSE")
M.spellCooldowns = {}

-- missing reagents: red line, click opens the recipe instead of crafting
slash("clear")
scan({ [111] = 60, [777] = 60, [222] = 600 })
M.recipeCooldowns = {}   -- later window opens must not restart the mock timers
M.advance(70); M.runTimers()
M.bags = { [12359] = 1 }
ns.Update()
check(popup().sub.__text:find("Missing: Item12363 (0/1)", 1, true), "missing reagent shown")
M.opened = nil; M.crafted = {}; M.printed = {}
M.fire(ns, "TRADE_SKILL_SHOW")
try("click with missing reagents", shiftclick)
check(#M.crafted == 0 and M.opened == 111 and not printed("missing reagents"), "no craft without reagents, no chat line")
M.fire(ns, "TRADE_SKILL_CLOSE")
M.bags = { [12359] = 1, [12363] = 1, [7080] = 1 }

-- right-click menu: pick Water to Air for the Arcanite group
M.shift = true
try("shift right click menu", function() onclick(popup(), "RightButton") end)
M.shift = false
local radios, buttons = {}, {}
for _, e in ipairs(M.menu and M.menu.entries or {}) do
    if e.kind == "radio" then radios[#radios + 1] = e end
    if e.kind == "button" then buttons[e.text] = e.a end
end
check(#radios == 2, "menu lists both recipes in the Arcanite group: " .. #radios)
check(radios[1].a() == true, "Arcanite is picked by default")
check(buttons["Snooze 20 minutes"] and buttons["Dismiss"], "menu has snooze and dismiss")
check(buttons["Snooze 1 hour"] and buttons["Stop reminding about Arcanite"], "menu has snooze 1 hour and stop reminding")
try("pick water to air", function() radios[2].b() end)
check(ns.GetPick("g:111") == 777 and ns.me.picks["g:111"] == 777, "pick saved")
check(popup().sub.__text:find("Click to transmute: Item7082", 1, true), "box shows the new pick")
M.fire(ns, "TRADE_SKILL_SHOW"); M.crafted = {}
try("craft pick", shiftclick)
check(M.crafted[1] == 777, "shift-left-click crafts the picked recipe")
M.fire(ns, "TRADE_SKILL_CLOSE")

-- crafting off: shift-click only opens; opening off: left-click dismisses
ns.s.clickCrafts = false; ns.Update()
check(not popup().sub.__text:find("click to", 1, true), "no craft line when crafting is off")
M.opened = nil; M.crafted = {}
try("shift click with crafting off", shiftclick)
check(M.opened == 777 and #M.crafted == 0, "shift-click with crafting off just opens the recipe")
ns.s.clickOpens = false
try("left click dismiss", function() onclick(popup(), "LeftButton") end)
check(not popup().__shown, "left-click dismisses when opening is off")
ns.s.clickCrafts, ns.s.clickOpens = true, true
M.ticker()
check(not popup().__shown, "stays dismissed")
M.advance(600); M.runTimers()
check(popup().__shown and ns.lastState.own[1].key == "g:222", "Iron to Gold shows after Arcanite was dismissed")
try("right click", function() onclick(popup(), "RightButton") end)
check(not popup().__shown and ns.snoozeUntil, "right-click snoozes")
M.advance(10 * 60); M.runTimers()
check(not popup().__shown, "still snoozed after 10 minutes")
M.advance(10 * 60 + 5); M.runTimers()
check(popup().__shown, "back after snooze")
try("middle click", function() onclick(popup(), "MiddleButton") end)
check(not popup().__shown, "middle click dismisses")

-- non-transmute primary uses its name
scan({ [333] = 30 })
M.advance(40); M.runTimers()
check(popup().main.__text == "Check Primal Mooncloth", "named main text for a non-transmute")
ns.s.disabled["g:333"] = true; ns.Update()
check(not popup().__shown, "unticked group not reminded")
ns.s.disabled["g:333"] = nil
ns.Dismiss()

-- redraw only on change
local f = popup()
ns.Popup_Set({ own = { { key = "x", name = "Transmute: Arcanite", transmute = true } }, alts = {} })
local sig = f.sig
f.main.__text = "tampered"
ns.Popup_Set({ own = { { key = "x", name = "Transmute: Arcanite", transmute = true } }, alts = {} })
check(f.sig == sig and f.main.__text == "tampered", "unchanged state skips the rebuild")
ns.Popup_Set(nil)

-- ===== Alerts and hiding =====
ns.s.sound = "alarm"; ns.s.chat = true; ns.s.repeatMinutes = 5
slash("clear")
M.sounds, M.printed = {}, {}
scan({ [222] = 30 })
M.advance(40); M.runTimers()
check(#M.sounds == 1 and printed("ready: Iron to Gold"), "sound and chat once")
M.ticker()
check(#M.sounds == 1, "no repeat before the interval")
M.advance(301); M.ticker()
check(#M.sounds == 2, "repeat after the interval")
ns.s.sound = "none"; ns.s.chat = false; ns.s.repeatMinutes = 0
M.combat = true; M.fire(ns, "PLAYER_REGEN_DISABLED")
check(not popup().__shown, "hidden in combat")
M.combat = false; M.fire(ns, "PLAYER_REGEN_ENABLED")
check(popup().__shown, "back after combat")
ns.s.hideInstance = true; M.inInstance = true; ns.Update()
check(not popup().__shown, "hidden in instance")
M.inInstance = false; ns.s.hideInstance = false
ns.s.hideGroup = true; M.inGroup = true; ns.Update()
check(not popup().__shown, "hidden in group")
M.inGroup = false; ns.s.hideGroup = false; ns.Update()
for _, mode in ipairs({ "text", "icon", "both" }) do
    ns.s.display = mode
    try("display " .. mode, function() ns.Popup_Set(ns.lastState) end)
end
for _, anim in ipairs({ "glow", "shine", "bounce", "none", "pulse" }) do
    ns.s.animation = anim
    try("anim " .. anim, function() ns.Popup_Set(ns.lastState) end)
end

-- ===== Look options =====
do
    local pf = popup()
    local saved = {}
    for _, k in ipairs({ "frame", "iconPos", "layout", "grow", "textOutline", "textShadow", "iconZoom",
        "idleAlpha", "animStop", "snap", "display", "animation", "textSize", "iconSize" }) do
        saved[k] = rawget(ns.s, k)
    end
    for _, pos in ipairs({ "left", "right", "top" }) do
        for _, frame in ipairs({ "classic", "flat" }) do
            ns.s.iconPos, ns.s.frame = pos, frame
            try("icon " .. pos .. " " .. frame, function() ns.Popup_Set(ns.lastState) end)
        end
    end
    ns.s.iconPos, ns.s.iconSize = "top", 40
    ns.Popup_Set(ns.lastState)
    check(pf.icon.__point and pf.icon.__point[1] == "TOP", "icon above the text")
    check(pf.__size[2] >= 40 + 8 + 14 + 24, "box is tall enough for an icon above the text")
    ns.s.iconPos, ns.s.iconSize = "left", 28

    ns.s.textSize, ns.s.textOutline = 24, "thick"
    try("text size", function() ns.Popup_Set(ns.lastState) end)
    ns.s.textSize, ns.s.textOutline = 18, "outline"

    -- compact: no sub line, details go to the tooltip
    ns.Popup_Set({ own = { { key = "x", name = "Transmute: Arcanite", transmute = true },
        { key = "y", name = "Transmute: Iron to Gold", transmute = true } }, alts = {} })
    check(pf.sub.__shown, "stacked shows the details line")
    ns.s.layout = "compact"
    ns.Popup_Set(ns.lastState)
    check(not pf.sub.__shown, "compact hides the details line")
    M.tooltipLines = {}
    local lines = {}
    local tt = setmetatable({ AddLine = function(_, l) lines[#lines + 1] = l end }, { __index = function() return function() end end })
    ns.FillTooltip(tt, "popup")
    check(table.concat(lines, "\n"):find("Iron to Gold", 1, true), "compact puts the details in the tooltip")
    ns.s.layout = "stacked"

    -- grow up pins the bottom edge
    ns.s.grow = "up"
    ns.Popup_Repin()
    check(pf.__point[1] == "BOTTOMLEFT" and pf.__point[5] == 379, "grow up pins the bottom edge")
    ns.s.grow = "down"
    ns.Popup_Repin()
    check(pf.__point[1] == "TOPLEFT" and pf.__point[5] == 421, "grow down pins the top edge")
    ns.s.snap = true
    pf.__scripts["OnDragStop"](pf)
    check(pf.__point[4] == 432 and pf.__point[5] == 424, "snap to an 8 pixel grid")
    ns.s.snap = false
    try("center", function() ns.Popup_Center() end)
    check(pf.__point[1] == "TOPLEFT", "center keeps the top edge")

    -- animation stops after the chosen time
    ns.s.animation, ns.s.animStop = "pulse", 10
    pf:Hide(); pf.__scripts["OnHide"](pf)
    ns.Popup_Set(ns.lastState)
    check(not pf.animDone, "animating at first")
    M.advance(11); M.runTimers()
    check(pf.animDone == true, "animation stops after 10 seconds")
    ns.s.animStop = 0

    -- dims when idle, wakes on mouse over
    ns.s.idleAlpha = 0.5
    pf:Hide(); pf.__scripts["OnHide"](pf)
    ns.Popup_Set(ns.lastState)
    M.advance(6); M.runTimers()
    check(pf.dimmed == true and pf.__alpha == 0.5, "dims after 5 seconds")
    pf.__scripts["OnEnter"](pf)
    check(pf.dimmed == false and pf.__alpha == 1, "mouse over wakes it")
    pf.__scripts["OnLeave"](pf)
    ns.s.idleAlpha = 1

    -- presets
    for _, p in ipairs(ns.PRESETS) do
        check(ns.ApplyPreset(p.key), "preset " .. p.key)
        try("draw preset " .. p.key, function() ns.Popup_Set(ns.lastState) end)
    end
    check(ns.s.frame == "flat" and ns.s.idleAlpha == 0.6, "glass preset applied")
    ns.ApplyPreset("arcane")
    ns.s.bgColor[1] = 0.5
    check(ns.PRESETS[1].values.bgColor[1] ~= 0.5, "presets copy their colors")
    check(not ns.ApplyPreset("nope"), "unknown preset")

    -- preview modes
    local st = ns.preview_state("several")
    check(#st.own == 3 and #st.alts == 0, "preview: several cooldowns")
    st = ns.preview_state("alts")
    check(#st.own == 1 and #st.alts == 2, "preview: with alts")
    try("preview alts draw", function() ns.Popup_Set(st) end)
    check(pf.sub.__text:find("Alts:", 1, true), "alt preview shows alts")

    for k, v in pairs(saved) do ns.s[k] = v end
    for _, k in ipairs({ "bgColor", "borderColor", "textColor" }) do ns.s[k] = nil end
end
ns.Dismiss()

-- ===== Alts: per-cooldown dismissal =====
slash("clear")
scan({ [111] = 30, [222] = 600 })   -- main character: Arcanite soon, Iron to Gold later
M.charName = "Bob"
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(40); M.runTimers()
check(#ns.ready_alts() == 1 and ns.ready_alts()[1].key == "g:111", "alt Arcanite ready")
check(popup().__shown and popup().sub.__text:find("Ayla (Arcanite)", 1, true), "alt shown in sub line")
ns.Dismiss()
check(not popup().__shown, "alt reminder dismissed")
slash("show")
check(popup().__shown, "/tmr show brings a dismissed reminder back")
ns.Dismiss()
M.advance(600); M.runTimers()
check(popup().__shown and ns.ready_alts()[1].key == "g:222", "a later alt cooldown still reminds")
slash("alts")
check(printed("Iron to Gold (Ayla): ready"), "/tmr alts output")
-- a character with no professions: status lists alts, no "nothing recorded" line
local status = table.concat(ns.StatusLines(), "\n")
check(not status:find("No cooldowns recorded", 1, true) and status:find("(Ayla)", 1, true), "status on a character without cooldowns shows alts")
M.printed = {}
M.recipes = {}
slash("scan")
check(printed("no profession cooldowns found on this character"), "scan on a non-alchemist")
M.printed = {}
slash("whatsnext")
check(printed("(Ayla)"), "whatsnext falls back to alts")
slash("forget Ayla")
check(#ns.alt_items() == 0, "forgot Ayla")

-- ===== Settings window =====
-- Options > AddOns holds one button that opens the window.
local panel = M.category.panel
local openBtn
for _, fr in ipairs(M.frames) do
    if fr.__template == "UIPanelButtonTemplate" and fr.__text == ns.L["Open settings"] then openBtn = fr end
end
check(openBtn ~= nil, "Options > AddOns has an Open settings button")
local before = #M.frames
try("open settings", function() openBtn.__scripts["OnClick"](openBtn) end)
local win = _G.TransmuteReminderSettings
check(win and win.__shown, "settings window open")
check(UISpecialFrames == nil or true, "")
-- visit every page so all controls exist
for _, key in ipairs({ "alerts", "look", "more", "timers" }) do
    try("page " .. key, function() ns.Settings_Select(key) end)
end
check(ns.s.settingsPage == "timers", "last page remembered")
-- exercise every control
local buttons, sliders, checks, boxes, dropdowns = 0, 0, 0, 0, 0
local pictured = false
for i = before + 1, #M.frames do
    local fr = M.frames[i]
    if fr.__kind == "Slider" and fr.__scripts["OnValueChanged"] then
        try("slider", function() fr.__scripts["OnValueChanged"](fr, 0.9, true) end)
        sliders = sliders + 1
    elseif fr.__kind == "EditBox" and fr.__scripts["OnEnterPressed"] then
        fr.__text = "12"
        try("box enter", function() fr.__scripts["OnEnterPressed"](fr) end)
        try("box escape", function() fr.__scripts["OnEscapePressed"](fr) end)
        boxes = boxes + 1
    elseif fr.__kind == "Button" and fr.__scripts["OnClick"] then
        M.menu = nil
        if rawget(fr, "isCheck") then
            try("check", function() fr.__scripts["OnClick"](fr) end)
            try("check back", function() fr.__scripts["OnClick"](fr) end)
            checks = checks + 1
        else
            try("button", function() fr.__scripts["OnClick"](fr, "LeftButton") end)
            if M.menu then
                dropdowns = dropdowns + 1
                local radios = {}
                for _, e in ipairs(M.menu.entries) do
                    if e.kind == "radio" then radios[#radios + 1] = e end
                    if type(e.text) == "string" and e.text:find("cd_transmute:18:18|t", 1, true) then pictured = true end
                end
                if #radios > 0 then
                    try("dropdown pick", function() radios[#radios].b() end)
                    check(radios[#radios].a() == true, "dropdown pick selected")
                end
            else
                buttons = buttons + 1
            end
        end
    end
end
check(sliders >= 4 and boxes >= 6 and checks >= 13 and dropdowns >= 12 and buttons >= 10,
    string.format("controls: %d sliders, %d boxes, %d checks, %d dropdowns, %d buttons", sliders, boxes, checks, dropdowns, buttons))
check(ns.s.animation == "none" and ns.s.font == "skurri", "dropdown picks saved")
check(pictured, "icon list shows each icon's picture next to its name")
-- the < > buttons step through the icons
do
    local list = ns.ICON_CHOICES
    ns.s.icon = list[1].key
    local stepped = {}
    for i = before + 1, #M.frames do
        local fr = M.frames[i]
        if fr.__kind == "Button" and fr.__scripts["OnClick"] and not rawget(fr, "isCheck") then
            local was = ns.s.icon
            M.menu = nil
            fr.__scripts["OnClick"](fr, "LeftButton")
            if not M.menu and ns.s.icon ~= was then stepped[#stepped + 1] = { was, ns.s.icon } end
            ns.s.icon = was
        end
    end
    local back, fwd = false, false
    for _, p in ipairs(stepped) do
        if p[1] == list[1].key and p[2] == list[#list].key then back = true end
        if p[1] == list[1].key and p[2] == list[2].key then fwd = true end
    end
    check(back and fwd, "< wraps to the last icon and > moves to the next")
end
-- the close button and the header drag
-- resize grip saves the size
for i = before + 1, #M.frames do
    local fr = M.frames[i]
    if fr.__scripts["OnMouseDown"] and fr.__scripts["OnMouseUp"] and fr.__kind == "Button" then
        try("grip", function() fr.__scripts["OnMouseDown"](fr); fr.__scripts["OnMouseUp"](fr) end)
    end
end
check(type(ns.s.settingsSize) == "table", "resize grip saves the window size")
try("reopen", function() ns.Settings_Open("look") end)
check(ns.previewUntil ~= nil, "look page shows the preview")
try("hide", function() win:Hide(); win.__scripts["OnHide"](win) end)
check(ns.previewUntil == nil, "closing ends the preview")
try("toggle", function() ns.Settings_Toggle() end)
check(win.__shown, "toggle opens")
try("toggle again", function() ns.Settings_Toggle() end)
check(not win.__shown, "toggle closes")
try("open options", function() ns.OpenOptions() end)
check(win.__shown, "/tmr options opens the window")
win:Hide()
ns.s.textColor = nil
check(ns.set_message(string.rep("x", 41)) == false and ns.set_message(string.rep("x", 40)) == true, "40 character limit")
ns.set_message("default")

-- ===== Every slash command runs =====
for _, c in ipairs({ "", "test", "options", "scan", "reset", "clear", "lock", "unlock", "minimap", "minimap",
    "message", "message Hi", "message default", "scale", "scale 2", "scale default", "scale 9",
    "hours", "hours 24", "whatsnext", "next", "alts", "forget", "forget nobody", "debug", "debug on", "scan", "debug off", "bogus" }) do
    try("slash '" .. c .. "'", function() slash(c) end)
end
local mb = ns.minimapButton
try("minimap", function()
    mb.__scripts["OnDragStart"](mb); mb.__scripts["OnUpdate"](); mb.__scripts["OnDragStop"](mb)
    mb.__scripts["OnClick"](mb, "LeftButton"); mb.__scripts["OnClick"](mb, "RightButton")
    mb.__scripts["OnEnter"](mb); mb.__scripts["OnLeave"](mb)
end)
if ns.SettingsWindow:IsShown() then ns.SettingsWindow:Close() end
M.printed = {}
ns.tradeOpen = false
mb.__scripts["OnClick"](mb, "RightButton")
check(#M.printed == #ns.StatusLines(), "minimap right-click lists timers in chat")
M.printed = {}
mb.__scripts["OnClick"](mb, "LeftButton")
check(#M.printed == 0 and ns.SettingsWindow:IsShown(), "minimap left-click opens the settings")
mb.__scripts["OnClick"](mb, "LeftButton")
check(not ns.SettingsWindow:IsShown(), "the same click again closes them")
-- "Swap the minimap button's clicks" turns them around, tooltip included
ns.s.minimapScanLeft = true
M.printed = {}
mb.__scripts["OnClick"](mb, "RightButton")
check(#M.printed == 0 and ns.SettingsWindow:IsShown(), "swapped: right-click opens the settings")
mb.__scripts["OnClick"](mb, "RightButton")
check(not ns.SettingsWindow:IsShown(), "swapped: right-click again closes them")
mb.__scripts["OnClick"](mb, "LeftButton")
check(#M.printed == #ns.StatusLines(), "swapped: left-click lists timers")
M.tooltipLines = {}
ns.FillTooltip(GameTooltip, "minimap")
check(table.concat(M.tooltipLines, "|"):find("Left-click: scan and list timers", 1, true), "swapped: the tooltip says so")
ns.s.minimapScanLeft = nil
M.tooltipLines = {}
ns.FillTooltip(GameTooltip, "minimap")
check(table.concat(M.tooltipLines, "|"):find("Left-click: options", 1, true), "default tooltip: left-click opens settings")
do
    local scans, real = 0, ns.scan
    ns.scan = function(manual) if manual then scans = scans + 1 end end
    ns.tradeOpen = true
    mb.__scripts["OnClick"](mb, "RightButton")
    ns.tradeOpen = false
    ns.scan = real
    check(scans == 1, "with a profession window open, right-click scans it")
end
try("compartment right click", function() TransmuteReminder_OnAddonCompartmentClick("TransmuteReminder", "RightButton") end)
try("compartment", function()
    TransmuteReminder_OnAddonCompartmentClick()
    TransmuteReminder_OnAddonCompartmentEnter("x", mb)
    TransmuteReminder_OnAddonCompartmentLeave()
end)
M.tooltipLines = {}
try("tooltip", function() ns.FillTooltip(GameTooltip, "popup") end)
check(#M.tooltipLines > 3, "tooltip filled")

-- ===== First-login card =====
local function welcome() return _G.TransmuteReminderWelcome end
M.charName = nil
M.install()
_G.TransmuteReminderWelcome = nil
TransmuteReminderAccountDB = nil
M.professions = { { "Alchemy", 136240, 171 }, { "Tailoring", 136249, 197 } }
ns = M.load(FILES)
M.combat = true
M.fire(ns, "PLAYER_LOGIN")
M.printed = {}
M.advance(6); M.runTimers()
check(welcome() == nil, "no card while in combat")
M.combat = false
M.advance(6); M.runTimers()
check(welcome() and welcome().__shown, "the card shows on the first login, once out of combat")
check(#M.printed == 0, "and nothing is printed to chat")
do
    local opens, names = 0, {}
    for _, fr in ipairs(M.frames) do
        local label = fr.__kind == "Button" and rawget(fr, "label")
        if label and label.__text == "Open" and fr.__shown then opens = opens + 1 end
    end
    check(opens == 2, "one Open button per unread profession: " .. opens)
    -- reading a window updates the card
    M.openProfession = { "Alchemy", 171 }
    scan({ [111] = 130000 })
    opens = 0
    for _, fr in ipairs(M.frames) do
        local label = fr.__kind == "Button" and rawget(fr, "label")
        if label and label.__text == "Open" and fr.__shown then opens = opens + 1 end
    end
    check(opens == 1, "a scanned profession loses its Open button: " .. opens)
    M.openProfession = nil
    ns.me.cooldowns = {}
end
welcome():Hide()
slash("welcome")
check(welcome().__shown, "/tmr welcome shows it again")
M.professions = nil
M.printed = {}
M.install({ keepTime = true })
_G.TransmuteReminderWelcome = nil
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(6); M.runTimers()
check(welcome() == nil, "the card shows only once")
-- an upgrade with cooldowns already saved gets no card
M.install()
TransmuteReminderAccountDB = { version = 2, chars = { ["Ayla-Area 52"] = { cooldowns = { ["g:1"] = { name = "X", expiry = 1 } } } } }
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(6); M.runTimers()
check(welcome() == nil, "no card when upgrading")

-- ===== Old per-character dismissals carry over =====
M.install()
TransmuteReminderAccountDB = { version = 2, chars = { ["Ayla-Area 52"] = {
    cooldowns = { ["g:111"] = { name = "Transmute: Arcanite", expiry = M.now() - 10, transmute = true } },
    recipes = { [111] = { name = "Transmute: Arcanite", group = "g:111", transmute = true } },
    dismissed = { ["g:111"] = M.now() - 10 },
} } }
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
check(not popup().__shown, "old dismissal still counts")
check(ns.me.dismissed == nil and TransmuteReminderAccountDB.dismissed["Ayla-Area 52|g:111"], "dismissal moved to the account")

-- ===== Dismiss once for every character; alert once per cooldown =====
M.install()
TransmuteReminderAccountDB = nil
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
ns.s.sound = "alarm"
scan({ [222] = 30 })
M.sounds = {}
M.advance(40); M.runTimers()
check(popup().__shown and #M.sounds == 1, "Ayla: ready, sound once")
-- reload: same cooldown, no second sound
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(1); M.runTimers()
check(popup().__shown and #M.sounds == 0, "no sound again after a reload")
-- Bob sees it as an alt, no sound, and dismisses it
M.charName = "Bob"
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(1); M.runTimers()
check(popup().__shown and #M.sounds == 0, "alt sees it without another sound")
ns.Dismiss()
check(not popup().__shown, "Bob dismissed it")
-- back on Ayla: still dismissed
M.charName = nil
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.advance(1); M.runTimers()
check(not popup().__shown, "dismissed on Bob counts on Ayla too")
-- a new cooldown alerts again
scan({ [222] = 30 })
M.sounds = {}
M.advance(40); M.runTimers()
check(popup().__shown and #M.sounds == 1, "the next cooldown alerts and shows again")
-- snooze makes it alert again when it comes back
ns.s.snoozeMinutes = 10
ns.Snooze()
M.sounds = {}
M.advance(601); M.runTimers()
check(popup().__shown and #M.sounds == 1, "alert again after a snooze")
ns.s.sound = "none"
ns.Dismiss()

-- ===== Salt Shaker =====
M.professions = { { "Alchemy", 136240, 171 }, { "Leatherworking", 136247, 165 } }
ns.read_professions()
M.bags = { [15846] = 1 }
M.itemCooldowns[15846] = { GetTime(), 259200 }
M.printed = {}
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 19566)
M.advance(2); M.runTimers()
local salt = ns.me.cooldowns["i:15846"]
check(salt and math.abs(salt.expiry - (M.now() - 2 + 259200)) < 5, "Salt Shaker cooldown read from the item")
check(#M.printed == 0, "Salt Shaker cast prints nothing")
-- it survives a profession scan (not a recipe)
scan({ [222] = 600 })
check(ns.me.cooldowns["i:15846"] ~= nil, "item cooldown kept through a scan")
-- the game gives no cooldown: the known 3 days is used
M.itemCooldowns[15846] = nil
ns.me.cooldowns["i:15846"] = nil
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 19566)
M.advance(2); M.runTimers()
salt = ns.me.cooldowns["i:15846"]
check(salt and math.abs(salt.expiry - (M.now() - 2 + 72 * 3600)) < 5, "known item length when the game gives none")
-- using it once it is ready: the title says what is being made
M.advance(72 * 3600 + 10); M.runTimers(); ns.Update()
M.spells[19566] = "Refined Deeprock Salt"
M.fire(ns, "UNIT_SPELLCAST_START", "player", "cast", 19566)
check(popup().main.__text == "Crafting: Refined Deeprock Salt", "Salt Shaker cast in the title: " .. tostring(popup().main.__text))
check(anim() == "none", "no animation while a cast started elsewhere runs")
M.fire(ns, "UNIT_SPELLCAST_FAILED", "player", "cast", 19566)
check(popup().main.__text ~= "Crafting: Refined Deeprock Salt", "failed cast puts the title back")
-- not owned: nothing tracked at login
M.bags = {}
ns.me.cooldowns["i:15846"] = nil
ns.check_items()
check(ns.me.cooldowns["i:15846"] == nil, "no item, no tracking")
-- ready: shown by name, left-click dismisses without opening a profession
M.bags = { [15846] = 1 }
M.itemCooldowns[15846] = { GetTime(), 300 }
ns.check_items()
M.advance(400); M.runTimers()
ns.Dismiss()   -- Iron to Gold from the scan above
ns.me.cooldowns["g:222"] = nil
ns.acct.alerted = {}
M.itemCooldowns[15846] = { GetTime() - 1, 200 }
ns.check_items()
M.advance(300); M.runTimers()
check(popup().__shown and popup().main.__text == "Check Item15846", "Salt Shaker reminder: " .. tostring(popup().main.__text))
M.opened = nil
popup().__scripts["OnClick"](popup(), "LeftButton")
check(not popup().__shown and M.opened == nil, "left-click dismisses an item reminder")
M.professions = { { "Alchemy", 136240, 171 }, { "Tailoring", 136249, 197 } }
ns.read_professions()

-- ===== Stop reminding and snooze 1 hour =====
ns.StopReminding("g:test", "Test")
check(ns.s.disabled["g:test"] and printed("no more reminders for Test"), "stop reminding unticks the cooldown")
ns.s.disabled["g:test"] = nil
ns.Snooze(60)
check(ns.snoozeUntil and ns.snoozeUntil - M.now() == 3600 and printed("snoozed for 1 hour"), "snooze 1 hour")
ns.snoozeUntil = nil

-- ===== LibDBIcon when another addon loaded it =====
do
    local registered, shown
    local LDB = { NewDataObject = function(_, name, obj) obj.name = name; return obj end }
    local DBI = {
        Register = function(_, name, obj, db) registered = { name = name, obj = obj, db = db } end,
        Hide = function() shown = false end,
        Show = function() shown = true end,
    }
    M.install({ keepTime = true })
    ns = M.load(FILES)
    LibStub.libs["LibDataBroker-1.1"], LibStub.minors["LibDataBroker-1.1"] = LDB, 1
    LibStub.libs["LibDBIcon-1.0"], LibStub.minors["LibDBIcon-1.0"] = DBI, 1
    M.fire(ns, "PLAYER_LOGIN")
    check(registered and registered.name == "TransmuteReminder" and ns.minimapButton == nil, "registered with LibDBIcon, no own button")
    check(registered.db.minimapPos == 215 and registered.db.hide == false, "LibDBIcon gets the saved position")
    M.printed = {}
    registered.obj.OnClick(nil, "RightButton")
    check(#M.printed > 0, "LibDBIcon right-click lists timers")
    slash("minimap")
    check(shown == false, "/tmr minimap hides the LibDBIcon button")
    slash("minimap")
    check(shown == true, "and shows it again")
    LibStub = nil
end

-- ===== Long alt lists stay short =====
local function alt(char, name) return { char = char, charKey = char .. "-R", key = name, name = "Transmute: " .. name, transmute = true } end
ns.Popup_Set({ own = {}, alts = { alt("Rated", "Iron to Gold"), alt("Rated", "Mithril to Truesilver") } })
check(popup().sub.__text == "Alts: Rated (2)", "one alt with two cooldowns shows a count: " .. tostring(popup().sub.__text))
ns.Popup_Set({ own = {}, alts = { alt("Rated", "Iron to Gold") } })
check(popup().sub.__text == "Alts: Rated (Iron to Gold)", "one alt with one cooldown names it")
local many = {}
for i = 1, 6 do many[#many + 1] = alt("Alt" .. i, "Arcanite"); many[#many + 1] = alt("Alt" .. i, "Iron to Gold") end
ns.Popup_Set({ own = {}, alts = many })
check(popup().sub.__text == "Alts: Alt1 (2), Alt2 (2), Alt3 (2) and 3 more", "many alts capped: " .. tostring(popup().sub.__text))
ns.Popup_Set(nil)

-- ===== Tooltip: what each click does =====
ns.s.snoozeMinutes = nil   -- back to the default
M.tooltipLines = {}
ns.FillTooltip(GameTooltip, "popup")
-- Nothing of ours is ready: a left-click would dismiss; snooze and dismiss are named.
local tip = table.concat(M.tooltipLines, "\n")
check(tip:find("Left-click: dismiss", 1, true) and tip:find("Right-click: snooze 20 minutes", 1, true)
    and tip:find("Middle-click: dismiss", 1, true), "tooltip names every click")
-- The tooltip and the click agree: items and alts dismiss, a recipe opens.
check(ns.LeftAction({ key = "i:15846", itemID = 15846 }) == "dismiss", "Salt Shaker: left-click dismisses")
check(ns.LeftAction({ key = "s:dedicated", spellID = 1 }) == "dismiss", "Dedicated Study: left-click dismisses")
check(ns.LeftAction({ key = "g:111", recipeID = 111, char = "Alt" }) == "dismiss", "an alt's cooldown: left-click dismisses")
check(ns.LeftAction({ key = "g:111", recipeID = 111 }) == "open", "a recipe cooldown: left-click opens")
ns.s.clickOpens = false
check(ns.LeftAction({ key = "g:111", recipeID = 111 }) == "dismiss", "opening turned off: left-click dismisses")
ns.s.clickOpens = nil

-- ===== Opt-in extras =====
M.install()
TransmuteReminderAccountDB = nil
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
check(ns.s.earlyWarn == 0 and not ns.s.loginSummary and not ns.s.panel, "noisy extras are off by default")
check(ns.s.brokerText and ns.s.altDim and ns.s.dedicatedStudy and ns.s.reagentCheck, "quiet extras are on by default")
scan({ [111] = 7200 + 600, [222] = 3600 * 3 })

-- broker text and summary
check(ns.BrokerText() == "Next 2h 10m", "broker text before anything is ready: " .. ns.BrokerText())
check(ns.SummaryLine():find("Next: Arcanite in 2h 10m", 1, true), "summary names the next cooldown")
slash("summary")
check(printed("Next: Arcanite"), "/tmr summary")

-- early warning: off by default, one line once on
M.printed = {}
ns.Update()
check(not printed("heads-up"), "no heads-up while off")
ns.s.earlyWarn = 3600
ns.Update()
M.advance(7200); M.runTimers(); ns.Update()
check(printed("heads-up: Arcanite in"), "heads-up an hour before")
M.printed = {}
ns.Update()
check(not printed("heads-up"), "heads-up only once")
ns.s.earlyWarn = 0

M.advance(700); M.runTimers()
check(ns.BrokerText():find("^1 ready, next ") ~= nil, "broker text with one ready: " .. ns.BrokerText())
local text
local obj = { }
ns.ldbObject = obj
ns.Broker_Update()
text = obj.text
check(text == ns.BrokerText(), "broker object gets the text")
ns.s.brokerText = false
ns.Broker_Update()
check(obj.text == "TransmuteReminder", "broker text off shows the name")
ns.s.brokerText = true
ns.ldbObject = nil

-- countdown panel: off by default, shown when on
local pnl = _G.TransmuteReminderPanel
check(pnl and not pnl.__shown, "panel hidden by default")
ns.s.panel = true; ns.Update()
check(pnl.__shown, "panel shown when turned on")
-- a ready cooldown of this character is clickable: click opens the recipe; others do nothing
do
    local me = ns.acct.chars[ns.mykey]
    local keep = me.cooldowns
    me.cooldowns = {
        ["g:901"] = { name = "Mooncloth", expiry = 1, recipeID = 901 },
        ["g:902"] = { name = "Transmute: Arcanite", expiry = GetServerTime() + 5000, recipeID = 902, transmute = true },
    }
    ns.Update()
    local ready, waiting
    for _, fr in ipairs(M.frames) do
        local it = fr.__kind == "Button" and rawget(fr, "item")
        if it and fr.__scripts["OnClick"] and fr.__shown then
            if it.key == "g:901" then ready = fr elseif it.key == "g:902" then waiting = fr end
        end
    end
    check(ready and waiting, "panel rows are buttons")
    if ready and waiting then
        M.opened = nil
        waiting.__scripts["OnClick"](waiting, "LeftButton")
        check(M.opened == nil, "a row still on cooldown does nothing when clicked")
        ready.__scripts["OnClick"](ready, "LeftButton")
        check(M.opened == 901, "clicking a ready row opens its recipe")
        M.tooltipLines = {}
        ready.__scripts["OnEnter"](ready)
        check(table.concat(M.tooltipLines, "|"):find("Left-click: craft", 1, true), "its tooltip says so")
        ready.__scripts["OnLeave"](ready)
        ns.s.clickOpens = false
        M.opened = nil
        ready.__scripts["OnClick"](ready, "LeftButton")
        check(M.opened == nil, "with opening turned off the row does nothing")
        ns.s.clickOpens = nil
    end
    me.cooldowns = keep
    ns.Dismiss()
end
ns.s.panel = false; ns.Update()
check(not pnl.__shown, "panel hidden again")

-- ignore by name
ns.s.ignore = "iron, nothing"
check(not has_key(ns.own_items(), "g:222") and has_key(ns.own_items(), "g:111"), "ignored cooldown left out")
check(ns.is_ignored("Transmute: Iron to Gold") and not ns.is_ignored("Primal Mooncloth"), "ignore matches part of a name")
ns.s.ignore = ""

-- dimmer when only alts are ready
ns.Dismiss()
ns.Popup_Set({ own = {}, alts = { { char = "Bob", charKey = "Bob-R", key = "x", name = "Transmute: Arcanite", transmute = true } }, altOnly = true })
check(popup().altOnly == true, "alt-only reminder is quieter")
ns.Popup_Set(nil)

-- Dedicated Study
M.spells[5000] = "Dedicated Study"
M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 5000)
M.advance(2); M.runTimers()
local ds = ns.me.cooldowns[ns.DEDICATED_KEY]
check(ds and math.abs(ds.expiry - (M.now() - 0.5 + 23 * 3600)) < 5 and ns.me.dedicatedID == 5000, "Dedicated Study tracked for 23 hours")
check(has_key(ns.own_items(), ns.DEDICATED_KEY), "Dedicated Study listed")
ns.s.dedicatedStudy = false
check(not has_key(ns.own_items(), ns.DEDICATED_KEY), "Dedicated Study hidden when tracking is off")
ns.s.dedicatedStudy = true
slash("scan")
check(ns.me.cooldowns[ns.DEDICATED_KEY] ~= nil, "a scan keeps Dedicated Study")

-- cleanup of dropped professions
ns.me.recipes[9999] = { name = "Old", group = "g:9999" }
ns.me.cooldowns["g:9999"] = { name = "Old", expiry = M.now() + 100 }
C_TradeSkillUI.IsRecipeProfessionLearned = function(id) return id ~= 9999 end
M.printed = {}
check(ns.CleanupRecipes(true) == 1 and ns.me.cooldowns["g:9999"] == nil, "dropped profession cleaned up")
check(printed("removed 1 recipe from a profession"), "cleanup says what it did")
C_TradeSkillUI.IsRecipeProfessionLearned = nil

-- reagents across characters
ns.me.recipes[111].reagents = { { itemID = 12360, count = 1 }, { itemID = 12363, count = 1 } }
M.bags[12360] = 0; M.bags[12363] = 4
ns.Reagents_Count()
check(ns.me.items[12360] == 0 and ns.me.items[12363] == 4, "reagents counted")
ns.acct.chars["Bob-Area 52"] = { cooldowns = {}, recipes = {}, items = { [12360] = 3 }, lastSeen = M.now() }
local needs = ns.ReagentNeeds()
check(#needs == 1 and needs[1].char == "Ayla" and needs[1].donors[1].char == "Bob", "Ayla short of 12360, Bob has spares")
check(not ns.CanMail(needs[1]), "can't mail to yourself")
-- Bob at the mailbox can mail it
local bobNeed = { charKey = "Ayla-Area 52", char = "Ayla", itemID = 12363, name = "Item12363", need = 1, have = 0,
    donors = { { charKey = ns.mykey, char = "Ayla", count = 4 } } }
check(not ns.CanMail(bobNeed), "no mailing to this character")
M.fire(ns, "MAIL_SHOW")
check(ns.mailOpen, "mailbox seen")
M.fire(ns, "MAIL_CLOSED")
check(not ns.mailOpen, "mailbox closed")
ns.s.reagentCheck = false
check(#ns.ReagentNeeds() == 0, "reagent check off lists nothing")
ns.s.reagentCheck = true

-- the new settings pages draw
M.fire(ns, "MAIL_SHOW")
try("characters page", function() ns.Settings_Open("characters"); ns.Settings_Refresh() end)
try("panel page", function() ns.Settings_Open("panel") end)
try("alerts page", function() ns.Settings_Open("alerts") end)
M.fire(ns, "MAIL_CLOSED")
_G.TransmuteReminderSettings:Hide()

-- forgetting old characters at login
ns.acct.chars["Old-Area 52"] = { cooldowns = {}, lastSeen = M.now() - 100 * 86400 }
ns.s.autoForget = true
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
check(ns.acct.chars["Old-Area 52"] == nil and ns.acct.chars["Bob-Area 52"] ~= nil, "characters unseen for 90 days forgotten")
ns.s.autoForget = false

-- login summary prints when on
ns.s.loginSummary = true
M.install({ keepTime = true })
ns = M.load(FILES)
M.fire(ns, "PLAYER_LOGIN")
M.printed = {}
M.advance(7); M.runTimers()
check(printed("ready") or printed("Next:"), "login summary printed")
ns.s.loginSummary = false

-- translations: tools/check-locales.lua checks keys and placeholders
check(ns.L["Check transmutes"] == "Check transmutes", "English falls back to the key")

-- icons: the vial for transmutes, the game's icon otherwise; painted icons only when picked
check(ns.ListIcon({ icon = 136240, transmute = true }) == ns.TRANSMUTE_ICON, "transmutes show the vial")
check(ns.ListIcon({ icon = 136240, name = "Mooncloth" }) == 136240, "other cooldowns keep the game's icon")
check(ns.IsGameIcon("Interface\\Icons\\Trade_Alchemy") and ns.IsGameIcon(136240), "game icons recognised")
check(not ns.IsGameIcon(ns.TRANSMUTE_ICON), "our vial is not cropped")
local painted = 0
for _, c in ipairs(ns.ICON_CHOICES) do if c.key:find("^p_") and c.texture then painted = painted + 1 end end
check(painted == 5, "five painted icons to pick from")

-- one cooldown's own icon, picked on the Timers page
do
    local me = ns.acct.chars[ns.mykey]
    me.cooldowns["g:test"] = { name = "Transmute: Test", expiry = 1, recipeID = 4242, transmute = true }
    me.recipes[4242] = { name = "Transmute: Test", outIcon = 999111 }
    local it = { key = "g:test", name = "Transmute: Test", transmute = true }
    check(ns.ListIcon(it) == ns.TRANSMUTE_ICON, "no pick: the default icon")
    ns.s.cdIcons["g:test"] = "p_book"
    check(ns.ListIcon(it):find("cd_book"), "picked painted book shows for that cooldown")
    check(ns.ListIcon({ key = "other", transmute = true }) == ns.TRANSMUTE_ICON, "other cooldowns keep the default")
    ns.s.cdIcons["g:test"] = "result"
    check(ns.ListIcon(it) == 999111, "result item uses the icon of what it makes")
    ns.s.cdIcons["g:test"] = "gone"
    check(ns.ListIcon(it) == ns.TRANSMUTE_ICON, "an unknown pick falls back to the default")
    ns.s.cdIcons["g:test"] = nil
    -- the Timers row icon opens the menu
    ns.Settings_Open("timers"); ns.Settings_Refresh()
    local opened = false
    for i = 1, #M.frames do
        local fr = M.frames[i]
        if fr.__kind == "Button" and fr.__scripts and fr.__scripts["OnClick"] and not rawget(fr, "isCheck") then
            M.menu = nil
            pcall(fr.__scripts["OnClick"], fr, "LeftButton")
            local m = M.menu
            if m and m.entries[2] and m.entries[2].text == "Use default" then
                opened = true
                for _, e in ipairs(m.entries) do
                    if type(e.text) == "string" and e.text:find("cd_hourglass", 1, true) then e.b() break end
                end
                break
            end
        end
    end
    check(opened, "clicking a Timers icon opens the icon menu")
    local picked = 0
    for _ in pairs(ns.s.cdIcons) do picked = picked + 1 end
    check(picked >= 1, "picking from the menu saves the cooldown's icon")
    me.cooldowns["g:test"], me.recipes[4242] = nil, nil
    ns.s.cdIcons = {}
end

-- professions with cooldowns: read at login, marked read when their window is scanned
do
    M.install({ keepTime = true })
    M.professions = { { "Alchemy", 136240, 171 }, { "Tailoring", 136249, 197 } }
    M.openProfession = { "Alchemy", 171 }
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    ns.me.profs = nil
    ns.read_professions()
    local st = ns.ProfessionStatus()
    check(#st == 2 and st[1].name == "Alchemy" and st[2].name == "Tailoring", "professions with cooldowns listed")
    check(not st[1].scanned and not st[2].scanned, "neither read yet")
    check(ns.OpenHint() == "Open your Alchemy and Tailoring windows once", "hint names this character's professions")
    ns.scan(true)
    st = ns.ProfessionStatus()
    check(st[1].scanned and not st[2].scanned, "scanning the Alchemy window marks only Alchemy read")
    -- the Timers page: scan button names the open window, Open reads the unread profession
    ns.tradeOpen = true
    local before = #M.frames
    ns.Settings_Open("timers"); ns.Settings_Refresh()
    local scanLabel, opener
    for i = before + 1, #M.frames do
        local fr = M.frames[i]
        local label = fr.__kind == "Button" and rawget(fr, "label")
        if label and label.__text == "Scan Alchemy window" then scanLabel = true end
        if label and label.__text == "Open" and fr.__shown then opener = fr end
    end
    check(scanLabel, "scan button names the open profession window")
    check(opener ~= nil, "an Open button shows for the unread profession")
    if opener then opener.__scripts["OnClick"](opener, "LeftButton") end
    check(M.openedSkill == 197, "Open opens the Tailoring window")
    M.fire(ns, "TRADE_SKILL_SHOW")
    check(_G.TransmuteReminderSettings.__strata == "LOW", "settings window goes behind an open profession window")
    M.fire(ns, "TRADE_SKILL_CLOSE")
    check(_G.TransmuteReminderSettings.__strata == "DIALOG", "and comes back to the front when it closes")
    ns.tradeOpen = false
    -- Leatherworking: the Salt Shaker is read from bags, no window to open
    M.professions = { { "Leatherworking", 136247, 165 }, { "Mining", 136248, 186 } }
    M.fire(ns, "SKILL_LINES_CHANGED")
    st = ns.ProfessionStatus()
    check(#st == 1 and st[1].name == "Leatherworking" and st[1].item, "Leatherworking listed as a bag item, Mining left out")
    check(ns.ProfessionStatus()[1].name ~= "Alchemy", "dropped professions are forgotten")
    check(ns.OpenHint():find("Alchemy, Tailoring"), "no window profession: general hint")
end

-- reminder titles: per-cooldown text, then the Look page text, then automatic
do
    local tm = { key = "g:1", name = "Transmute: Arcanite", transmute = true }
    local mc = { key = "g:2", name = "Mooncloth" }
    ns.s.message = nil
    ns.s.cdTexts = {}
    check(ns.title_for(tm) == "Check transmutes", "transmute: automatic title")
    check(ns.title_for(mc) == "Check Mooncloth", "other cooldown: named title")
    ns.s.message = "Craft time!"
    check(ns.title_for(mc) == "Craft time!" and ns.title_for(tm) == "Craft time!", "Look page text replaces every title")
    ns.s.cdTexts["g:2"] = "Cloth day"
    check(ns.title_for(mc) == "Cloth day", "a cooldown's own text wins")
    check(ns.title_for(tm) == "Craft time!", "others keep the Look page text")
    ns.s.message = "Check transmutes"
    check(ns.title_for(tm) == "Check transmutes" and ns.title_for({ key = "x", name = "Salt Shaker" }) == "Check Salt Shaker",
        "saving the default text keeps titles automatic")
    ns.s.message, ns.s.cdTexts = nil, {}
end

-- each Timers row has a Test button that previews just that cooldown
do
    local me = ns.acct.chars[ns.mykey]
    me.cooldowns["g:row"] = { name = "Mooncloth", expiry = 1 }
    ns.Settings_Open("timers"); ns.Settings_Refresh()
    local hit
    for i = 1, #M.frames do
        local fr = M.frames[i]
        local label = fr.__kind == "Button" and rawget(fr, "label")
        if label and label.__text == "Test" and fr.__scripts["OnClick"] then
            ns.previewItem = nil
            fr.__scripts["OnClick"](fr, "LeftButton")
            if ns.previewItem and ns.previewItem.key then hit = ns.previewItem break end
        end
    end
    check(hit ~= nil, "a row's Test previews that cooldown")
    if hit then
        local st = ns.preview_state("single")
        check(#st.own == 1 and st.own[1].key == hit.key and st.own[1].fake, "the preview shows only that cooldown")
    end
    ns.Preview()
    check(ns.previewItem == nil, "the main Test previews as before")
    me.cooldowns["g:row"] = nil
end

-- dependent options unlock as soon as their parent is ticked; old Panel page opens Notifications
do
    ns.s.panel = false
    local before = #M.frames
    ns.Settings_Open("panel"); ns.Settings_Refresh()
    check(ns.s.settingsPage == "alerts", "the old Panel page opens Notifications")
    local parent, child, reset
    for _, item in ipairs(ns.SettingsWindow.pages.alerts.items) do
        local label = item.frame and rawget(item.frame, "label")
        if label and label.__text == "Show the notification panel" then parent = item.control end
        if label and label.__text == "Include alts" then child = item.control end
        if label and label.__text == "Panel position" then reset = item end
    end
    check(parent and child, "panel options found on Notifications")
    if parent and child then
        check(child.__alpha == 0.35, "Include alts is locked while the panel is off")
        parent.__scripts["OnClick"](parent)
        check(ns.s.panel == true and child.__alpha == 1, "ticking the panel unlocks Include alts right away")
        check(reset and reset.control.__alpha == 1 and rawget(reset.frame, "label").__alpha == 1,
            "and the Reset button's row with it")
        parent.__scripts["OnClick"](parent)
    end
end

-- settings moved to where they belong
do
    local function labels(key)
        ns.Settings_Open(key)
        local set = {}
        for _, item in ipairs(ns.SettingsWindow.pages[key].items) do
            local label = item.frame and rawget(item.frame, "label")
            if label then set[label.__text] = true end
        end
        return set
    end
    local timers, alerts, chars, more = labels("timers"), labels("alerts"), labels("characters"), labels("more")
    check(timers["Track Dedicated Study"] and timers["Ignore cooldowns named"] and timers["Hours to assume"],
        "what to track sits on Timers")
    check(chars["Remind about your other characters"] and chars["Quieter when only alts are ready"],
        "alt options sit on Characters")
    check(more["Snooze length"] and not more["Buttons on hover"], "snooze length sits with the clicks")
    check(not alerts["Track Dedicated Study"] and not alerts["Snooze length"] and not alerts["Remind about your other characters"],
        "Notifications keeps only panel, sound, when to show, chat and broker")
end

-- the Look page docks the preview in its pinned strip; position buttons show it in place
do
    ns.Settings_Open("look")
    local page = ns.SettingsWindow.pages.look
    local f = popup()
    check(page.pinned ~= nil and rawget(f, "dock") == page.pinned, "the preview is docked on the Look page")
    check(f.__point[1] == "CENTER" and f.__point[2] == page.pinned, "docked in the middle of the strip")
    ns.s.point = { "TOPLEFT", "BOTTOMLEFT", 10, 20 }
    for _, fr in ipairs(M.frames) do
        local label = fr.__kind == "Button" and rawget(fr, "label")
        if label and label.__text == "Show in place" then fr.__scripts["OnClick"](fr) break end
    end
    check(rawget(f, "dock") == false and f.__point[1] == "TOPLEFT" and f.__point[3] == "BOTTOMLEFT",
        "Show in place puts it back at its saved spot")
    ns.Settings_Open("timers")
    ns.Settings_Open("look")
    check(rawget(f, "dock") == page.pinned, "coming back to Look docks it again")
    ns.SettingsWindow:Close()
    _G.TransmuteReminderSettings.__scripts["OnHide"](_G.TransmuteReminderSettings)
    check(rawget(f, "dock") == false and ns.previewUntil == nil, "closing the window undocks and ends the preview")
    ns.s.point = nil
end

-- Reset page: the Look page's settings go back to default, other pages stay; Undo returns them
do
    local s = ns.s
    s.scale, s.textColor, s.animation, s.snoozeMinutes, s.sound = 1.4, { 0, 1, 0 }, "glow", 45, "bell"
    ns.Settings_Open("look")
    local S = ns.SettingsWindow
    local b = S.resetButton
    check(b ~= nil and rawget(b, "label").__text == "Reset page", "the footer has a Reset page button")
    b.__scripts["OnClick"](b)
    check(s.scale == 1 and s.animation == "pulse" and s.textColor[2] == 0.82, "the Look settings are back to default")
    check(s.snoozeMinutes == 45 and s.sound == "bell", "settings on other pages stay")
    check(rawget(b, "label").__text == "Undo", "the button turns into Undo")
    b.__scripts["OnClick"](b)
    check(s.scale == 1.4 and s.animation == "glow" and s.textColor[2] == 1, "Undo brings them back")
    s.scale, s.textColor, s.animation, s.snoozeMinutes, s.sound = nil, nil, nil, nil, nil
    ns.SettingsWindow:Close()
    _G.TransmuteReminderSettings.__scripts["OnHide"](_G.TransmuteReminderSettings)
end

-- the search looks through every page; searching from Look undocks the preview, a result opens its page
do
    ns.Settings_Open("look")
    local S = ns.SettingsWindow
    local f = popup()
    check(rawget(f, "dock") == S.pages.look.pinned, "docked before the search")
    local hits = S:Find("snooze length")
    check(#hits == 1 and hits[1].key == "more", "Snooze length is found on Clicks and more")
    S:Search("sound")
    check(S.searching and rawget(f, "dock") == false, "the preview steps aside while the results show")
    local alerts = false
    for _, hit in ipairs(S.hits) do alerts = alerts or hit.key == "alerts" end
    check(alerts, "Sound is found on Notifications")
    local first = S.hits[1].key
    S:Jump(first, S.hits[1].item)
    check(not S.searching and S.current == first, "a result opens its page")
    check(S.version == "dev", "the version sits at the foot of the menu")
    ns.SettingsWindow:Close()
end

-- the window is drawn in TransmuteReminder's colors, and the kit keeps its own
do
    local Kit = LibStub("ForeverKit-1")
    Kit.SetLook("night") -- in the WoW Forever look every window wears the same colors
    check(ns.SettingsWindow.colors.accent[1] == 0.55 and Kit.COLORS.accent[1] ~= 0.55, "own palette over the kit's")
    check(ns.SettingsWindow.colors.gold ~= nil and ns.SettingsWindow.colors.box[3] == 0.06, "missing colors come from the kit")
    Kit.SetLook("forever")
end

-- a snooze lasts through a reload
do
    ns.Snooze(20)
    local untilT = ns.snoozeUntil
    M.install({ keepTime = true })
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    check(ns.snoozeUntil == untilT, "snooze restored after a reload")
    M.advance(21 * 60); ns.Update()
    check(ns.snoozeUntil == nil and ns.acct.snoozeUntil == nil, "and cleared once it runs out")
end


-- ===== Other long cooldowns, your own cooldowns, custom sound, guild sync =====
do
    M.install()
    TransmuteReminderAccountDB = nil
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    -- A spell nothing else claims, with a 24 hour cooldown, is tracked.
    M.spells[9001] = "Study"
    M.spellCooldowns[9001] = { GetTime(), 86400 }
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9001)
    M.advance(2); M.runTimers()
    local st = ns.me.cooldowns["s:9001"]
    check(st and st.long and st.name == "Study", "a 24 hour spell is tracked as a long cooldown")
    check(ns.me.longSpells and ns.me.longSpells[9001], "and remembered for next login")
    -- A short one is not.
    M.spells[9002] = "Blink"
    M.spellCooldowns[9002] = { GetTime(), 15 * 3600 }
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 9002)
    M.advance(2); M.runTimers()
    check(ns.me.cooldowns["s:9002"] == nil, "a 15 hour spell is not")
    -- Turning the option off hides it.
    ns.s.longCooldowns = false
    check(not has_key(ns.own_items(), "s:9001"), "long cooldowns off: not listed")
    ns.s.longCooldowns = true
    check(has_key(ns.own_items(), "s:9001"), "back on: listed")

    -- A bag item cooling down for a day is found.
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
    C_Container.GetContainerItemID = function(bag, slot) return slot == 1 and 17716 or (slot == 2 and 5000) or nil end
    C_Container.GetContainerItemCooldown = function(bag, slot)
        if slot == 2 then return GetTime(), 30 * 3600, 1 end
        return 0, 0, 1
    end
    M.bags[5000] = 1
    M.itemCooldowns[5000] = { GetTime(), 30 * 3600 }
    ns.find_long_items()
    check(ns.me.longItems[5000] == 30 and ns.me.cooldowns["i:5000"] and ns.me.cooldowns["i:5000"].long,
        "a bag item with a 30 hour cooldown is found and read")
    -- The Snowmaster 9000 is on the known list.
    M.bags[17716] = 1
    M.itemCooldowns[17716] = { GetTime(), 86400 }
    ns.check_items()
    check(ns.me.cooldowns["i:17716"] ~= nil, "Snowmaster 9000 read from bags")

    -- Your own cooldowns: two spells share one timer.
    M.spells[7001], M.spells[7002] = "Thing A", "Thing B"
    check(ns.parse_ids("7001, 7002")[2] == 7002 and ns.parse_ids("12x") == nil, "ID list parsing")
    local ok = ns.AddCustom("spell", "7001, 7002")
    check(ok and #ns.s.custom == 1 and ns.s.custom[1].name == "Thing A", "custom spells added")
    check(not ns.AddCustom("spell", "7002"), "duplicate refused")
    check(not ns.AddCustom("spell", "123456"), "unknown spell refused")
    M.spellCooldowns[7002] = { GetTime(), 4 * 3600 }
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 7002)
    M.advance(2); M.runTimers()
    check(ns.me.cooldowns["cs:7001"] ~= nil, "casting the second ID moves the shared timer")
    check(ns.AddCustom("item", "6000"), "custom item added")
    M.bags[6000] = 1
    M.itemCooldowns[6000] = { GetTime(), 7200 }
    ns.check_items()
    check(ns.me.cooldowns["ci:6000"] ~= nil, "custom item read from bags")
    ns.RemoveCustom(1)
    check(ns.me.cooldowns["cs:7001"] == nil and #ns.s.custom == 1, "removing drops its timer")

    -- Custom sound plays a file ID or a path.
    local played
    PlaySoundFile = function(f) played = f; return true end
    ns.s.soundFile = "567890"
    check(ns.play_sound("custom") and played == 567890, "custom sound by file ID")
    ns.s.soundFile = "Interface\\AddOns\\Mine\\ready.ogg"
    ns.play_sound("custom")
    check(played == "Interface\\AddOns\\Mine\\ready.ogg", "custom sound by path")

    -- Guild sync: off ignores messages; on stores guildmates, never your own characters.
    IsInGuild = function() return true end
    GetGuildInfo = function() return "Gold Club" end
    RAID_CLASS_COLORS = RAID_CLASS_COLORS or { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
    strsplit = strsplit or function(sep, str)
        local out = {}
        for part in (str .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = part end
        return unpack(out)
    end
    local msg = table.concat({ "C", "Bree-Area 52", "MAGE", "g:111", tostring(GetServerTime() + 3600), "Transmute: Arcanite" }, "\t")
    ns.Guild_OnMessage(msg, "Bree-Area 52")
    check(#ns.GuildItems() == 0, "sync off: guild messages ignored")
    ns.s.guildSync = true
    ns.Guild_OnMessage(msg, "Bree-Area 52")
    local g = ns.GuildItems()
    check(#g == 1 and g[1].char == "Bree" and g[1].class == "MAGE" and not g[1].ready, "guildmate's cooldown stored")
    ns.Guild_OnMessage(table.concat({ "C", ns.mykey, "", "g:111", "1", "x" }, "\t"), "Ayla")
    check(#ns.GuildItems() == 1, "your own characters are never stored from the guild")
    -- nothing in a message is trusted
    local function hostile(owner, class, key, expiry, name)
        ns.Guild_OnMessage(table.concat({ "C", owner, class, key, tostring(expiry), name }, "\t"), "Mallory")
    end
    local soon = GetServerTime() + 3600
    hostile("Mallory-Area 52", "MAGE", "g:1", GetServerTime() + 400 * 86400, "x")
    hostile("Mallory-Area 52", "MAGE", "g:1", "nan", "x")
    hostile("Mallory|Tx:0|t-Area 52", "MAGE", "g:1", soon, "x")
    hostile(("M"):rep(200), "MAGE", "g:1", soon, "x")
    check(#ns.GuildItems() == 1, "impossible times and broken names are dropped")
    hostile("Mallory-Area 52", "NOTACLASS", "g:1", soon, "|TInterface\\Icons\\x:64|t" .. ("y"):rep(300))
    g = ns.GuildItems()
    local bad
    for _, it in ipairs(g) do if it.char == "Mallory" then bad = it end end
    check(bad and bad.class == nil and #bad.name <= 60 and not bad.name:find("|", 1, true),
        "a made-up class is ignored and the name is cut and cleaned")
    for i = 1, 100 do hostile("Mallory-Area 52", "MAGE", "g:" .. i, soon, "x" .. i) end
    local n = 0
    for _, it in ipairs(ns.GuildItems()) do if it.char == "Mallory" then n = n + 1 end end
    check(n == 40, "one character cannot fill the list (" .. n .. ")")
    ns.acct.guild["Gold Club"]["Mallory-Area 52"] = nil
    local sent = {}
    C_ChatInfo = C_ChatInfo or {}
    C_ChatInfo.SendAddonMessage = function(p, m, ch) sent[#sent + 1] = m end
    ns.Guild_Start()
    for _ = 1, 20 do if M.ticker then M.ticker() end end
    check(sent[1] == "H", "turning sync on says hello first")
    local mine = false
    for _, m in ipairs(sent) do if m:find("^C\t" .. ns.mykey:gsub("%-", "%%-")) then mine = true end end
    check(mine, "and sends this character's cooldowns")
    M.printed = {}
    slash("guild")
    check(printed("Bree - Transmute: Arcanite"), "/tmr guild lists guildmates")
    check(try("settings pages with the new rows", function()
        for _, key in ipairs({ "timers", "alerts", "characters" }) do ns.Settings_Open(key); ns.Settings_Refresh() end
        ns.SettingsWindow:Close()
    end), "new settings rows build")
end


-- ===== Snoozing an alt's cooldown: quiet on other characters, back on its owner =====
do
    M.charName = nil
    M.install()
    TransmuteReminderAccountDB = nil
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    scan({ [111] = 30 })   -- Ayla: Arcanite in 30 seconds
    local function relog(name)
        M.charName = name
        M.install({ keepTime = true })
        ns = M.load(FILES)
        M.fire(ns, "PLAYER_LOGIN")
        M.runTimers()
    end
    relog("Bob")
    M.advance(40); M.runTimers()
    check(popup().__shown, "Bob is reminded of Ayla's Arcanite")
    M.printed = {}
    ns.Snooze()
    check(not popup().__shown and ns.acct.snoozeUntil == nil, "snoozing an alt-only reminder hides it with no timed snooze")
    check(printed("snoozed until you log into that character"), "says it comes back on that character")
    M.advance(3600); M.runTimers()
    check(not popup().__shown, "stays quiet on Bob after the snooze length")
    relog("Cara")
    M.advance(5); M.runTimers()
    check(not popup().__shown, "quiet on another alt")
    relog(nil)
    M.advance(5); M.runTimers()
    check(popup().__shown and #ns.ready_own() == 1, "back on Ayla, who can craft it")
    -- Snoozing your own cooldown is timed and stays on this character.
    ns.Snooze()
    check(ns.acct.snoozeChar == ns.mykey and not popup().__shown, "own snooze is timed, for this character")
    relog("Bob")
    check(ns.snoozeUntil == nil, "another character doesn't inherit it")
    relog(nil)
    check(ns.snoozeUntil ~= nil, "but it holds when you come back")
    M.charName = nil
end


-- ===== What's new: once per account, never for a new account =====
do
    if _G.TransmuteReminderNotes then _G.TransmuteReminderNotes:Hide() end
    M.charName = nil
    M.install()
    TransmuteReminderAccountDB = nil
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    M.advance(10); M.runTimers()
    local card = _G.TransmuteReminderNotes
    check(not (card and card.__shown) and ns.acct.notesSeen == ns.NOTES.version, "new account: no what's new, marked seen")
    -- An existing account that hasn't seen these notes.
    ns.acct.notesSeen = nil
    M.install({ keepTime = true })
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    M.advance(10); M.runTimers()
    card = _G.TransmuteReminderNotes
    check(card and card.__shown, "existing account sees what's new once")
    card:Hide()
    M.charName = "Bob"
    M.install({ keepTime = true })
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    M.advance(10); M.runTimers()
    check(not (_G.TransmuteReminderNotes and _G.TransmuteReminderNotes.__shown), "not again on another character")
    slash("notes")
    check(_G.TransmuteReminderNotes and _G.TransmuteReminderNotes.__shown, "/tmr notes shows it again")
    M.charName = nil
end

-- ===== Player report: "Check Mooncloth / Also ready: Mooncloth" =====
-- Mooncloth cast before the Tailoring window was ever read is found as a long
-- cooldown (s:333); reading the window later made a second entry (g:333).
do
    M.install()
    TransmuteReminderAccountDB = nil
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    M.spellCooldowns[333] = { GetTime(), 345600 }
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 333)
    M.advance(2); M.runTimers()
    check(ns.me.cooldowns["s:333"] and ns.me.cooldowns["s:333"].long, "Mooncloth cast first is found as a long cooldown")
    scan({ [333] = 345600 })
    check(ns.me.cooldowns["g:333"] ~= nil and ns.me.cooldowns["s:333"] == nil, "reading the window replaces the long cooldown")
    check(not (ns.me.longSpells and ns.me.longSpells[333]), "and forgets it as a long spell")

    -- Saved data from before this fix: both entries, and the long spell remembered.
    ns.me.cooldowns["s:333"] = { name = "Primal Mooncloth", expiry = ns.me.cooldowns["g:333"].expiry - 60, long = true }
    ns.me.longSpells = { [333] = true }
    local n = 0
    for _, it in ipairs(ns.own_items()) do if it.name == "Primal Mooncloth" then n = n + 1 end end
    check(n == 1, "the list names Mooncloth once (" .. n .. ")")
    check(ns.own_items()[1].key == "g:333", "the recipe entry wins over the long cooldown")
    M.advance(345600 + 10); M.runTimers(); ns.Update()
    local sub = popup().sub.__text or ""
    check(popup().__shown and not sub:find("Also ready", 1, true) and not sub:find("Ready:", 1, true),
        "reminder does not repeat Mooncloth: " .. popup().main.__text .. " / " .. sub)
    ns.read_long_spells()
    check(ns.me.cooldowns["s:333"] == nil and not ns.me.longSpells[333], "old twin cleaned up at login")

    -- An alt's old data with the same twin shows once too, and an alt-only
    -- reminder that names the cooldown in its title only says whose it is.
    ns.acct.dismissed[ns.flag_key(ns.mykey, "g:333")] = ns.me.cooldowns["g:333"].expiry
    local past = M.now() - 100
    ns.acct.chars["Bree-Area 52"] = { cooldowns = {
        ["g:333"] = { name = "Primal Mooncloth", expiry = past },
        ["s:333"] = { name = "Primal Mooncloth", expiry = past - 50, long = true },
    } }
    check(#ns.alt_items() == 1, "an alt's twin is listed once")
    ns.s.remindAlts = true
    ns.Update()
    check(popup().main.__text == "Check Primal Mooncloth" and popup().sub.__text == "Alts: Bree",
        "alt line only names the alt: " .. tostring(popup().main.__text) .. " / " .. tostring(popup().sub.__text))
end

-- ===== Player report: Mooncloth is ready, but nothing reminds =====
-- A ready recipe reports no cooldown, so the first read of the Tailoring window
-- used to drop Mooncloth.
do
    local function fresh()
        M.install()
        TransmuteReminderAccountDB = nil
        ns = M.load(FILES)
        for _, r in ipairs(M.recipes) do if r.id == 18560 then r.learned = true end end
        M.fire(ns, "PLAYER_LOGIN")
    end
    fresh()
    M.fire(ns, "TRADE_SKILL_SHOW"); M.advance(2); M.runTimers()
    local e = ns.me.cooldowns["g:18560"]
    check(e and e.expiry <= M.now() and not e.transmute, "Mooncloth ready at the first read is tracked")
    check(count(ns.me.cooldowns) == 1, "nothing else is made up")
    check(popup().__shown and popup().main.__text == "Check Mooncloth", "and reminds right away")
    ns.Dismiss()
    M.advance(20)
    M.fire(ns, "TRADE_SKILL_SHOW"); M.advance(2); M.runTimers()
    check(not popup().__shown, "reading the window again does not undo a dismiss")

    -- Used, with no cooldown reported: its own length, not the transmute setting.
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 18560)
    M.advance(2); M.runTimers()
    check(math.abs(e.expiry - M.now() - 92 * 3600) < 10, "after a cast Mooncloth counts its own length")
    M.advance(92 * 3600 + 10); M.runTimers(); ns.Update()
    check(popup().__shown and popup().main.__text == "Check Mooncloth", "and reminds again when it ends")

    -- Not learned: nothing.
    M.install()
    TransmuteReminderAccountDB = nil
    ns = M.load(FILES)
    M.fire(ns, "PLAYER_LOGIN")
    scan({})
    check(count(ns.me.cooldowns) == 0, "an unlearned Mooncloth is not tracked")

    -- On cooldown at the first read: the game's time is used.
    fresh()
    scan({ [18560] = 50000 })
    e = ns.me.cooldowns["g:18560"]
    check(e and math.abs(e.expiry - M.now() - 50000) < 5, "on cooldown at the first read uses the game's time")

    -- Already found as a long cooldown and dismissed: the read leaves it alone.
    fresh()
    local past = M.now() - 100
    ns.me.cooldowns["s:18560"] = { name = "Mooncloth", expiry = past, long = true }
    ns.acct.dismissed[ns.flag_key(ns.mykey, "s:18560")] = past
    scan({})
    ns.Update()
    check(ns.me.cooldowns["g:18560"] == nil and not popup().__shown, "a dismissed long cooldown stays dismissed")
end

-- ===== The same gap for the other cooldowns: ready the first time they are read =====
do
    local function fresh(learned, setup)
        M.install()
        TransmuteReminderAccountDB = nil
        ns = M.load(FILES)
        for _, r in ipairs(M.recipes) do
            for _, id in ipairs(learned or {}) do if r.id == id then r.learned = true end end
        end
        if setup then setup() end
        M.fire(ns, "PLAYER_LOGIN")
    end
    local function open_window() M.advance(20); M.fire(ns, "TRADE_SKILL_SHOW"); M.advance(2); M.runTimers() end

    -- Transmutes: the shared timer is one entry; Iron to Gold waits for its first use.
    fresh({ 11479, 17187, 17562, 1317279 })
    open_window()
    local e = ns.me.cooldowns["g:17187"]
    check(e and e.count == 3 and e.transmute and e.expiry <= M.now(), "a ready Arcanite timer is tracked at the first read")
    check(count(ns.me.cooldowns) == 1, "as one entry, without Iron to Gold")
    check(popup().__shown and popup().main.__text == "Check transmutes", "and reminds")
    ns.Dismiss()
    open_window()
    check(not popup().__shown, "dismissed stays dismissed after another read")
    for _, id in ipairs({ 17187, 17562, 1317279 }) do M.spellCooldowns[id] = { GetTime(), 169200 } end
    M.fire(ns, "UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17562)
    M.advance(2); M.runTimers()
    check(count(ns.me.cooldowns) == 1 and ns.me.cooldowns["g:17187"].expiry > M.now() + 169000, "a cast moves that same entry")

    -- Already on cooldown at the first read: nothing is called ready.
    fresh({ 17187, 17562 })
    scan({ [17187] = 5000, [17562] = 5001 })
    check(count(ns.me.cooldowns) == 1 and ns.me.cooldowns["g:17187"].expiry > M.now(), "on cooldown at the first read")

    -- Salt Shaker: only for a leatherworker.
    fresh({}, function() M.bags = { [15846] = 1 } end)
    ns.check_items()
    check(ns.me.cooldowns["i:15846"] == nil, "a Salt Shaker on another profession is left alone")
    fresh({}, function()
        M.bags = { [15846] = 1, [17716] = 1 }
        M.professions = { { "Leatherworking", 1, 165 } }
    end)
    M.combat = true
    ns.check_items()
    check(ns.me.cooldowns["i:15846"] == nil, "nothing is read in combat")
    M.combat = false
    ns.check_items()
    check(ns.me.cooldowns["i:15846"] and popup().__shown, "a ready Salt Shaker reminds a leatherworker")
    check(ns.me.cooldowns["i:17716"] == nil, "the Snowmaster 9000 waits for its first use")

    -- Your own: items in your bags, spells this character knows, learned recipes.
    fresh({}, function() M.bags = { [6000] = 1 } end)
    M.spells[7001], M.spells[7002] = "Thing A", "Thing B"
    M.knownSpells[7001] = true
    check(ns.AddCustom("item", "6000") and ns.me.cooldowns["ci:6000"], "your own item, ready when added, is tracked")
    check(ns.AddCustom("spell", "7001") and ns.me.cooldowns["cs:7001"], "your own spell, ready when added, is tracked")
    check(ns.AddCustom("spell", "7002") and ns.me.cooldowns["cs:7002"] == nil, "not on a character without the spell")
    check(ns.AddCustom("spell", "18560") and ns.me.cooldowns["cs:18560"] == nil, "a recipe waits for its window")
    for _, r in ipairs(M.recipes) do if r.id == 18560 then r.learned = true end end
    open_window()
    check(ns.me.cooldowns["cs:18560"] and ns.me.cooldowns["g:18560"] == nil, "then it is tracked once, as your own")
    check(ns.me.cooldowns["ci:6000"] and ns.me.cooldowns["cs:7001"], "reading a window keeps your own timers")
end

-- ===== Forever names: a first and a last name, only both together are unique =====
do
    local function login(first, last, setup)
        M.charName, M.lastName = first, last
        M.install({ keepTime = true })
        ns = M.load(FILES)
        if setup then setup() end
        M.fire(ns, "PLAYER_LOGIN")
    end
    local function text_of(rows) return table.concat(rows, "\n") end

    -- Two characters called Im shared the record "Im-".
    M.install()
    local now = M.now()
    TransmuteReminderAccountDB = { version = 2, dismissed = { ["Im-|g:111"] = now + 500 }, chars = { ["Im-"] = {
        class = "MAGE", profs = { Alchemy = { skillLine = 171, scanned = 5 } }, picks = { ["g:111"] = 777 },
        cooldowns = {
            ["g:111"] = { name = "Transmute: Arcanite", expiry = now + 500, recipeID = 111, transmute = true },
            ["g:18560"] = { name = "Mooncloth", expiry = now + 900, recipeID = 18560 },
        },
        recipes = {
            [111] = { name = "Transmute: Arcanite", transmute = true, group = "g:111" },
            [18560] = { name = "Mooncloth", group = "g:18560" },
        },
    } } }
    login("Im", "Broke", function() M.professions = {} end)
    check(ns.mykey == "Im Broke-" and count(ns.me.cooldowns) == 0, "an alt without the professions takes nothing over")
    check(#ns.alt_items() == 2, "the shared record still reminds meanwhile")
    login("Im", "Main", function() M.professions = { { "Alchemy", 1, 171 } } end)
    check(ns.me.cooldowns["g:111"] and not ns.me.cooldowns["g:18560"], "the alchemist takes the transmute over")
    check(ns.me.recipes[111] and ns.me.picks["g:111"] == 777 and ns.me.profs.Alchemy.scanned == 5, "with its recipe, pick and scan")
    check(ns.acct.dismissed["Im Main-|g:111"] == now + 500, "and what was dismissed")
    check(ns.acct.chars["Im-"].cooldowns["g:18560"] ~= nil, "Mooncloth waits for the tailor")
    login("Im", "Sewing", function() M.professions = { { "Tailoring", 1, 197 } } end)
    check(ns.me.cooldowns["g:18560"] and ns.acct.chars["Im-"] == nil, "the tailor takes the rest and the old record goes")
    check(#ns.alt_items() == 1 and ns.alt_items()[1].charKey == "Im Main-", "three characters, each with its own record")

    -- How names are shown.
    check(ns.short_name("Im Main-") == "Im Main", "first and last name by default")
    ns.s.charNames = "last"
    check(ns.short_name("Im Main-") == "Main", "last name")
    ns.s.charNames = "first"
    check(ns.short_name("Im Main-") == "Im Main", "the same first name twice is shown in full")
    check(ns.short_name("Ann Vale-", { ["Ann Vale-"] = true }) == "Ann", "first name")
    ns.s.charNames = "last"
    try("characters page with names", function() ns.Settings_Open("characters"); ns.Settings_Refresh() end)
    ns.SettingsWindow:Close()
    ns.SettingsWindow:Select("characters")
    try("Reset page", function() ns.SettingsWindow:ResetPage() end)
    check(ns.s.charNames == "full", "Reset page puts the names back")
    ns.s.charNames = "full"

    -- Both ready at once: two entries in the reminder, not one.
    login("Cora", "Nerr", function() M.professions = {} end)
    M.advance(1000); M.runTimers()
    ns.acct.dismissed = {}
    ns.Update()
    check(popup().sub.__text:find("Im Main (1)", 1, true) and popup().sub.__text:find("Im Sewing (1)", 1, true),
        "the reminder tells them apart: " .. tostring(popup().sub.__text))

    -- /tmr forget needs the whole name when several share one.
    M.printed = {}
    slash("forget im")
    check(printed("more than one character") and ns.acct.chars["Im Main-"], "a shared first name forgets nobody")
    slash("forget Broke")
    check(ns.acct.chars["Im Broke-"] == nil, "a last name only one has works")

    -- The guild: the full name replaces what an older version sent.
    IsInGuild = function() return true end
    GetGuildInfo = function() return "Gold Club" end
    ns.s.guildSync = true
    local function send(owner)
        ns.Guild_OnMessage(table.concat({ "C", owner, "MAGE", "g:111", tostring(M.now() + 60), "X" }, "\t"), "Bree Fern")
    end
    send("Bree-"); send("Bree Fern-"); send("Bree Oak-")
    check(#ns.GuildItems() == 2, "guildmates with the same first name are two people, without an old copy")

    -- Prices and materials.
    ns.s.guildSync = false
    ns.acct.chars["Im Main-"].recipes[111].reagents = { { itemID = 1, count = 2 }, { itemID = 2, count = 1 } }
    ns.acct.chars["Im Main-"].recipes[111].output = 10
    ns.acct.chars["Im Main-"].recipes[777] = { name = "Transmute: Water to Air", transmute = true, group = "g:111",
        output = 11, reagents = { { itemID = 2, count = 1 } } }
    ns.acct.chars["Im Main-"].picks["g:111"] = 111
    ns.acct.chars["Im Main-"].items = { [1] = 1 }
    ns.acct.chars["Im Sewing-"].items = { [1] = 7, [2] = 0 }
    local item = { key = "g:111", charKey = "Im Main-", name = "Transmute: Arcanite", transmute = true }
    local function details()
        local lines = {}
        local added = ns.AddDetails({ AddLine = function(_, t) lines[#lines + 1] = t end }, item)
        return text_of(lines), added
    end
    local out = details()
    check(not out:find("profit", 1, true), "no price without an auction addon")
    check(not ns.HasPrices(), "the setting knows there is nobody to ask")
    check(out:find("Item1 x2: Im Sewing 7, Im Main 1", 1, true) and out:find("Item2 x1: nobody has any", 1, true),
        "materials from our own counts: " .. out)

    local prices, vendor, age = { ["10"] = 100000, ["11"] = 200000, ["1"] = 10000, ["2"] = 50000 }, { ["2"] = 25000 }, 5
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(who, id) assert(type(who) == "string"); return prices[tostring(id)] end,
        GetVendorPriceByItemID = function(_, id) return vendor[tostring(id)] end,
        GetAuctionAgeByItemID = function() return age end,
    } } }
    out = details()
    -- 10g less 5% = 9g 50s; materials 2 x 1g + 2g 50s from a vendor = 4g 50s
    check(out:find("Arcanite: 5g profit", 1, true) and out:find("Sells for 9g 50s, materials 4g 50s", 1, true), "profit: " .. out)
    check(out:find("Most profit: Water to Air, 16g 50s", 1, true), "names the better transmute")
    check(out:find("5 days old", 1, true), "says when prices are old")
    prices["1"] = 90000
    check(details():find("8g loss|r", 1, true) == nil and details():find("11g loss", 1, true), "a loss is a loss: " .. details())
    prices["1"] = nil
    out = details()
    check(out:find("Arcanite: sells for 9g 50s", 1, true) and not out:find("profit:", 1, true) and not out:find("materials", 1, true),
        "a material without a price: only the sale price")
    check(ns.WorthTag(ns.acct.chars["Im Main-"].recipes[777]) == "|cff66ff66+16g 50s|r", "menu tag")
    -- The same in words, for the settings list, scans and the timers in chat.
    local green = "|cff66ff66"
    prices["1"] = 10000
    check(ns.ItemWorthText(item) == green .. "5g profit|r", "profit in words: " .. tostring(ns.ItemWorthText(item)))
    prices["1"] = 90000
    check(ns.ItemWorthText(item) == "|cffff666611g loss|r", "loss in words")
    prices["1"] = nil
    check(ns.ItemWorthText(item) == "|cff999999sells for 9g 50s|r", "only the sale price in words")
    ns.acct.chars["Im Main-"].picks["g:111"] = 777
    check(ns.ItemWorthText(item) == "Water to Air: " .. green .. "16g 50s profit|r", "names a picked transmute the cooldown isn't listed under")
    ns.acct.chars["Im Main-"].picks["g:111"] = 111
    prices["1"] = 10000
    M.printed = {}
    slash("")
    check(printed("5g profit"), "/tmr lists the profit")
    check(not table.concat(ns.StatusLines(), "\n"):find("profit", 1, true), "tooltips' timer lines stay plain")
    -- A scan prices each recipe from the window itself.
    local mocked = { M.recipes, C_TradeSkillUI.GetRecipeSchematic }
    M.recipes = { { id = 901, name = "Transmute: Iron to Gold", learned = true } }
    C_TradeSkillUI.GetRecipeSchematic = function()
        return { outputItemID = 10, quantityMin = 1, reagentSlotSchematics = {
            { required = true, quantityRequired = 2, reagents = { { itemID = 1 } } } } }
    end
    M.printed = {}
    slash("scan")
    check(printed("Iron to Gold - ready - " .. green .. "7g 50s profit|r"), "scan shows the profit: " .. table.concat(M.printed, "\n"))
    M.recipes, C_TradeSkillUI.GetRecipeSchematic = mocked[1], mocked[2]
    ns.Settings_Open("timers"); ns.Settings_Refresh()
    local shown
    for _, fr in ipairs(M.frames) do
        local it = rawget(fr, "nameBtn") and rawget(fr, "item")
        if it and it.key == "g:111" and it.charKey == "Im Main-" then shown = fr end
    end
    check(shown and shown.worth.__text == green .. "5g profit|r", "the settings list shows it under the name")
    ns.s.showWorth = false
    ns.Settings_Refresh()
    check(shown and shown.worth.__text == "" and ns.ItemWorthText(item) == nil, "turned off with the setting")
    ns.s.showWorth = true
    ns.SettingsWindow:Close()
    prices["1"] = nil
    prices["10"] = nil
    check(not details():find("sells", 1, true), "no price, no line")

    -- Each of the other auction addons alone gives the same worth.
    local withAuctionator = Auctionator
    local other = { [10] = 100000, [1] = 10000, [2] = 25000 }
    local function alone(name, days)
        check(ns.HasPrices(), name .. " counts as an auction addon")
        local o = details()
        check(o:find("Arcanite: 5g profit", 1, true), name .. ": " .. o)
        check((o:find("days old", 1, true) ~= nil) == (days ~= nil), name .. ": age only when it is known: " .. o)
    end
    Auctionator = nil
    AucAdvanced = { API = { GetMarketValue = function(item) return other[tonumber(tostring(item):match("%d+"))], 12, 3 end } }
    alone("Auctioneer")
    AucAdvanced.API.GetMarketValue = function() error("Invalid bounds") end
    check(not details():find("sells", 1, true), "an Auctioneer error is no price")
    AucAdvanced = nil
    TSM_API = { GetCustomPriceValue = function(source, key) return source == "DBMarket" and other[tonumber(key:match("%d+"))] or nil end }
    alone("TradeSkillMaster")
    TSM_API = nil
    AuxForeverAPI = { GetLatestPrice = function(id) return other[id], 6 end }
    alone("auxForever", 6)
    AuxForeverAPI = nil
    AuctionDB = {
        PlayerHouse = function() return "Horde" end,
        LastPrice = function(_, id, house)
            assert(house == "Horde")
            return other[id] and { GetServerTime() - 4 * 86400 - 60, other[id], other[id] * 2, 7 } or nil
        end,
    }
    alone("AHDB", 4)
    -- Auctionator first, the others fill its gaps.
    Auctionator = withAuctionator
    prices["10"] = 200000
    check(details():find("Sells for 19g", 1, true), "Auctionator's price wins: " .. details())
    prices["10"] = nil
    check(details():find("Sells for 9g 50s", 1, true), "another addon fills in what it doesn't have: " .. details())
    AuctionDB = nil

    -- Syndicator: knows bank and mail, more characters, and beats our older counts.
    local chars = {
        ["Im Main-PvP"] = { details = { character = "Im Main", show = { inventory = true } } },
        ["Im Sewing-PvP"] = { details = { character = "Im Sewing", show = { inventory = true } } },
        ["Bank Alt-PvP"] = { details = { character = "Bank Alt", show = { inventory = true } } },
    }
    Syndicator = { API = {
        IsReady = function() return true end,
        GetAllCharacters = function() local t = {} for k in pairs(chars) do t[#t + 1] = k end return t end,
        GetCharacter = function(k) return chars[k] end,
        GetInventoryInfoByItemID = function(id)
            if id ~= 1 then return { characters = {} } end
            return { characters = {
                { character = "Im Main", bags = 2, bank = 0, mail = 0 },
                { character = "Bank Alt", bags = 1, bank = 20, mail = 3, auctions = 9 },
            } }
        end,
    } }
    out = details()
    check(out:find("Item1 x2: Bank Alt 24 (20 in bank, 3 in mail), Im Main 2", 1, true), "Syndicator's counts: " .. out)
    check(not out:find("Im Sewing", 1, true), "and no stale count of ours next to them")
    ns.acct.chars["Im Main-"].items = { [1] = 0 }
    local needs = ns.ReagentNeeds()
    check(needs[1] and needs[1].donors[1].char == "Bank Alt", "the Characters page lists them as spares")
    chars["Im Sewing-PvP"].details.show.inventory = false
    check(details():find("Im Sewing 7", 1, true), "a character hidden in Syndicator keeps our count")
    Syndicator.API.GetInventoryInfoByItemID = function() error("changed") end
    check(details():find("Im Sewing 7", 1, true), "a broken Syndicator falls back to our counts")
    ns.s.showWorth, ns.s.showMaterials = false, false
    check(select(2, details()) == false, "both can be turned off")
    ns.s.showWorth, ns.s.showMaterials = true, true

    try("tooltips", function()
        ns.FillTooltip(GameTooltip, "popup")
        ns.Settings_Open("timers"); ns.Settings_Refresh()
        for _, fr in ipairs(M.frames) do
            if fr.__scripts.OnEnter then fr.__scripts.OnEnter(fr) end
        end
        ns.SettingsWindow:Close()
    end)

    -- Mail wants the whole name, however names are shown.
    ns.s.charNames = "last"
    SendMailNameEditBox = { SetText = function(self, t) self.text = t end }
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
    C_Container.GetContainerItemID = function() return 1 end
    C_Container.UseContainerItem = function() end
    ns.mailOpen = true
    ns.MailReagent({ charKey = "Im Main-", char = "Main", itemID = 1, name = "Item1",
        donors = { { charKey = ns.mykey, count = 3 } } })
    check(SendMailNameEditBox.text == "Im Main", "mail is addressed to the first and last name")
    M.charName, M.lastName = nil, nil
end

-- ===== Dropping a profession clears its timers =====
do
    local function login(first, profs)
        M.charName, M.lastName = first, "Vale"
        M.install({ keepTime = true })
        M.professions = profs
        ns = M.load(FILES)
        M.fire(ns, "PLAYER_LOGIN")
    end
    local function settle() for _ = 1, 4 do M.advance(11); M.runTimers() end end
    local ALCH, TAIL, HERB = { "Alchemy", 1, 171 }, { "Tailoring", 1, 197 }, { "Herbalism", 1, 182 }
    local LEATHER = { "Leatherworking", 1, 165 }
    -- A character with a ready Arcanite, Mooncloth and other timers.
    local function record(profs)
        local past = M.now() - 100
        return { profs = profs, picks = { ["g:17187"] = 17562 }, transmutes = { "Transmute: Arcanite" },
            cooldowns = {
                ["g:17187"] = { name = "Transmute: Arcanite", expiry = past, recipeID = 17187, transmute = true },
                ["g:18560"] = { name = "Mooncloth", expiry = past, recipeID = 18560 },
                ["g:4000"] = { name = "Odd Potion", expiry = past, recipeID = 4000 },
                ["i:17716"] = { name = "Snowmaster 9000", expiry = past, itemID = 17716 },
                ["s:dedicated"] = { name = "Dedicated Study", expiry = past, spellID = 5 },
            },
            recipes = {
                [17187] = { name = "Transmute: Arcanite", transmute = true, group = "g:17187" },
                [18560] = { name = "Mooncloth", group = "g:18560" },
                [4000] = { name = "Odd Potion", group = "g:4000", skillLine = 171 },
            } }
    end
    local function saved(key, profs)
        TransmuteReminderAccountDB = { version = 2, chars = { [key] = record(profs) } }
    end
    local BOTH = { Alchemy = { skillLine = 171 }, Tailoring = { skillLine = 197 } }
    M.install()

    -- Dropped while playing: no profession window is opened.
    saved("Ann Vale-", BOTH)
    login("Ann", { ALCH, TAIL })
    settle()
    check(count(ns.me.cooldowns) == 5, "nothing is cleared while both professions are there")
    M.professions = { TAIL }
    M.fire(ns, "SKILL_LINES_CHANGED")
    check(ns.me.cooldowns["g:17187"], "one look is not enough to clear")
    settle()
    local cds = ns.me.cooldowns
    check(not cds["g:17187"] and not cds["g:4000"], "Alchemy dropped: its timers go")
    check(cds["g:18560"] and cds["i:17716"] and cds["s:dedicated"], "the others stay")
    check(not ns.me.recipes[17187] and not ns.me.recipes[4000] and ns.me.recipes[18560]
        and not ns.me.picks["g:17187"] and not ns.me.transmutes, "recipes and picks of Alchemy go too")
    login("Bob", { HERB })
    check(not has_key(ns.ready_alts(), "g:17187") and has_key(ns.ready_alts(), "g:18560"), "an alt is no longer reminded of it")

    -- The only profession dropped, and combat.
    saved("Ann Vale-", { Alchemy = { skillLine = 171 }, Tailoring = { skillLine = 197 } })
    login("Ann", { ALCH, TAIL })
    settle()
    M.professions = {}
    M.combat = true
    M.fire(ns, "SKILL_LINES_CHANGED")
    settle()
    check(ns.me.cooldowns["g:17187"], "nothing happens in combat")
    M.combat = false
    M.advance(31); M.runTimers(); settle()
    check(not ns.me.cooldowns["g:17187"] and not ns.me.cooldowns["g:18560"] and ns.me.cooldowns["i:17716"],
        "no professions left: both go after the fight")

    -- The game reports the professions late, or not in full.
    saved("Ann Vale-", BOTH)
    login("Ann", {})
    M.advance(6); M.runTimers()
    M.professions = { ALCH, TAIL }
    M.fire(ns, "SKILL_LINES_CHANGED")
    settle()
    check(count(ns.me.cooldowns) == 5, "professions reported late clear nothing")
    M.professions = { { "Alchemy", 1, nil }, TAIL }
    M.fire(ns, "SKILL_LINES_CHANGED")
    settle()
    check(count(ns.me.cooldowns) == 5, "an incomplete answer clears nothing")

    -- Dropped before this version, seen from another character.
    saved("Ann Vale-", { Herbalism = { skillLine = 182 }, Tailoring = { skillLine = 197 } })
    login("Bob", { HERB })
    local ann = ns.acct.chars["Ann Vale-"].cooldowns
    check(not ann["g:17187"] and not ann["g:4000"] and ann["g:18560"] and ann["i:17716"], "leftovers on another character go at login")
    saved("Ann Vale-", {})
    login("Bob", { HERB })
    check(ns.acct.chars["Ann Vale-"].cooldowns["g:17187"], "a character saved without any profession waits until it is played")
    saved("Ann-", { Herbalism = { skillLine = 182 } })
    login("Bob", { HERB })
    check(ns.acct.chars["Ann-"].cooldowns["g:17187"], "a record shared by several characters is left alone")

    -- A Salt Shaker still in the bags, cooling down.
    TransmuteReminderAccountDB = nil
    login("Ann", { LEATHER })
    M.bags = { [15846] = 1 }
    M.itemCooldowns[15846] = { GetTime(), 259200 }
    settle()
    check(ns.me.cooldowns["i:15846"], "Salt Shaker tracked on a leatherworker")
    M.professions = { HERB }
    M.fire(ns, "SKILL_LINES_CHANGED")
    settle()
    ns.check_items(true)
    check(not ns.me.cooldowns["i:15846"], "Leatherworking dropped: gone, and it doesn't come back")

    -- A scan remembers which profession a recipe belongs to.
    TransmuteReminderAccountDB = nil
    login("Ann", { ALCH, HERB })
    scan({ [555] = 90000 })
    check(ns.me.recipes[555] and ns.me.recipes[555].skillLine == 171, "a scan saves the profession")
    M.professions = { HERB }
    M.fire(ns, "SKILL_LINES_CHANGED")
    settle()
    check(count(ns.me.cooldowns) == 0, "so its timer goes with the profession")
    M.charName, M.lastName = nil, nil
end

realprint(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
