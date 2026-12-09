-- TransmuteReminder: the settings window.
--
-- Built on ForeverKit (Libs/ForeverKit/Settings.lua), the window kit shared
-- with the other Forever addons: the banner and page list on the left, the
-- selected page's title and settings on the right. This file only says what
-- is on each page, in TransmuteReminder's own colors. Five pages: Timers,
-- Notifications, Look, Characters, Clicks and more. Opens from the minimap
-- button, /tmr options and the AddOn Compartment.
--
-- A page is built the first time it is shown and refreshed whenever it is
-- shown or a setting changes (ns.Settings_Refresh).

local _, ns = ...
local Kit = LibStub("ForeverKit-1")

local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local ROW_H = 30

-- Colors, from the logo: deep purple, gold, amber. Anything not named here
-- comes from the kit.
local C = {
    bg = { 0.067, 0.055, 0.094, 0.97 },
    panel = { 0.098, 0.082, 0.137, 1 },
    box = { 0.04, 0.03, 0.06, 1 },
    row = { 1, 1, 1, 0.03 },
    line = { 1, 1, 1, 0.08 },
    border = { 0.32, 0.27, 0.40, 1 },
    gold = { 1, 0.80, 0.30, 1 },
    accent = { 0.55, 0.38, 0.85, 1 },
    text = { 0.92, 0.90, 0.95, 1 },
    dim = { 0.60, 0.57, 0.66, 1 },
    green = { 0.45, 0.90, 0.45, 1 },
}

ns.COLORS = C

local S -- the window, made at the bottom of this file

---------------------------------------------------------------------------
-- Small helpers shared by the pages
---------------------------------------------------------------------------

-- Reloads the page that is showing.
local function refresh()
    if S then S:Refresh() end
end

-- A choice's name with its picture in front, when it has one, so lists of
-- icons can be judged at a glance. The game's icons get their border cropped.
local function with_picture(c)
    local t = c.preview or c.texture
    if not t then return c.name end
    local crop = ns.IsGameIcon and ns.IsGameIcon(t) and ":0:0:64:64:5:59:5:59" or ""
    return "|T" .. t .. ":18:18" .. crop .. "|t  " .. c.name
end

-- One of our choice lists ({ key, name, texture }) in the shape the kit's
-- dropdowns take ({ value, label }).
local function entries(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = { c.key, with_picture(c) } end
    return out
end

-- A checkbox row for the saved setting s[key]. after(value) runs once it is
-- saved, then the reminder and panel are brought up to date. enabled()
-- (optional) greys the row out while it returns false.
local function toggle(page, key, label, note, after, enabled)
    return page:Toggle(key, label, note, function(v)
        if after then after(v) end
        ns.Update()
    end, enabled)
end

-- A format function for sliders from a string.format pattern.
local function fmt(pattern)
    return function(v) return pattern:format(v) end
end

-- Sets a texture, cropping the border the game's own icons carry.
local function set_icon(texture, icon)
    texture:SetTexture(icon)
    if ns.IsGameIcon(icon) then texture:SetTexCoord(0.08, 0.92, 0.08, 0.92) else texture:SetTexCoord(0, 1, 0, 1) end
end

-- A list of rows as one page item. opts.list() returns the entries,
-- opts.make(parent) builds a row frame and opts.fill(row, entry) loads it.
-- Rows are reused. With opts.wraps the rows are text_row()s, which grow when
-- their text wraps; row.rightGap keeps the text clear of the buttons.
-- opts.empty() (optional) is the text shown when the list is empty.
local function row_list(page, opts)
    local rows, list = {}, {}
    local none = Kit.Text(page.content, 12, C.dim)
    none:SetWordWrap(true)
    none:Hide()
    return page:Add({
        rows = rows,
        refresh = function()
            list = opts.list()
            for i, entry in ipairs(list) do
                local r = rows[i]
                if not r then
                    r = opts.make(page.content)
                    rows[i] = r
                end
                opts.fill(r, entry)
                r:Show()
            end
            for i = #list + 1, #rows do rows[i]:Hide() end
            local text = #list == 0 and opts.empty and opts.empty() or nil
            none:SetText(text or "")
            none:SetShown(text ~= nil)
        end,
        place = function(y, width)
            if none:IsShown() then
                none:SetWidth(width - 20)
                none:ClearAllPoints()
                none:SetPoint("TOPLEFT", 10, -(y + 8))
                return y + 8 + math.ceil(none:GetStringHeight() or 14) + 10
            end
            for i = 1, #list do
                local r = rows[i]
                local h = ROW_H
                if opts.wraps then
                    r.text:ClearAllPoints()
                    r.text:SetPoint("TOPLEFT", 10, 0)
                    r.text:SetPoint("RIGHT", r, "RIGHT", -(r.rightGap or 10), 0)
                    local blockH = (r.text:GetStringHeight() or 14) + 2 + (r.note:GetStringHeight() or 12)
                    h = math.max(ROW_H, math.ceil(blockH) + 10)
                    r.text:SetPoint("TOPLEFT", 10, -math.floor((h - blockH) / 2))
                end
                r:SetHeight(h)
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -y)
                r:SetPoint("TOPRIGHT", 0, -y)
                y = y + h + 2
            end
            return y
        end,
    })
end

-- A plain list row: tinted background, a line of text with a grey note under
-- it. The caller adds its buttons and sets rightGap to their width.
local function text_row(parent, rightGap)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    Kit.Tex(r, C.row):SetAllPoints()
    r.text = Kit.Text(r, 12, C.text)
    r.text:SetWordWrap(true)
    r.note = Kit.Text(r, 10, C.dim)
    r.note:SetWordWrap(true)
    r.note:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -2)
    r.note:SetPoint("RIGHT", r.text, "RIGHT", 0, 0)
    r.rightGap = rightGap
    return r
end

---------------------------------------------------------------------------
-- Timers
---------------------------------------------------------------------------

-- Every recorded cooldown on every character, including turned-off ones.
local function all_timers()
    local now = GetServerTime()
    local list = {}
    for ckey, c in pairs(ns.acct.chars) do
        if type(c.cooldowns) == "table" then
            for key, e in pairs(c.cooldowns) do
                if type(e.expiry) == "number" then
                    list[#list + 1] = {
                        char = ckey == ns.mykey and "" or (ckey:match("^(.-)%-") or ckey),
                        mine = ckey == ns.mykey,
                        key = key, name = e.name or key, icon = e.icon,
                        transmute = e.transmute, expiry = e.expiry, ready = e.expiry <= now,
                    }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if a.char ~= b.char then return a.char < b.char end
        return a.expiry < b.expiry
    end)
    return list
end
ns.all_timers = all_timers

-- Menu of icons for one cooldown: "Use default", the item it makes, then the
-- same pictures as Look > Icon. The pick shows on the reminder, the panel and here.
local function icon_menu(owner, item)
    if not item then return end
    local s = ns.s
    local function pick(k)
        s.cdIcons[item.key] = k
        refresh()
        ns.Update()
    end
    Kit.ContextMenu(owner, function(_, root)
        root:CreateTitle(ns.short_label(item))
        root:CreateRadio("Use default", function() return s.cdIcons[item.key] == nil end, function() pick(nil) end)
        local result = ns.ResultIcon(item.key)
        if result then
            root:CreateRadio(with_picture({ name = "Result item", texture = result }),
                function() return s.cdIcons[item.key] == "result" end, function() pick("result") end)
        end
        for _, c in ipairs(ns.ICON_CHOICES) do
            if c.texture then
                local key = c.key
                root:CreateRadio(with_picture(c), function() return s.cdIcons[item.key] == key end,
                    function() pick(key) end)
            end
        end
    end)
end

-- One row of "Your cooldowns": icon (click to pick), name (click to give it
-- its own reminder text), character, time left, a Test button and the
-- checkbox that turns its reminders on or off.
local function timer_row(parent)
    local s = ns.s
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    Kit.Tex(r, C.row):SetAllPoints()
    -- The icon is a button: click it to pick this cooldown's icon.
    r.iconBtn = CreateFrame("Button", nil, r)
    r.iconBtn:SetSize(26, 26)
    r.iconBtn:SetPoint("LEFT", 6, 0)
    local clear = { 0, 0, 0, 0 }
    local ring = Kit.Outline(r.iconBtn, clear)
    r.icon = r.iconBtn:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(22, 22)
    r.icon:SetPoint("CENTER")
    r.iconBtn:SetScript("OnEnter", function() ring(C.gold) end)
    r.iconBtn:SetScript("OnLeave", function() ring(clear) end)
    r.iconBtn:SetScript("OnClick", function(self) icon_menu(self, r.item) end)
    r.name = Kit.Text(r, 12, C.text)
    r.name:SetPoint("LEFT", r.iconBtn, "RIGHT", 8, 0)
    -- Click the name to give this cooldown its own reminder text.
    r.nameBtn = CreateFrame("Button", nil, r)
    r.nameBtn:SetPoint("TOPLEFT", r.name, "TOPLEFT", -2, 6)
    r.nameBtn:SetPoint("BOTTOMRIGHT", r.name, "BOTTOMRIGHT", 2, -6)
    r.nameBtn:SetScript("OnEnter", function() r.name:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
    r.nameBtn:SetScript("OnLeave", function() r.name:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
    r.edit = CreateFrame("EditBox", nil, r)
    r.edit:SetSize(240, 22)
    r.edit:SetPoint("LEFT", r.iconBtn, "RIGHT", 6, 0)
    r.edit:SetAutoFocus(false)
    r.edit:SetFontObject("GameFontHighlight")
    r.edit:SetTextInsets(6, 6, 0, 0)
    r.edit:SetMaxLetters(ns.MAX_MESSAGE_LENGTH)
    Kit.Tex(r.edit, C.box):SetAllPoints()
    Kit.Outline(r.edit, C.gold)
    r.placeholder = Kit.Text(r.edit, 10, C.dim)
    r.placeholder:SetPoint("LEFT", 6, 0)
    r.placeholder:SetText("reminder text for this cooldown")
    r.edit:Hide()
    local function finish(save)
        if save and r.item then
            local t = (r.edit:GetText() or ""):match("^%s*(.-)%s*$")
            s.cdTexts[r.item.key] = t ~= "" and t or nil
            ns.Update()
        end
        r.edit:Hide()
        r.name:Show()
        refresh()
    end
    r.edit:SetScript("OnTextChanged", function(self)
        r.placeholder:SetShown((self:GetText() or "") == "")
    end)
    r.edit:SetScript("OnEnterPressed", function() finish(true) end)
    r.edit:SetScript("OnEscapePressed", function() finish(false) end)
    r.edit:SetScript("OnEditFocusLost", function() if r.edit:IsShown() then finish(true) end end)
    r.nameBtn:SetScript("OnClick", function()
        if not r.item then return end
        r.name:Hide()
        r.edit:SetText(s.cdTexts[r.item.key] or "")
        r.placeholder:SetShown((s.cdTexts[r.item.key] or "") == "")
        r.edit:Show()
        r.edit:SetFocus()
    end)
    r.char = Kit.Text(r, 11, C.dim)
    r.char:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
    r.time = Kit.Text(r, 12, C.text)
    r.time:SetJustifyH("RIGHT")
    r.time:SetPoint("RIGHT", -44, 0)
    -- Shows the reminder for just this cooldown, with its icon and text.
    r.test = Kit.FlatButton(r, "Test", 46, function() if r.item then ns.Preview(r.item) end end)
    r.test:SetHeight(20)
    r.test:SetPoint("RIGHT", -150, 0)
    r.check = Kit.Checkbox(r, function() return r.item ~= nil and not s.disabled[r.item.key] end, function(v)
        if not r.item then return end
        s.disabled[r.item.key] = (not v) or nil
        ns.Update()
    end)
    r.check:SetPoint("RIGHT", -12, 0)
    return r
end

local function fill_timer_row(r, it)
    local s = ns.s
    r.item = it
    set_icon(r.icon, ns.ListIcon(it))
    local own = s.cdTexts[it.key]
    r.name:SetText(ns.escape_pipes(ns.short_label(it))
        .. (own and ("  |cff8a8494\"" .. ns.escape_pipes(own) .. "\"|r") or ""))
    r.char:SetText(it.char ~= "" and ns.escape_pipes(it.char) or "")
    if it.ready then
        r.time:SetText("Ready")
        r.time:SetTextColor(C.green[1], C.green[2], C.green[3])
    else
        r.time:SetText(ns.format_duration(it.expiry - GetServerTime()))
        r.time:SetTextColor(C.text[1], C.text[2], C.text[3])
    end
    r.check.Paint()
end

-- One row of "This character's professions": when its window was last read,
-- with an Open button while it still needs reading.
local function profession_row(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    Kit.Tex(r, C.row):SetAllPoints()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(22, 22)
    r.icon:SetPoint("LEFT", 8, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = Kit.Text(r, 12, C.text)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
    r.status = Kit.Text(r, 11, C.dim)
    r.status:SetPoint("LEFT", r.name, "RIGHT", 12, 0)
    r.open = Kit.FlatButton(r, "Open", 70, function()
        if r.skillLine then ns.OpenProfessionWindow(r.skillLine) end
    end)
    r.open:SetPoint("RIGHT", -8, 0)
    return r
end

local function fill_profession_row(r, p)
    local canOpen = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill and true or false
    r.skillLine = p.skillLine
    r.icon:SetTexture(p.icon or (MEDIA .. "icon"))
    r.name:SetText(ns.escape_pipes(p.name))
    local color, status = C.dim, "Not read yet"
    if p.item then
        local salt = ns.me.cooldowns["i:" .. ns.SALT_SHAKER]
        status = salt and "Salt Shaker read from your bags"
            or "Keep your Salt Shaker in your bags, no window needed"
    elseif p.scanned then
        local ago = GetServerTime() - p.scanned
        status = ago < 60 and "Read just now" or ("Read " .. ns.format_duration(ago) .. " ago")
    else
        color = C.gold
    end
    r.status:SetText(status)
    r.status:SetTextColor(color[1], color[2], color[3])
    r.open:SetShown(canOpen and not p.item and not p.scanned)
end
ns.profession_row, ns.fill_profession_row = profession_row, fill_profession_row

local function build_timers(page)
    local s = ns.s
    page:Section("What to track")
    toggle(page, "dedicatedStudy", "Track Dedicated Study",
        "The 23 hour legacy perk. Its timer shows up the next time you use it.")
    toggle(page, "longCooldowns", "Other long cooldowns",
        "Any spell or bag item with a cooldown of 20 hours or more, like Mage's Study or the Snowmaster 9000. Picked up when you use it.",
        function(v) if v then ns.find_long_items() end end)
    page:Edit("Ignore cooldowns named", "Part of a name is enough. Separate with commas. Press Enter.",
        function() return s.ignore or "" end,
        function(t)
            s.ignore = t
            ns.Update()
            refresh()
        end, 220, 200)
    page:Edit("Hours to assume", "Used only when the game doesn't report a cooldown.",
        function() return tostring(s.hours) end,
        function(t)
            local n = tonumber(t)
            if n and n > 0 then s.hours = n end
        end, 60, 5)

    page:Section("Your cooldowns", "click an icon or name to customize")
    local timers = row_list(page, {
        list = all_timers,
        make = timer_row,
        fill = fill_timer_row,
        empty = function() return "Nothing yet. " .. ns.OpenHint() .. " on each crafter." end,
    })

    -- Scan button, named after the window that is open, with a hint beside it.
    local scan = Kit.FlatButton(page.content, "Scan profession window", 200, function()
        ns.scan(true)
        refresh()
    end)
    local hint = Kit.Text(page.content, 10, C.dim)
    hint:SetWordWrap(true)
    hint:SetText("Untick a cooldown to stop its reminders.")
    page:Add({
        refresh = function()
            local open = ns.tradeOpen and ns.open_profession and ns.open_profession()
            scan.label:SetText(open and ("Scan " .. open .. " window") or "Scan profession window")
        end,
        place = function(y, width)
            scan:ClearAllPoints()
            scan:SetPoint("TOPLEFT", 0, -(y + 12))
            hint:SetWidth(math.max(80, width - 224))
            hint:ClearAllPoints()
            hint:SetPoint("LEFT", scan, "RIGHT", 14, 0)
            return y + 12 + 26 + 6
        end,
    })

    page:Section("This character's professions", "open each window once")
    local profs = row_list(page, {
        list = ns.ProfessionStatus,
        make = profession_row,
        fill = fill_profession_row,
        empty = function() return "No professions with cooldowns on this character." end,
    })

    page:Section("Your own cooldowns", "spell or item IDs")
    local function add(kind)
        return function(text)
            if (text or ""):match("^%s*$") then return end
            local ok, why = ns.AddCustom(kind, text)
            if not ok then ns.print(why) end
            refresh()
        end
    end
    page:Edit("Add spell IDs", "Several IDs separated by commas share one timer. Press Enter.",
        function() return "" end, add("spell"), 160, 60)
    page:Edit("Add item IDs", "Read while the item is in your bags. Press Enter.",
        function() return "" end, add("item"), 160, 60)
    row_list(page, {
        wraps = true,
        list = function()
            local list = {}
            for i, c in ipairs(ns.custom_list()) do list[i] = { index = i, c = c } end
            return list
        end,
        make = function(parent)
            local r = text_row(parent, 102)
            r.remove = Kit.FlatButton(r, "Remove", 80, function()
                if r.index then
                    ns.RemoveCustom(r.index)
                    refresh()
                end
            end)
            r.remove:SetPoint("RIGHT", -10, 0)
            return r
        end,
        fill = function(r, it)
            r.index = it.index
            r.text:SetText(ns.escape_pipes(it.c.name or "?"))
            local ids = {}
            for i, id in ipairs(it.c.ids) do ids[i] = tostring(id) end
            r.note:SetText(string.format("%s %s", it.c.kind == "item" and "Item" or "Spell", table.concat(ids, ", ")))
        end,
    })

    -- Countdowns tick while the page is open, without rebuilding the page.
    page.Tick = function()
        timers.refresh()
        profs.refresh()
    end
end

---------------------------------------------------------------------------
-- Notifications
---------------------------------------------------------------------------

local function build_alerts(page)
    local s = ns.s
    local function panel_on() return s.panel end

    page:Section("Notification panel")
    toggle(page, "panel", "Show the notification panel",
        "A small always-on list of every cooldown and its time left. Click a ready one to open its recipe.")
    toggle(page, "panelAlts", "Include alts", nil, nil, panel_on)
    toggle(page, "panelLocked", "Lock the panel", nil, nil, panel_on)
    page:Row("Panel position", nil, function(r)
        return Kit.FlatButton(r, "Reset", 90, function() if ns.Panel_ResetPosition then ns.Panel_ResetPosition() end end)
    end, panel_on)

    page:Section("Sound")
    page:Cycler("Sound", nil, function() return entries(ns.available_sounds()) end,
        function() return s.sound end,
        function(k) s.sound = k; ns.play_sound(k) end, 180)
    page:Edit("Custom sound", "A game sound file ID, or a file such as Interface\\AddOns\\MySounds\\ready.ogg. A new file needs a game restart.",
        function() return s.soundFile or "" end,
        function(t)
            s.soundFile = (t or ""):match("^%s*(.-)%s*$")
            if s.soundFile ~= "" and not ns.play_custom_sound() then
                ns.print("that sound didn't play. Check the number or the path, and that game sound is on.")
            end
        end, 220, 200, function() return s.sound == "custom" end)
    page:Slider("Repeat every", "Plays the sound again while a cooldown is ready. 0 is off.", 0, 30, 1,
        function() return s.repeatMinutes end, function(v) s.repeatMinutes = v end, fmt("%d min"))

    page:Section("When to show")
    toggle(page, "hideCombat", "Hide in combat")
    toggle(page, "hideInstance", "Hide in instances")
    toggle(page, "hideGroup", "Hide in groups")

    page:Section("Chat messages", "all off by default")
    toggle(page, "chat", "When a cooldown is ready")
    page:Dropdown("Heads-up before ready", "One line per cooldown, a while before it's ready.",
        function() return entries(ns.EARLY_CHOICES) end,
        function() return s.earlyWarn end, function(k) s.earlyWarn = k end)
    toggle(page, "loginSummary", "Summary at login", "One chat line: what's ready and what's next, on every character.")

    page:Section("Broker bars")
    toggle(page, "brokerText", "Show timers as broker text",
        "Titan Panel, ElvUI and other broker bars show \"2 ready, next 3h 10m\".")
end

---------------------------------------------------------------------------
-- Look
---------------------------------------------------------------------------

-- The preview sits in a pinned strip at the top of the Look page, so it never
-- covers the settings being changed. "Show in place" puts it where the real
-- reminder shows instead; the position buttons do that on their own.
local dock = { frame = nil, button = nil, inPlace = false }

local function apply_dock()
    local here = dock.frame and not dock.inPlace and S and S:IsShown() and S.current == "look"
    ns.Popup_Dock(here and dock.frame or nil)
    if dock.button then dock.button.label:SetText(dock.inPlace and "Show it here" or "Show in place") end
    if dock.hint then dock.hint:SetShown(dock.inPlace) end
end

local function build_dock(frame)
    Kit.Tex(frame, C.row):SetAllPoints()
    local label = Kit.Text(frame, 10, C.gold)
    label:SetPoint("TOPLEFT", 8, -6)
    label:SetText("PREVIEW")
    dock.hint = Kit.Text(frame, 11, C.dim)
    dock.hint:SetPoint("CENTER")
    dock.hint:SetText("Showing where the reminder really appears.")
    dock.button = Kit.FlatButton(frame, "Show in place", 110, function()
        dock.inPlace = not dock.inPlace
        apply_dock()
        ns.Preview()
    end)
    dock.button:SetHeight(20)
    dock.button:SetPoint("BOTTOMRIGHT", -6, 6)
    dock.frame = frame
end

-- Shows the preview in place (for settings about where the reminder sits).
local function show_in_place()
    if not dock.inPlace then
        dock.inPlace = true
        apply_dock()
    end
end

local function build_look(page)
    local s = ns.s
    local function changed() ns.Preview() end
    local function pick(label, list, key, width, note, after)
        page:Cycler(label, note, function() return entries(list) end,
            function() return s[key] end,
            function(k)
                s[key] = k
                if after then after() end
                changed()
            end, width or 180)
    end
    local function color(label, key)
        page:Color(label, nil, function() return s[key] end, function(c) s[key] = c; changed() end)
    end
    local function look_toggle(key, label, note, after)
        page:Toggle(key, label, note, function()
            if after then after() end
            changed()
        end)
    end
    local function slide(label, note, min, max, step, key, pattern, after)
        page:Slider(label, note, min, max, step, function() return s[key] end, function(v)
            s[key] = v
            if after then after() end
            changed()
        end, fmt(pattern))
    end

    page:Section("Presets")
    page:Row("Start from a look", "Sets colors, frame, text and animation. Tweak anything after.", function(r)
        local holder = CreateFrame("Frame", nil, r)
        local bw, gap = 76, 6
        holder:SetSize(#ns.PRESETS * bw + (#ns.PRESETS - 1) * gap, 26)
        for i, p in ipairs(ns.PRESETS) do
            local b = Kit.FlatButton(holder, p.name, bw, function()
                ns.ApplyPreset(p.key)
                ns.Popup_ApplyScale()
                refresh()
                changed()
            end)
            b:SetPoint("LEFT", (i - 1) * (bw + gap), 0)
        end
        return holder
    end)
    page:Cycler("Show in the preview", "Sample cooldowns, so you can style the busiest case.",
        function() return entries(ns.PREVIEW_CHOICES) end,
        function() return ns.previewMode or "single" end,
        function(k) ns.previewMode = k; changed() end, 180)

    page:Section("Text")
    page:Edit("Reminder text",
        "Replaces every reminder title except custom titles set on the Timers page. Empty goes back to automatic titles. Press Enter to save.",
        function() return ns.get_message() end, function(t) ns.set_message(t) end, 220, ns.MAX_MESSAGE_LENGTH)
    pick("Show", ns.DISPLAY_CHOICES, "display")
    pick("Font", ns.FONT_CHOICES, "font")
    slide("Text size", "The lines under the title scale with it.", 10, 32, 1, "textSize", "%d")
    pick("Outline", ns.OUTLINE_CHOICES, "textOutline")
    look_toggle("textShadow", "Shadow")
    color("Text color", "textColor")

    page:Section("Frame")
    pick("Style", ns.FRAME_CHOICES, "frame")
    color("Background color", "bgColor")
    slide("Background opacity", nil, 0, 1, 0.05, "bgAlpha", "%.2f")
    look_toggle("border", "Border")
    color("Border color", "borderColor")
    page:Slider("Size", "Scales the whole reminder. The preview strip shows at most 1.3x.",
        ns.MIN_SCALE, ns.MAX_SCALE, 0.1, function() return ns.get_scale() end,
        function(v) s.scale = v; ns.Popup_ApplyScale(); changed() end, fmt("%.1fx"))

    page:Section("Icon")
    pick("Icon", ns.ICON_CHOICES, "icon")
    slide("Icon size", nil, 16, 64, 2, "iconSize", "%d")
    pick("Position", ns.ICON_POS_CHOICES, "iconPos")
    look_toggle("iconZoom", "Zoom in", "Crops the border on the game's own icons.")

    page:Section("Animation")
    pick("Animation", ns.ANIM_CHOICES, "animation")
    slide("Speed", nil, 0.5, 2, 0.25, "animSpeed", "%.2fx")
    pick("Stop animating", ns.ANIM_STOP_CHOICES, "animStop", nil, "The reminder stays; only the motion stops.")
    slide("Dim when idle", "Opacity 5 seconds after the mouse leaves. 1.00 never dims. Not in the preview.",
        0.2, 1, 0.05, "idleAlpha", "%.2f")

    page:Section("Layout and position", "these show the reminder in place")
    pick("Details", ns.LAYOUT_CHOICES, "layout")
    pick("Grow", ns.GROW_CHOICES, "grow", 120, "The other edge stays where you put it.", function()
        show_in_place()
        ns.Popup_Repin()
    end)
    look_toggle("locked", "Lock position", nil, show_in_place)
    look_toggle("snap", "Snap to grid", "Lines up on an 8 pixel grid when you let go.", show_in_place)
    page:Row("Move", "Center keeps its height; Reset puts it back above the middle.", function(r)
        local holder = CreateFrame("Frame", nil, r)
        holder:SetSize(196, 26)
        local center = Kit.FlatButton(holder, "Center", 90, function()
            show_in_place()
            ns.Popup_Center()
        end)
        center:SetPoint("LEFT")
        local reset = Kit.FlatButton(holder, "Reset", 90, function()
            show_in_place()
            s.point = nil
            ns.Popup_ResetPosition()
            changed()
        end)
        reset:SetPoint("RIGHT")
        return holder
    end)
end

---------------------------------------------------------------------------
-- Characters
---------------------------------------------------------------------------

local function build_characters(page)
    local s = ns.s

    page:Section("Alts")
    toggle(page, "remindAlts", "Remind about your other characters")
    toggle(page, "altDim", "Quieter when only alts are ready", "Dimmer and still, since you can't craft it here.",
        nil, function() return s.remindAlts end)

    page:Section("Reagents")
    toggle(page, "reagentCheck", "Check reagents across characters",
        "Each character counts its bags and bank when you log in on it.",
        function(v) if v and ns.Reagents_Count then ns.Reagents_Count() end end)
    local info = page:Text("", 12, C.dim)
    local needs = row_list(page, {
        wraps = true,
        list = function() return s.reagentCheck and ns.ReagentNeeds and ns.ReagentNeeds() or {} end,
        make = function(parent)
            local r = text_row(parent, 92)
            r.mail = Kit.FlatButton(r, "Mail", 70, function()
                if r.need and ns.MailReagent(r.need) then refresh() end
            end)
            r.mail:SetPoint("RIGHT", -10, 0)
            return r
        end,
        fill = function(r, need)
            r.need = need
            r.text:SetText(string.format("%s needs %d %s", need.char, need.need - need.have, need.name))
            local donors = {}
            for _, d in ipairs(need.donors) do donors[#donors + 1] = d.char .. " (" .. d.count .. ")" end
            r.note:SetText(string.format("For %s. Has %d. %s", need.cooldown, need.have,
                #donors > 0 and ("Spares: " .. ns.short_list(donors, 3)) or "No spares on other characters."))
            r.mail:SetShown(ns.CanMail(need))
        end,
    })
    -- One line over the list saying where things stand.
    page:Add({
        refresh = function()
            local n = #(s.reagentCheck and ns.ReagentNeeds and ns.ReagentNeeds() or {})
            if not s.reagentCheck then
                info.fs:SetText("Turned off.")
            elseif n == 0 then
                info.fs:SetText("Nobody is short of reagents for their next craft.")
            elseif ns.mailOpen then
                info.fs:SetText("At the mailbox: Mail attaches the item and fills in the name.")
            else
                info.fs:SetText("Visit a mailbox on a character with spares to mail them.")
            end
        end,
        place = function(y) return y end,
    })
    page.needs = needs

    page:Section("Guild", "off by default")
    toggle(page, "guildSync", "Share cooldowns with your guild",
        "Guildmates who also run TransmuteReminder see your timers and you see theirs. Small hidden messages, never in combat or instances.",
        function(v) if v then ns.Guild_Start() end end)
    row_list(page, {
        list = function() return s.guildSync and ns.GuildItems() or {} end,
        make = function(parent)
            local r = text_row(parent, 90)
            r.time = Kit.Text(r, 12, C.text)
            r.time:SetJustifyH("RIGHT")
            r.time:SetPoint("RIGHT", -12, 0)
            r.text:SetPoint("LEFT", 10, 0)
            return r
        end,
        fill = function(r, it)
            local color = it.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[it.class]
            local who = color and string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255,
                ns.escape_pipes(it.char)) or ns.escape_pipes(it.char)
            r.text:SetText(who .. "  " .. ns.escape_pipes(it.name))
            r.note:SetText("")
            if it.ready then
                r.time:SetText("Ready")
                r.time:SetTextColor(C.green[1], C.green[2], C.green[3])
            else
                r.time:SetText(ns.format_duration(it.expiry - GetServerTime()))
                r.time:SetTextColor(C.text[1], C.text[2], C.text[3])
            end
        end,
        empty = function()
            if not s.guildSync then return "Turned off." end
            if not ns.guild_name() then return "This character isn't in a guild." end
            return "Nothing yet. Guildmates show up here once they log in with the addon and sync turned on."
        end,
    })

    page:Section("Saved characters")
    row_list(page, {
        wraps = true,
        list = function()
            local list = {}
            for ckey, c in pairs(ns.acct.chars) do list[#list + 1] = { ckey = ckey, c = c } end
            table.sort(list, function(a, b)
                if (a.ckey == ns.mykey) ~= (b.ckey == ns.mykey) then return a.ckey == ns.mykey end
                return a.ckey < b.ckey
            end)
            return list
        end,
        make = function(parent)
            local r = text_row(parent, 102)
            r.forget = Kit.FlatButton(r, "Forget", 80, function()
                if r.ckey and r.ckey ~= ns.mykey then
                    ns.acct.chars[r.ckey] = nil
                    ns.prune_flags()
                    ns.Update()
                    refresh()
                end
            end)
            r.forget:SetPoint("RIGHT", -10, 0)
            return r
        end,
        fill = function(r, it)
            r.ckey = it.ckey
            local n = 0
            for _ in pairs(type(it.c.cooldowns) == "table" and it.c.cooldowns or {}) do n = n + 1 end
            r.text:SetText(ns.escape_pipes(it.ckey) .. (it.ckey == ns.mykey and "  (this character)" or ""))
            local seen
            if it.ckey == ns.mykey then
                seen = "online now"
            elseif type(it.c.lastSeen) == "number" then
                local days = math.floor((GetServerTime() - it.c.lastSeen) / 86400)
                seen = days < 1 and "seen today" or string.format("seen %d days ago", days)
            else
                seen = "not seen since this was added"
            end
            r.note:SetText(string.format("%d cooldowns, %s", n, seen))
            r.forget:SetShown(it.ckey ~= ns.mykey)
        end,
    })
    page:Toggle("autoForget", "Forget characters not seen in 90 days", "Checked at login. Useful after deleting characters.")
    page:Row("Recipes from dropped professions", "Also happens on its own when you open a profession.", function(r)
        return Kit.FlatButton(r, "Clean up", 90, function() ns.CleanupRecipes(true); refresh() end)
    end)
end

---------------------------------------------------------------------------
-- Clicks and more
---------------------------------------------------------------------------

local function build_more(page)
    local s = ns.s
    page:Section("Clicks")
    page:Toggle("clickOpens", "Left-click opens the recipe",
        "Opens the profession window with the recipe selected. Off: left-click dismisses.")
    toggle(page, "clickCrafts", "Shift-left-click crafts", "The first shift-click opens the profession if it's closed.",
        function() ns.awaitingCraft = nil end)
    page:Toggle("hoverButtons", "Buttons on hover",
        "Small snooze and close buttons fade in above the reminder while the mouse is over it.")
    page:Slider("Snooze length", "Right-click the reminder, or use its hourglass button. 0 dismisses instead.",
        0, 60, 5, function() return s.snoozeMinutes end, function(v) s.snoozeMinutes = v end, fmt("%d min"))

    page:Section("Minimap")
    page:Check("Minimap button", "Left-click scans the open profession window and lists your timers. Right-click opens this window.",
        function() return not s.minimapHide end,
        function(v)
            s.minimapHide = not v
            ns.Minimap_Update()
        end)

    page:Toggle("minimapSwap", "Swap the minimap button's clicks",
        "On: left-click opens this window and right-click scans. Also for the AddOn Compartment entry.")

    page:Section("Commands")
    page:Table({
        { "/tmr", "your timers and every command" },
        { "/tmr test", "preview the reminder" },
        { "/tmr summary", "what's ready and what's next" },
        { "/tmr guild", "your guildmates' cooldowns" },
        { "/tmr scan", "read the open profession window" },
        { "/tmr options", "open this window" },
    })
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

S = Kit.NewSettings({
    name = "TransmuteReminderSettings",
    db = function() return ns.s end,
    -- Banner: 512x127 in a 512x128 texture; its background starts at 70% on the left.
    header = { texture = MEDIA .. "banner", width = 512, height = 127, texWidth = 512, texHeight = 128,
        x = 10, margin = 12, fadeFrom = 0.7 },
    colors = C,
    pages = {
        { key = "timers", label = "Timers", subtitle = "Every cooldown on every character.", build = build_timers,
            tick = function(page) if page.Tick then page.Tick() end end },
        { key = "alerts", label = "Notifications", subtitle = "The notification panel, sound, chat messages and when the reminder shows.",
            build = build_alerts },
        { key = "look", label = "Look", subtitle = "How the reminder looks. The preview stays up while you edit.",
            build = build_look, pinned = { height = 104, build = build_dock },
            -- Keep the preview on screen while this page is open.
            shown = function()
                apply_dock()
                ns.Preview()
            end,
            tick = function()
                if ns.previewUntil and ns.previewUntil - GetTime() < 4 then ns.Preview() end
            end,
            hidden = function()
                dock.inPlace = false
                ns.Popup_Dock(nil)
                ns.previewUntil = nil
                ns.previewMode = nil
                ns.Update()
            end },
        { key = "characters", label = "Characters", subtitle = "Alts, reagents across characters, and saved characters.",
            build = build_characters },
        { key = "more", label = "Clicks and more", subtitle = "Clicks, the minimap button and commands.", build = build_more },
    },
    footer = { { "Test", 90, function() ns.Preview() end } },
    -- The reminder and the panel sit above this window while it is open.
    onShow = function()
        ns.Popup_OverSettings(true)
        ns.Panel_OverSettings(true)
    end,
    onHide = function()
        ns.Popup_OverSettings(false)
        ns.Panel_OverSettings(false)
    end,
    onError = function(text) ns.print(text) end,
})
ns.SettingsWindow = S

-- True while the settings window is open.
function ns.Settings_IsShown()
    return S:IsShown()
end

-- Reloads the page showing, after something outside the window changed.
function ns.Settings_Refresh()
    S:Refresh()
end

-- Shows page key. The old Panel page is part of Notifications now.
function ns.Settings_Select(key)
    S:Select(key == "panel" and "alerts" or key)
end

function ns.Settings_Open(key)
    if InCombatLockdown() then
        ns.print("settings open after combat.")
        return
    end
    S:Open(key == "panel" and "alerts" or key)
    ns.Settings_Behind(ns.tradeOpen)
end

-- While a profession window is open this window sits below it, so both can
-- stay up without one covering the other.
function ns.Settings_Behind(on)
    if S.frame then S.frame:SetFrameStrata(on and "LOW" or "DIALOG") end
end

function ns.Settings_Toggle()
    if S:IsShown() then
        S:Close()
    else
        ns.Settings_Open()
    end
end
