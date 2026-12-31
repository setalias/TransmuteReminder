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
local L = ns.L
local Kit = LibStub("ForeverKit-1")

local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local ROW_H = 30
local LIST_SIDE = 6      -- keeps list rows clear of the edge of the box around their section
local WORTH_ROW_H = 38   -- a cooldown's row with what it is worth under its name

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
-- opts.height() (optional) is the height of every row, ROW_H unless given.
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
                local h = opts.height and opts.height() or ROW_H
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
                r:SetPoint("TOPLEFT", LIST_SIDE, -y)
                r:SetPoint("TOPRIGHT", -LIST_SIDE, -y)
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
                        char = ckey == ns.mykey and "" or ns.short_name(ckey), charKey = ckey,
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
        root:CreateRadio(L["Use default"], function() return s.cdIcons[item.key] == nil end, function() pick(nil) end)
        local result = ns.ResultIcon(item.key)
        if result then
            root:CreateRadio(with_picture({ name = L["Result item"], texture = result }),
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

-- Rows of "Your cooldowns" are taller when what a cooldown is worth can stand
-- under its name. All of them, so rows can change places without a new layout.
local function timer_row_height()
    return ns.s.showWorth and ns.HasPrices() and WORTH_ROW_H or ROW_H
end

-- One row of "Your cooldowns": icon (click to pick), name (click to give it
-- its own reminder text) with what it is worth under it, character, time left,
-- a Test button and the checkbox that turns its reminders on or off.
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
    r.worth = Kit.Text(r, 11, C.dim)
    r.worth:SetPoint("LEFT", r.iconBtn, "RIGHT", 8, -8)
    -- Click the name to give this cooldown its own reminder text.
    r.nameBtn = CreateFrame("Button", nil, r)
    r.nameBtn:SetPoint("TOPLEFT", r.name, "TOPLEFT", -2, 6)
    r.nameBtn:SetPoint("BOTTOMRIGHT", r.name, "BOTTOMRIGHT", 2, -6)
    r.nameBtn:SetScript("OnEnter", function(self)
        r.name:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
        if not r.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ns.short_label(r.item), 1, 0.82, 0)
        if ns.AddDetails(GameTooltip, r.item) then GameTooltip:Show() else GameTooltip:Hide() end
    end)
    r.nameBtn:SetScript("OnLeave", function()
        r.name:SetTextColor(C.text[1], C.text[2], C.text[3])
        GameTooltip:Hide()
    end)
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
    r.placeholder:SetText(L["reminder text for this cooldown"])
    r.edit:Hide()
    local function finish(save)
        if save and r.item then
            local t = (r.edit:GetText() or ""):match("^%s*(.-)%s*$")
            s.cdTexts[r.item.key] = t ~= "" and t or nil
            ns.Update()
        end
        r.edit:Hide()
        r.name:Show()
        r.worth:Show()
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
        r.worth:Hide()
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
    r.test = Kit.FlatButton(r, L["Test"], 46, function() if r.item then ns.Preview(r.item) end end)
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
    -- What it is worth goes under the name, which moves up to make room.
    local worth = ns.ItemWorthText(it)
    r.worth:SetText(worth or "")
    r.name:SetPoint("LEFT", r.iconBtn, "RIGHT", 8, worth and 7 or 0)
    r.char:SetText(it.char ~= "" and ns.escape_pipes(it.char) or "")
    if it.ready then
        r.time:SetText(L["Ready"])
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
    r.open = Kit.FlatButton(r, L["Open"], 70, function()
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
    local color, status = C.dim, L["Not read yet"]
    if p.item then
        local salt = ns.me.cooldowns["i:" .. ns.SALT_SHAKER]
        status = salt and L["Salt Shaker read from your bags"]
            or L["Keep your Salt Shaker in your bags, no window needed"]
    elseif p.scanned then
        local ago = GetServerTime() - p.scanned
        status = ago < 60 and L["Read just now"] or L["Read %s ago"]:format(ns.format_duration(ago))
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
    page:Section(L["Your cooldowns"], L["click an icon or name to customize"])
    local timers = row_list(page, {
        list = all_timers,
        make = timer_row,
        fill = fill_timer_row,
        height = timer_row_height,
        empty = function() return L["Nothing yet. %s on each crafter."]:format(ns.OpenHint()) end,
    })

    -- Scan button, named after the window that is open, with a hint beside it.
    local scan = Kit.FlatButton(page.content, L["Scan profession window"], 200, function()
        ns.scan(true)
        refresh()
    end)
    local hint = Kit.Text(page.content, 10, C.dim)
    hint:SetWordWrap(true)
    hint:SetText(L["Turn off a cooldown to stop its reminders."])
    page:Add({
        refresh = function()
            local open = ns.tradeOpen and ns.open_profession and ns.open_profession()
            scan.label:SetText(open and L["Scan %s window"]:format(open) or L["Scan profession window"])
        end,
        place = function(y, width)
            scan:ClearAllPoints()
            scan:SetPoint("TOPLEFT", 8, -(y + 8))
            hint:SetWidth(math.max(80, width - 240))
            hint:ClearAllPoints()
            hint:SetPoint("LEFT", scan, "RIGHT", 14, 0)
            return y + 8 + 26 + 6
        end,
    })

    page:Section(L["This character's professions"], L["open each window once"])
    local profs = row_list(page, {
        list = ns.ProfessionStatus,
        make = profession_row,
        fill = fill_profession_row,
        empty = function() return L["No professions with cooldowns on this character."] end,
    })

    page:Section(L["Prices and materials"], L["hover a cooldown for details"])
    toggle(page, "showWorth", L["What a cooldown is worth"],
        L["Needs an auction addon: Auctionator, Auctioneer, TradeSkillMaster, auxForever or AHDB. Its price after the 5% auction cut, minus the materials."],
        nil, ns.HasPrices)
    toggle(page, "showMaterials", L["Who has the materials"],
        L["Your characters' bags and banks. With Syndicator, their mail too."])

    page:Section(L["What to track"])
    toggle(page, "dedicatedStudy", L["Track Dedicated Study"],
        L["The 23 hour legacy perk. Its timer shows up the next time you use it."])
    toggle(page, "longCooldowns", L["Other long cooldowns"],
        L["Any spell or bag item with a cooldown of 20 hours or more, like Mage's Study or the Snowmaster 9000. Picked up when you use it."],
        function(v) if v then ns.find_long_items() end end)
    page:Edit(L["Ignore cooldowns named"], L["Part of a name is enough. Separate with commas. Press Enter."],
        function() return s.ignore or "" end,
        function(t)
            s.ignore = t
            ns.Update()
            refresh()
        end, 220, 200)
    page:Edit(L["Hours to assume"], L["Used only when the game doesn't report a cooldown."],
        function() return tostring(s.hours) end,
        function(t)
            local n = tonumber(t)
            if n and n > 0 then s.hours = n end
        end, 60, 5)

    page:Section(L["Your own cooldowns"], L["spell or item IDs"])
    local function add(kind)
        return function(text)
            if (text or ""):match("^%s*$") then return end
            local ok, why = ns.AddCustom(kind, text)
            if not ok then ns.print(why) end
            refresh()
        end
    end
    page:Edit(L["Add spell IDs"], L["Several IDs separated by commas share one timer. Press Enter."],
        function() return "" end, add("spell"), 160, 60)
    page:Edit(L["Add item IDs"], L["Read while the item is in your bags. Press Enter."],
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
            r.remove = Kit.FlatButton(r, L["Remove"], 80, function()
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
            r.note:SetText(string.format("%s %s", it.c.kind == "item" and L["Item"] or L["Spell"], table.concat(ids, ", ")))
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

    page:Section(L["Notification panel"])
    toggle(page, "panel", L["Show the notification panel"],
        L["A small always-on list of every cooldown and its time left. Click a ready one to open its recipe."])
    toggle(page, "panelAlts", L["Include alts"], nil, nil, panel_on)
    toggle(page, "panelLocked", L["Lock the panel"], nil, nil, panel_on)
    page:Row(L["Panel position"], nil, function(r)
        return Kit.FlatButton(r, L["Reset"], 90, function() if ns.Panel_ResetPosition then ns.Panel_ResetPosition() end end)
    end, panel_on)

    page:Section(L["Sound"])
    page:Cycler(L["Sound"], nil, function() return entries(ns.available_sounds()) end,
        function() return s.sound end,
        function(k) s.sound = k; ns.play_sound(k) end, 180)
    page:Edit(L["Custom sound"], L["A game sound file ID, or a file such as %s. A new file needs a game restart."]:format("Interface\\AddOns\\MySounds\\ready.ogg"),
        function() return s.soundFile or "" end,
        function(t)
            s.soundFile = (t or ""):match("^%s*(.-)%s*$")
            if s.soundFile ~= "" and not ns.play_custom_sound() then
                ns.print(L["that sound didn't play. Check the number or the path, and that game sound is on."])
            end
        end, 220, 200, function() return s.sound == "custom" end)
    page:Slider(L["Repeat every"], L["Plays the sound again while a cooldown is ready. 0 is off."], 0, 30, 1,
        function() return s.repeatMinutes end, function(v) s.repeatMinutes = v end, fmt(L["%d min"]))

    page:Section(L["When to show"])
    toggle(page, "hideCombat", L["Hide in combat"])
    toggle(page, "hideInstance", L["Hide in instances"])
    toggle(page, "hideGroup", L["Hide in groups"])

    page:Section(L["Chat messages"], L["all off by default"])
    toggle(page, "chat", L["When a cooldown is ready"])
    page:Dropdown(L["Heads-up before ready"], L["One line per cooldown, a while before it's ready."],
        function() return entries(ns.EARLY_CHOICES) end,
        function() return s.earlyWarn end, function(k) s.earlyWarn = k end)
    toggle(page, "loginSummary", L["Summary at login"], L["One chat line: what's ready and what's next, on every character."])

    page:Section(L["Broker bars"])
    toggle(page, "brokerText", L["Show timers as broker text"],
        L["Titan Panel, ElvUI and other broker bars show \"2 ready, next 3h 10m\"."])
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
    if dock.button then dock.button.label:SetText(dock.inPlace and L["Show it here"] or L["Show in place"]) end
    if dock.hint then dock.hint:SetShown(dock.inPlace) end
end

local function build_dock(frame)
    Kit.Tex(frame, C.row):SetAllPoints()
    dock.hint = Kit.Text(frame, 11, C.dim)
    dock.hint:SetPoint("CENTER")
    dock.hint:SetText(L["Showing where the reminder really appears."])
    dock.button = Kit.FlatButton(frame, L["Show in place"], 110, function()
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

-- The icon choices as pictures: click one to use it. set(key) saves the pick.
local ICON_TILE, ICON_GAP = 34, 4
local function icon_tiles(page, get, set)
    local tiles = {}
    local item = page:Add({
        tiles = tiles,
        refresh = function()
            for _, t in ipairs(tiles) do t.Paint() end
        end,
        place = function(y, width)
            local columns = math.max(1, math.floor((width - 16 + ICON_GAP) / (ICON_TILE + ICON_GAP)))
            for i, t in ipairs(tiles) do
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", 8 + (i - 1) % columns * (ICON_TILE + ICON_GAP),
                    -(y + 6 + math.floor((i - 1) / columns) * (ICON_TILE + ICON_GAP)))
            end
            return y + 6 + math.ceil(#tiles / columns) * (ICON_TILE + ICON_GAP) + 2
        end,
    })
    for i, c in ipairs(ns.ICON_CHOICES) do
        local t = CreateFrame("Button", nil, page.content)
        t:SetSize(ICON_TILE, ICON_TILE)
        local back = Kit.Tex(t, C.box) -- inside the outline, which would hide behind it
        back:SetPoint("TOPLEFT", 3, -3)
        back:SetPoint("BOTTOMRIGHT", -3, 3)
        t.icon = t:CreateTexture(nil, "ARTWORK")
        t.icon:SetPoint("TOPLEFT", 4, -4)
        t.icon:SetPoint("BOTTOMRIGHT", -4, 4)
        set_icon(t.icon, c.preview or c.texture)
        local ring = Kit.Outline(t, C.border)
        -- The picked one also wears the light of the game's checked buttons.
        local light = t:CreateTexture(nil, "OVERLAY")
        light:SetTexture("Interface\\Buttons\\CheckButtonHilight")
        light:SetBlendMode("ADD")
        light:SetAllPoints()
        local over = false
        t.Paint = function()
            local on = get() == c.key
            light:SetShown(on)
            ring((on or over) and C.gold or C.border)
            t.icon:SetAlpha((on or over) and 1 or 0.7)
        end
        t:SetScript("OnEnter", function()
            over = true
            t.Paint()
            GameTooltip:SetOwner(t, "ANCHOR_TOP")
            GameTooltip:AddLine(c.name)
            GameTooltip:Show()
        end)
        t:SetScript("OnLeave", function()
            over = false
            t.Paint()
            GameTooltip:Hide()
        end)
        t:SetScript("OnClick", function()
            set(c.key)
            item.refresh()
        end)
        t.key = c.key
        tiles[i] = t
        page:Index(c.name, L["Icon"], item)
    end
    page.probes[#page.probes + 1] = get -- so "Reset page" sees a changed icon
    return item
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

    page:Section(L["Presets"])
    page:Row(L["Start from a look"], L["Sets colors, frame, text and animation. Tweak anything after."], function(r)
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
    page:Cycler(L["Show in the preview"], L["Sample cooldowns, so you can style the busiest case."],
        function() return entries(ns.PREVIEW_CHOICES) end,
        function() return ns.previewMode or "single" end,
        function(k) ns.previewMode = k; changed() end, 180)

    page:Section(L["Text"])
    page:Edit(L["Reminder text"],
        L["Replaces every reminder title except custom titles set on the Timers page. Empty goes back to automatic titles. Press Enter to save."],
        function() return ns.get_message() end, function(t) ns.set_message(t) end, 220, ns.MAX_MESSAGE_LENGTH)
    pick(L["Show"], ns.DISPLAY_CHOICES, "display")
    pick(L["Font"], ns.FONT_CHOICES, "font")
    slide(L["Text size"], L["The lines under the title scale with it."], 10, 32, 1, "textSize", "%d")
    pick(L["Outline"], ns.OUTLINE_CHOICES, "textOutline")
    look_toggle("textShadow", L["Shadow"])
    color(L["Text color"], "textColor")

    page:Section(L["Frame"])
    pick(L["Style"], ns.FRAME_CHOICES, "frame")
    color(L["Background color"], "bgColor")
    slide(L["Background opacity"], nil, 0, 1, 0.05, "bgAlpha", "%.2f")
    look_toggle("border", L["Border"])
    color(L["Border color"], "borderColor")
    page:Slider(L["Size"], L["Scales the whole reminder. The preview strip shows at most 1.3x."],
        ns.MIN_SCALE, ns.MAX_SCALE, 0.1, function() return ns.get_scale() end,
        function(v) s.scale = v; ns.Popup_ApplyScale(); changed() end, fmt(L["%.1fx"]))

    page:Section(L["Icon"])
    icon_tiles(page, function() return s.icon end, function(k)
        s.icon = k
        changed()
    end)
    slide(L["Icon size"], nil, 16, 64, 2, "iconSize", "%d")
    pick(L["Position"], ns.ICON_POS_CHOICES, "iconPos")
    look_toggle("iconZoom", L["Zoom in"], L["Crops the border on the game's own icons."])

    page:Section(L["Animation"])
    pick(L["Animation"], ns.ANIM_CHOICES, "animation")
    slide(L["Speed"], nil, 0.5, 2, 0.25, "animSpeed", L["%.2fx"])
    pick(L["Stop animating"], ns.ANIM_STOP_CHOICES, "animStop", nil, L["The reminder stays; only the motion stops."])
    slide(L["Dim when idle"], L["Opacity 5 seconds after the mouse leaves. 1.00 never dims. Not in the preview."],
        0.2, 1, 0.05, "idleAlpha", "%.2f")

    page:Section(L["Layout and position"], L["these show the reminder in place"])
    pick(L["Details"], ns.LAYOUT_CHOICES, "layout")
    pick(L["Grow"], ns.GROW_CHOICES, "grow", 120, L["The other edge stays where you put it."], function()
        show_in_place()
        ns.Popup_Repin()
    end)
    look_toggle("locked", L["Lock position"], nil, show_in_place)
    look_toggle("snap", L["Snap to grid"], L["Lines up on an 8 pixel grid when you let go."], show_in_place)
    page:Row(L["Move"], L["Center keeps its height; Reset puts it back above the middle."], function(r)
        local holder = CreateFrame("Frame", nil, r)
        holder:SetSize(196, 26)
        local center = Kit.FlatButton(holder, L["Center"], 90, function()
            show_in_place()
            ns.Popup_Center()
        end)
        center:SetPoint("LEFT")
        local reset = Kit.FlatButton(holder, L["Reset"], 90, function()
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

    page:Section(L["Names"])
    page:Cycler(L["Character names"], L["Two characters with the same one are always shown with both."],
        function() return entries(ns.NAME_CHOICES) end,
        function() return s.charNames end,
        function(k)
            s.charNames = k
            ns.Update()
            refresh()
        end, 180)

    page:Section(L["Alts"])
    toggle(page, "remindAlts", L["Remind about your other characters"])
    toggle(page, "altDim", L["Quieter when only alts are ready"], L["Dimmer and still, since you can't craft it here."],
        nil, function() return s.remindAlts end)

    page:Section(L["Reagents"])
    toggle(page, "reagentCheck", L["Check reagents across characters"],
        L["Each character counts its bags and bank when you log in on it."],
        function(v) if v and ns.Reagents_Count then ns.Reagents_Count() end end)
    local info = page:Text("", 12, C.dim)
    local needs = row_list(page, {
        wraps = true,
        list = function() return s.reagentCheck and ns.ReagentNeeds and ns.ReagentNeeds() or {} end,
        make = function(parent)
            local r = text_row(parent, 92)
            r.mail = Kit.FlatButton(r, L["Mail"], 70, function()
                if r.need and ns.MailReagent(r.need) then refresh() end
            end)
            r.mail:SetPoint("RIGHT", -10, 0)
            return r
        end,
        fill = function(r, need)
            r.need = need
            r.text:SetText(string.format(L["%s needs %d %s"], need.char, need.need - need.have, need.name))
            local donors = {}
            for _, d in ipairs(need.donors) do donors[#donors + 1] = d.char .. " (" .. d.count .. ")" end
            r.note:SetText(string.format(L["For %s. Has %d. %s"], need.cooldown, need.have,
                #donors > 0 and L["Spares: %s"]:format(ns.short_list(donors, 3)) or L["No spares on other characters."]))
            r.mail:SetShown(ns.CanMail(need))
        end,
    })
    -- One line over the list saying where things stand.
    page:Add({
        refresh = function()
            local n = #(s.reagentCheck and ns.ReagentNeeds and ns.ReagentNeeds() or {})
            if not s.reagentCheck then
                info.fs:SetText(L["Turned off."])
            elseif n == 0 then
                info.fs:SetText(L["Nobody is short of reagents for their next craft."])
            elseif ns.mailOpen then
                info.fs:SetText(L["At the mailbox: Mail attaches the item and fills in the name."])
            else
                info.fs:SetText(L["Visit a mailbox on a character with spares to mail them."])
            end
        end,
        place = function(y) return y end,
    })
    page.needs = needs

    page:Section(L["Guild"], L["off by default"])
    toggle(page, "guildSync", L["Share cooldowns with your guild"],
        L["Guildmates who also run TransmuteReminder see your timers and you see theirs. Small hidden messages, never in combat or instances."],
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
                r.time:SetText(L["Ready"])
                r.time:SetTextColor(C.green[1], C.green[2], C.green[3])
            else
                r.time:SetText(ns.format_duration(it.expiry - GetServerTime()))
                r.time:SetTextColor(C.text[1], C.text[2], C.text[3])
            end
        end,
        empty = function()
            if not s.guildSync then return L["Turned off."] end
            if not ns.guild_name() then return L["This character isn't in a guild."] end
            return L["Nothing yet. Guildmates show up here once they log in with the addon and sync turned on."]
        end,
    })

    page:Section(L["Saved characters"])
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
            r.forget = Kit.FlatButton(r, L["Forget"], 80, function()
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
            r.text:SetText(ns.escape_pipes(ns.short_name(it.ckey)) .. (it.ckey == ns.mykey and L["  (this character)"] or ""))
            local seen
            if it.ckey == ns.mykey then
                seen = L["online now"]
            elseif type(it.c.lastSeen) == "number" then
                local days = math.floor((GetServerTime() - it.c.lastSeen) / 86400)
                seen = days < 1 and L["seen today"] or days == 1 and L["seen 1 day ago"]
                    or string.format(L["seen %d days ago"], days)
            else
                seen = L["not seen since this was added"]
            end
            r.note:SetText(n == 1 and L["1 cooldown, %s"]:format(seen) or string.format(L["%d cooldowns, %s"], n, seen))
            r.forget:SetShown(it.ckey ~= ns.mykey)
        end,
    })
    page:Toggle("autoForget", L["Forget characters not seen in 90 days"], L["Checked at login. Useful after deleting characters."])
    page:Row(L["Recipes from dropped professions"], L["Happens on its own when you drop a profession."], function(r)
        return Kit.FlatButton(r, L["Clean up"], 90, function() ns.CleanupRecipes(true); refresh() end)
    end)
end

---------------------------------------------------------------------------
-- Clicks and more
---------------------------------------------------------------------------

local function build_more(page)
    local s = ns.s
    page:Section(L["Clicks"])
    toggle(page, "clickCrafts", L["Left-click crafts"],
        L["The first click opens the profession to the recipe, the second crafts. One click if it's already open."],
        function() ns.awaitingCraft = nil end)
    page:Toggle("clickOpens", L["Left-click opens the recipe"],
        L["When crafting is off. Off too: left-click dismisses."], nil, function() return not s.clickCrafts end)
    page:Slider(L["Snooze length"], L["Right-click the reminder to snooze. 0 dismisses instead."],
        0, 60, 5, function() return s.snoozeMinutes end, function(v) s.snoozeMinutes = v end, fmt(L["%d min"]))

    page:Section(L["Minimap"])
    page:Check(L["Minimap button"], L["Left-click opens this window. Right-click scans the open profession window and lists your timers."],
        function() return not s.minimapHide end,
        function(v)
            s.minimapHide = not v
            ns.Minimap_Update()
        end)

    page:Toggle("minimapScanLeft", L["Swap the minimap button's clicks"],
        L["On: left-click scans and right-click opens this window. Also for the AddOn Compartment entry."])

    page:Section(L["Commands"])
    page:Table({
        { "/tmr", L["your timers and every command"] },
        { "/tmr test", L["preview the reminder"] },
        { "/tmr summary", L["what's ready and what's next"] },
        { "/tmr guild", L["your guildmates' cooldowns"] },
        { "/tmr scan", L["read the open profession window"] },
        { "/tmr options", L["open this window"] },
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
        { key = "timers", icon = MEDIA .. "cd_hourglass",
            label = L["Timers"], subtitle = L["Every cooldown on every character."], build = build_timers,
            tick = function(page) if page.Tick then page.Tick() end end },
        { key = "alerts", icon = "Interface\\Icons\\INV_Misc_Bell_01",
            label = L["Notifications"], subtitle = L["The notification panel, sound, chat messages and when the reminder shows."],
            build = build_alerts },
        { key = "look", icon = MEDIA .. "cd_vial",
            label = L["Look"], subtitle = L["How the reminder looks. The preview stays up while you edit."],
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
        { key = "characters", icon = "Interface\\Icons\\INV_Misc_GroupLooking",
            label = L["Characters"], subtitle = L["Alts, reagents across characters, and saved characters."],
            build = build_characters },
        { key = "more", icon = "Interface\\Icons\\INV_Gizmo_02",
            label = L["Clicks and more"], subtitle = L["Clicks, the minimap button and commands."], build = build_more },
    },
    footer = { { L["Test"], 90, function() ns.Preview() end } },
    -- "Reset page" and its undo: everything that draws from the settings follows.
    defaults = ns.DEFAULTS,
    onReset = function(key)
        local s = ns.s
        ns.Popup_ApplyScale()
        ns.Minimap_Update()
        if s.reagentCheck and ns.Reagents_Count then ns.Reagents_Count() end
        if s.guildSync and ns.Guild_Start then ns.Guild_Start() end
        ns.Update()
        if key == "look" then ns.Preview() end
    end,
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
    version = Kit.Version("TransmuteReminder"),
    suite = "TransmuteReminder",
    boxes = true,
    lookPage = "look", -- the menu's own look sits with the reminder's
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
        ns.print(L["settings open after combat."])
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

-- The other Forever addons' settings windows offer this one at the foot of their menu.
Kit.RegisterSuite({ key = "TransmuteReminder", title = "TransmuteReminder", icon = Kit.BadgeIcon("TransmuteReminder"),
    open = function() ns.Settings_Open() end, window = function() return S end })
