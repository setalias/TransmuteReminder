-- TransmuteReminder: the settings window.
--
-- A standalone window (not Blizzard's settings panel): the banner and page
-- list on the left, the selected page's title and settings on the right. Six
-- pages: Timers, Alerts, Look, Panel, Characters, Clicks and more. Opens from
-- the minimap button, /tmr options and the AddOn Compartment. Everything is
-- drawn here with flat
-- textures; media/ holds the check mark, chevron, close X, slider dot, fade and banner.
--
-- Pages are built the first time they are shown. Each control registers a
-- refresh function, run whenever its page is shown or a setting changes.

local ADDON_NAME, ns = ...

local MEDIA = "Interface\\AddOns\\TransmuteReminder\\media\\"
local W, H = 780, 560
local MIN_W, MIN_H, MAX_W, MAX_H = 660, 500, 1200, 900
local HEADER_H, NAV_W, FOOTER_H = 92, 220, 46   -- top band, left column, footer
local ROW_H, PAD = 30, 20
local CONTENT_W = W - NAV_W - 2 * PAD - 8

-- Font sizes: compact, so pages fit without scrolling.
local FONT = { title = 20, subtitle = 11, nav = 12, section = 10, label = 12, note = 10, small = 11, button = 11 }

-- Colors, from the logo: deep purple, gold, amber.
local C = {
    bg = { 0.067, 0.055, 0.094, 0.97 },
    panel = { 0.098, 0.082, 0.137, 1 },
    row = { 1, 1, 1, 0.03 },
    line = { 1, 1, 1, 0.08 },
    border = { 0.32, 0.27, 0.40, 1 },
    gold = { 1, 0.80, 0.30, 1 },
    accent = { 0.55, 0.38, 0.85, 1 },
    text = { 0.92, 0.90, 0.95, 1 },
    dim = { 0.60, 0.57, 0.66, 1 },
    green = { 0.45, 0.90, 0.45, 1 },
}

local win
local pages, navButtons = {}, {}
local refreshers = {}
local current

---------------------------------------------------------------------------
-- Small drawing helpers
---------------------------------------------------------------------------

local function tex(parent, color, layer)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    return t
end

-- A texture that fades from color on the left to clear on the right, along a
-- soft curve (media/fade) so it has no hard edge where it ends.
local function fade(parent, color, layer)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND")
    t:SetTexture(MEDIA .. "fade")
    t:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return t
end

-- A 1px outline drawn with four textures; returns a function to recolor it.
local function outline(f, color)
    local edges = {}
    for i = 1, 4 do edges[i] = tex(f, color, "BORDER") end
    edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
    edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
    edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
    edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
    return function(c)
        for _, e in ipairs(edges) do e:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
    end
end

local function text(parent, size, color, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, flags or "")
    fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    fs:SetJustifyH("LEFT")
    return fs
end

local function refresh_all()
    for _, fn in ipairs(refreshers) do fn() end
end
ns.Settings_Refresh = function()
    if win and win:IsShown() then refresh_all() end
end

---------------------------------------------------------------------------
-- Controls. Each takes the row frame it sits on and anchors to its right edge.
---------------------------------------------------------------------------

local function flat_button(parent, label, width, onclick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 26)
    local bg = tex(b, C.panel)
    bg:SetAllPoints()
    local paint = outline(b, C.border)
    b.label = text(b, FONT.button, C.text)
    b.label:SetPoint("CENTER")
    b.label:SetText(label)
    b:SetScript("OnEnter", function() paint(C.gold) end)
    b:SetScript("OnLeave", function() paint(C.border) end)
    b:SetScript("OnClick", onclick)
    return b
end

-- A clean square checkbox: dark box, purple fill and white check when on.
local function checkbox(parent, get, set, enabled)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    local bg = tex(b, { 0.04, 0.03, 0.06, 1 })
    bg:SetAllPoints()
    local fill = tex(b, C.accent, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    local mark = b:CreateTexture(nil, "OVERLAY")
    mark:SetTexture(MEDIA .. "check")
    mark:SetPoint("TOPLEFT", 1, -1)
    mark:SetPoint("BOTTOMRIGHT", -1, 1)
    local paint = outline(b, C.border)
    local function show()
        local on = get() and true or false
        local active = not enabled or enabled()
        fill:SetShown(on)
        mark:SetShown(on)
        b:SetAlpha(active and 1 or 0.35)
        b:SetEnabled(active)
        -- A row whose option depends on another is dimmed with it.
        if b.rowFrame then
            b.rowFrame.label:SetAlpha(active and 1 or 0.45)
            if b.rowFrame.note then b.rowFrame.note:SetAlpha(active and 1 or 0.45) end
        end
    end
    b:SetScript("OnClick", function()
        set(not get())
        -- Other options may depend on this one, so refresh them all.
        refresh_all()
    end)
    b:SetScript("OnEnter", function() paint(C.gold) end)
    b:SetScript("OnLeave", function() paint(C.border) end)
    refreshers[#refreshers + 1] = show
    b.show = show
    b.isCheck = true
    b.rowFrame = false
    return b
end

-- Slider with a value box. fmt formats the box; the box accepts typed values.
local function slider(parent, min, max, step, get, set, fmt)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(230, 22)
    local sl = CreateFrame("Slider", nil, holder)
    sl:SetOrientation("HORIZONTAL")
    sl:SetSize(160, 14)
    sl:SetPoint("LEFT")
    sl:SetMinMaxValues(min, max)
    sl:SetValueStep(step)
    sl:SetObeyStepOnDrag(true)
    local track = tex(sl, { 1, 1, 1, 0.12 }, "BACKGROUND")
    track:SetHeight(4)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    sl:SetThumbTexture(MEDIA .. "dot")
    local thumb = sl:GetThumbTexture()
    if thumb then
        thumb:SetSize(14, 14)
        thumb:SetVertexColor(C.gold[1], C.gold[2], C.gold[3])
    end

    local box = CreateFrame("EditBox", nil, holder)
    box:SetSize(54, 22)
    box:SetPoint("RIGHT")
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetJustifyH("CENTER")
    local boxbg = tex(box, { 0.04, 0.03, 0.06, 1 })
    boxbg:SetAllPoints()
    outline(box, C.border)

    local updating = false
    local function show()
        updating = true
        sl:SetValue(get())
        updating = false
        if not box:HasFocus() then box:SetText(string.format(fmt, get())) end
    end
    sl:SetScript("OnValueChanged", function(_, value, userInput)
        if updating then return end
        value = math.floor(value / step + 0.5) * step
        box:SetText(string.format(fmt, value))
        if userInput then set(value) end
    end)
    box:SetScript("OnEnterPressed", function(self)
        local n = tonumber((self:GetText() or ""):match("[%d%.]+"))
        if n then
            n = math.min(max, math.max(min, math.floor(n / step + 0.5) * step))
            set(n)
        end
        self:ClearFocus()
        show()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); show() end)
    refreshers[#refreshers + 1] = show
    holder.slider, holder.box = sl, box
    return holder
end

-- Dropdown: a flat button showing the current choice; click opens a menu.
-- A choice's name with its picture in front, when it has one, so lists of
-- icons can be judged at a glance. The game's icons get their border cropped.
local function with_picture(c)
    local t = c.preview or c.texture
    if not t then return c.name end
    local crop = ns.IsGameIcon and ns.IsGameIcon(t) and ":0:0:64:64:5:59:5:59" or ""
    return "|T" .. t .. ":18:18" .. crop .. "|t  " .. c.name
end

local function dropdown(parent, list_fn, get, set, width)
    local b = flat_button(parent, "", width or 200, nil)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 10, 0)
    b.label:SetPoint("RIGHT", -24, 0)
    local arrow = b:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(MEDIA .. "arrow")
    arrow:SetSize(14, 14)
    arrow:SetPoint("RIGHT", -8, 0)
    arrow:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
    local function show()
        local key, pick = get(), nil
        for _, c in ipairs(list_fn()) do
            if c.key == key then pick = c end
        end
        pick = pick or list_fn()[1]
        b.label:SetText(pick and with_picture(pick) or "")
    end
    b:SetScript("OnClick", function(self)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
        MenuUtil.CreateContextMenu(self, function(_, root)
            for _, c in ipairs(list_fn()) do
                local key = c.key
                root:CreateRadio(with_picture(c), function() return get() == key end, function()
                    set(key)
                    show()
                end)
            end
        end)
    end)
    refreshers[#refreshers + 1] = show
    b.show = show
    return b
end

-- A dropdown with < and > buttons either side, to step through the choices
-- one click at a time and see each on the reminder straight away.
local function cycler(parent, list_fn, get, set, width)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize((width or 200) + 2 * 30, 26)
    local dd = dropdown(box, list_fn, get, set, width)
    dd:SetPoint("CENTER")
    local function step(dir)
        local list, at = list_fn(), 1
        if #list == 0 then return end
        for i, c in ipairs(list) do
            if c.key == get() then at = i end
        end
        set(list[(at - 1 + dir) % #list + 1].key)
        dd.show()
    end
    for _, side in ipairs({ { -1, "LEFT", -math.pi / 2 }, { 1, "RIGHT", math.pi / 2 } }) do
        local dir = side[1]
        local btn = flat_button(box, "", 26, function() step(dir) end)
        btn:SetPoint(side[2])
        local a = btn:CreateTexture(nil, "OVERLAY")
        a:SetTexture(MEDIA .. "arrow")
        a:SetSize(14, 14)
        a:SetPoint("CENTER")
        a:SetRotation(side[3])
        a:SetVertexColor(C.dim[1], C.dim[2], C.dim[3])
    end
    box.show = dd.show
    return box
end

local function editbox(parent, width, maxLetters, get, apply)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 24)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlight")
    box:SetTextInsets(8, 8, 0, 0)
    if maxLetters then box:SetMaxLetters(maxLetters) end
    local bg = tex(box, { 0.04, 0.03, 0.06, 1 })
    bg:SetAllPoints()
    local paint = outline(box, C.border)
    box:SetScript("OnEditFocusGained", function() paint(C.gold) end)
    box:SetScript("OnEditFocusLost", function() paint(C.border) end)
    box:SetScript("OnEnterPressed", function(self)
        apply(self:GetText() or "")
        self:SetText(get())
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText(get())
        self:ClearFocus()
    end)
    refreshers[#refreshers + 1] = function()
        if not box:HasFocus() then box:SetText(get()) end
    end
    return box
end

local function color_swatch(parent, get, set)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(40, 22)
    local sw = tex(b, { 1, 1, 1, 1 }, "ARTWORK")
    sw:SetPoint("TOPLEFT", 2, -2)
    sw:SetPoint("BOTTOMRIGHT", -2, 2)
    local paint = outline(b, C.border)
    local function show()
        local c = get()
        sw:SetColorTexture(c[1], c[2], c[3], 1)
    end
    b:SetScript("OnEnter", function() paint(C.gold) end)
    b:SetScript("OnLeave", function() paint(C.border) end)
    b:SetScript("OnClick", function()
        local c = get()
        local info = {
            r = c[1], g = c[2], b = c[3], hasOpacity = false,
            swatchFunc = function()
                local r, g, bl = ColorPickerFrame:GetColorRGB()
                set({ r, g, bl })
                show()
            end,
            cancelFunc = function(prev)
                if type(prev) == "table" and prev.r then
                    set({ prev.r, prev.g, prev.b })
                    show()
                end
            end,
        }
        if ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow(info)
        end
    end)
    refreshers[#refreshers + 1] = show
    return b
end

---------------------------------------------------------------------------
-- Page layout: section headers and label-left / control-right rows.
---------------------------------------------------------------------------

-- Pages stack sections, rows and blocks in page.flow. layout() places them
-- top to bottom; a row grows when its label or note wraps in a narrow window,
-- so nothing is cut off. It runs again whenever the window is resized.
local function layout(page)
    local y = 0
    for _, it in ipairs(page.flow) do
        if it.kind == "section" then
            it.fs:ClearAllPoints()
            it.fs:SetPoint("TOPLEFT", 4, -(y + 14))
            it.line:ClearAllPoints()
            it.line:SetPoint("TOPLEFT", 0, -(y + 30))
            it.line:SetPoint("TOPRIGHT", 0, -(y + 30))
            y = y + 36
        elseif it.kind == "row" then
            local r = it.frame
            local block = r.label:GetStringHeight() or 14
            if r.note then block = block + 2 + (r.note:GetStringHeight() or 12) end
            local h = math.max(ROW_H, math.ceil(block) + 10)
            r:SetHeight(h)
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", 10, -math.floor((h - block) / 2))
            r.label:SetPoint("RIGHT", r.textRight, "LEFT", -12, 0)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("TOPRIGHT", 0, -y)
            y = y + h + 2
        else
            it.frame:ClearAllPoints()
            it.frame:SetPoint("TOPLEFT", it.x or 0, -(y + (it.pad or 0)))
            if it.full then it.frame:SetPoint("RIGHT", page.content, "RIGHT", -(it.x or 0), 0) end
            y = y + (it.h or 0)
        end
    end
    page.y = y
    page.content:SetHeight(y + 10)
    if page.afterLayout then page.afterLayout(y) end
    return y
end

local function relayout(page)
    layout(page)
    -- Wrapped text measures right only after the game lays it out; check again.
    C_Timer.After(0, function() layout(page) end)
end

local function new_page(key, title, subtitle)
    local scroll = CreateFrame("ScrollFrame", nil, win.body)
    scroll:SetPoint("TOPLEFT", PAD, -14)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 10)
    scroll:SetScrollChild(content)
    local page = { key = key, title = title, subtitle = subtitle, scroll = scroll, content = content, y = 0, flow = {} }
    scroll:SetScript("OnSizeChanged", function(_, w)
        if w and w > 0 then
            content:SetWidth(w)
            relayout(page)
        end
    end)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, content:GetHeight() - self:GetHeight())
        local v = math.min(maxScroll, math.max(0, self:GetVerticalScroll() - delta * 40))
        self:SetVerticalScroll(v)
    end)
    scroll:Hide()
    pages[key] = page
    return page
end

-- A section heading, with an optional quiet hint in grey to its right.
local function section(page, label, aside)
    local fs = text(page.content, FONT.section, C.gold)
    fs:SetText(string.upper(label))
    if aside then
        local hint = text(page.content, FONT.note, C.dim)
        hint:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 10, 0)
        hint:SetText(aside)
    end
    local line = tex(page.content, C.line, "ARTWORK")
    line:SetHeight(1)
    page.flow[#page.flow + 1] = { kind = "section", fs = fs, line = line }
    layout(page)
end

-- A block of anything else (help text, a custom list) h pixels tall.
local function block(page, frame, h, opts)
    opts = opts or {}
    page.flow[#page.flow + 1] = { kind = "block", frame = frame, h = h, x = opts.x, pad = opts.pad, full = opts.full }
    layout(page)
end

-- A row: label on the left, control (made by make(row)) on the right. The
-- label and note wrap before the control instead of running under it.
local function row(page, label, make, note)
    local r = CreateFrame("Frame", nil, page.content)
    r:SetHeight(ROW_H)
    local hl = tex(r, C.row)
    hl:SetAllPoints()
    hl:Hide()
    r:EnableMouse(true)
    r:SetScript("OnEnter", function() hl:Show() end)
    r:SetScript("OnLeave", function() hl:Hide() end)
    r.label = text(r, FONT.label, C.text)
    r.label:SetWordWrap(true)
    r.label:SetText(label)
    r.note = false
    if note then
        r.note = text(r, FONT.note, C.dim)
        r.note:SetWordWrap(true)
        r.note:SetPoint("TOPLEFT", r.label, "BOTTOMLEFT", 0, -2)
        r.note:SetPoint("RIGHT", r.label, "RIGHT", 0, 0)
        r.note:SetText(note)
    end
    local control = make and make(r)
    if control then
        control:ClearAllPoints()
        control:SetPoint("RIGHT", r, "RIGHT", -10, 0)
        -- Clicking anywhere on a checkbox row toggles it.
        if control.isCheck then
            control.rowFrame = r
            control.show()
            r:SetScript("OnMouseUp", function()
                if control:IsEnabled() then control:Click() end
            end)
        end
        r.textRight = control
    else
        local edge = r:CreateTexture(nil, "BACKGROUND")
        edge:SetSize(1, 1)
        edge:SetPoint("RIGHT", r, "RIGHT", 2, 0)
        r.textRight = edge
    end
    r.control = control
    page.flow[#page.flow + 1] = { kind = "row", frame = r }
    layout(page)
    return r
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------

local builders = {}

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
local function icon_menu(owner, item, after)
    if not (item and MenuUtil and MenuUtil.CreateContextMenu) then return end
    local s = ns.s
    local function pick(k)
        s.cdIcons[item.key] = k
        after()
        ns.Update()
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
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

builders.timers = function(page)
    local s = ns.s
    section(page, "Your cooldowns", "click an icon or name to customize")
    local startY = page.y
    local rows = {}
    local none = text(page.content, FONT.label, C.dim)
    none:SetPoint("TOPLEFT", 10, -(startY + 8))
    none:SetText("Nothing yet. " .. ns.OpenHint() .. " on each crafter.")

    local function show()
        local list = all_timers()
        local now = GetServerTime()
        none:SetShown(#list == 0)
        for i, it in ipairs(list) do
            local r = rows[i]
            if not r then
                r = CreateFrame("Frame", nil, page.content)
                r:SetHeight(ROW_H)
                r:SetPoint("TOPLEFT", 0, -(startY + (i - 1) * (ROW_H + 2)))
                r:SetPoint("TOPRIGHT", 0, -(startY + (i - 1) * (ROW_H + 2)))
                local bg = tex(r, C.row)
                bg:SetAllPoints()
                -- The icon is a button: click it to pick this cooldown's icon.
                r.iconBtn = CreateFrame("Button", nil, r)
                r.iconBtn:SetSize(26, 26)
                r.iconBtn:SetPoint("LEFT", 6, 0)
                local clear = { 0, 0, 0, 0 }
                local ring = outline(r.iconBtn, clear)
                r.icon = r.iconBtn:CreateTexture(nil, "ARTWORK")
                r.icon:SetSize(22, 22)
                r.icon:SetPoint("CENTER")
                r.iconBtn:SetScript("OnEnter", function() ring(C.gold) end)
                r.iconBtn:SetScript("OnLeave", function() ring(clear) end)
                r.iconBtn:SetScript("OnClick", function(self) icon_menu(self, r.item, show) end)
                r.name = text(r, FONT.label, C.text)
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
                local ebg = tex(r.edit, { 0.04, 0.03, 0.06, 1 })
                ebg:SetAllPoints()
                outline(r.edit, C.gold)
                r.placeholder = text(r.edit, FONT.note, C.dim)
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
                    show()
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
                r.char = text(r, FONT.small, C.dim)
                r.char:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
                r.time = text(r, FONT.label, C.text)
                r.time:SetJustifyH("RIGHT")
                r.time:SetPoint("RIGHT", -44, 0)
                -- Shows the reminder for just this cooldown, with its icon and text.
                r.test = flat_button(r, "Test", 46, function() if r.item then ns.Preview(r.item) end end)
                r.test:SetHeight(20)
                r.test.label:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", FONT.note, "")
                r.test:SetPoint("RIGHT", -150, 0)
                r.check = checkbox(r, function() return not s.disabled[r.key] end, function(v)
                    s.disabled[r.key] = (not v) or nil
                    ns.Update()
                end)
                r.check:SetPoint("RIGHT", -12, 0)
                rows[i] = r
            end
            r.key, r.item = it.key, it
            local icon = ns.ListIcon(it)
            r.icon:SetTexture(icon)
            if ns.IsGameIcon(icon) then r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else r.icon:SetTexCoord(0, 1, 0, 1) end
            local own = s.cdTexts[it.key]
            r.name:SetText(ns.escape_pipes(ns.short_label(it))
                .. (own and ("  |cff8a8494\"" .. ns.escape_pipes(own) .. "\"|r") or ""))
            r.char:SetText(it.char ~= "" and ns.escape_pipes(it.char) or "")
            if it.ready then
                r.time:SetText("Ready")
                r.time:SetTextColor(C.green[1], C.green[2], C.green[3])
            else
                r.time:SetText(ns.format_duration(it.expiry - now))
                r.time:SetTextColor(C.text[1], C.text[2], C.text[3])
            end
            r.check.show()
            r:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        local n = math.max(1, #list)
        page.timersEnd = startY + n * (ROW_H + 2)
        local profH = page.showProfessions and page.showProfessions() or 0
        page.content:SetHeight(page.timersEnd + 70 + profH)
        if page.actions then
            page.actions:ClearAllPoints()
            page.actions:SetPoint("TOPLEFT", 0, -(page.timersEnd + 14))
        end
    end

    local actions = CreateFrame("Frame", nil, page.content)
    actions:SetSize(CONTENT_W, 56)
    local scan = flat_button(actions, "Scan profession window", 200, function() ns.scan(true); show() end)
    scan:SetPoint("TOPLEFT", 0, -15)
    local hint = text(actions, FONT.note, C.dim)
    -- Beside the button; wraps instead of running off a narrow window.
    hint:SetPoint("LEFT", scan, "RIGHT", 14, 0)
    hint:SetPoint("RIGHT", page.content, "RIGHT", -10, 0)
    hint:SetWordWrap(true)
    hint:SetText("Untick a cooldown to stop its reminders.")
    page.actions = actions

    -- This character's professions with cooldowns: when each window was last
    -- read, with an Open button for any that still needs reading.
    local profHead = text(actions, FONT.section, C.gold)
    profHead:SetPoint("TOPLEFT", 0, -64)
    profHead:SetText("THIS CHARACTER'S PROFESSIONS")
    local profAside = text(actions, FONT.note, C.dim)
    profAside:SetPoint("BOTTOMLEFT", profHead, "BOTTOMRIGHT", 10, 0)
    profAside:SetText("open each window once")
    local profLine = tex(actions, C.line, "ARTWORK")
    profLine:SetHeight(1)
    profLine:SetPoint("TOPLEFT", profHead, "BOTTOMLEFT", 0, -6)
    profLine:SetPoint("RIGHT", page.content, "RIGHT", 0, 0)
    local profRows = {}
    local canOpen = C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill and true or false

    local function prof_row(i)
        local r = profRows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, actions)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 0, -(84 + (i - 1) * (ROW_H + 2)))
        r:SetPoint("RIGHT", page.content, "RIGHT", 0, 0)
        local bg = tex(r, C.row)
        bg:SetAllPoints()
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22)
        r.icon:SetPoint("LEFT", 8, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = text(r, FONT.label, C.text)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
        r.status = text(r, FONT.small, C.dim)
        r.status:SetPoint("LEFT", r.name, "RIGHT", 12, 0)
        r.open = flat_button(r, "Open", 70, function()
            if r.skillLine then ns.OpenProfessionWindow(r.skillLine) end
        end)
        r.open:SetPoint("RIGHT", -8, 0)
        profRows[i] = r
        return r
    end

    -- Draws the rows and returns the height they add to the page.
    page.showProfessions = function()
        local open = ns.tradeOpen and ns.open_profession and ns.open_profession()
        scan.label:SetText(open and ("Scan " .. open .. " window") or "Scan profession window")
        local list = ns.ProfessionStatus()
        local now = GetServerTime()
        profHead:SetShown(#list > 0)
        profAside:SetShown(#list > 0)
        profLine:SetShown(#list > 0)
        for i, p in ipairs(list) do
            local r = prof_row(i)
            r.skillLine = p.skillLine
            r.icon:SetTexture(p.icon or (MEDIA .. "icon"))
            r.name:SetText(ns.escape_pipes(p.name))
            local color, status = C.dim, "Not read yet"
            if p.item then
                local salt = ns.me.cooldowns["i:" .. ns.SALT_SHAKER]
                status = salt and "Salt Shaker read from your bags"
                    or "Keep your Salt Shaker in your bags, no window needed"
            elseif p.scanned then
                local ago = now - p.scanned
                status = ago < 60 and "Read just now" or ("Read " .. ns.format_duration(ago) .. " ago")
            else
                color = C.gold
            end
            r.status:SetText(status)
            r.status:SetTextColor(color[1], color[2], color[3])
            r.open:SetShown(canOpen and not p.item and not p.scanned)
            r:Show()
        end
        for i = #list + 1, #profRows do profRows[i]:Hide() end
        actions:SetHeight(#list > 0 and (84 + #list * (ROW_H + 2)) or 56)
        return #list > 0 and (16 + #list * (ROW_H + 2)) or 0
    end

    refreshers[#refreshers + 1] = show
    page.tick = show
    page.afterLayout = function() show() end
end

builders.alerts = function(page)
    local s = ns.s
    section(page, "Notification panel")
    row(page, "Show the notification panel", function(r)
        return checkbox(r, function() return s.panel end, function(v) s.panel = v; ns.Update() end)
    end, "A small always-on list of every cooldown and its time left.")
    row(page, "Include alts", function(r)
        return checkbox(r, function() return s.panelAlts end, function(v) s.panelAlts = v; ns.Update() end,
            function() return s.panel end)
    end, "Turn on the panel first.")
    row(page, "Lock the panel", function(r)
        return checkbox(r, function() return s.panelLocked end, function(v) s.panelLocked = v end,
            function() return s.panel end)
    end)
    row(page, "Panel position", function(r)
        return flat_button(r, "Reset", 90, function() if ns.Panel_ResetPosition then ns.Panel_ResetPosition() end end)
    end)

    section(page, "Sound and snooze")
    row(page, "Sound", function(r)
        local dd = cycler(r, function() return ns.available_sounds() end,
            function() return s.sound end,
            function(k) s.sound = k; ns.play_sound(k) end, 180)
        return dd
    end)
    row(page, "Snooze length", function(r)
        return slider(r, 0, 60, 5, function() return s.snoozeMinutes end,
            function(v) s.snoozeMinutes = v end, "%d min")
    end, "Right-click the reminder to snooze. 0 dismisses instead.")
    row(page, "Repeat every", function(r)
        return slider(r, 0, 30, 1, function() return s.repeatMinutes end,
            function(v) s.repeatMinutes = v end, "%d min")
    end, "Plays the sound again while a cooldown is ready. 0 is off.")

    section(page, "When to show")
    row(page, "Hide in combat", function(r)
        return checkbox(r, function() return s.hideCombat end, function(v) s.hideCombat = v; ns.Update() end)
    end)
    row(page, "Hide in instances", function(r)
        return checkbox(r, function() return s.hideInstance end, function(v) s.hideInstance = v; ns.Update() end)
    end)
    row(page, "Hide in groups", function(r)
        return checkbox(r, function() return s.hideGroup end, function(v) s.hideGroup = v; ns.Update() end)
    end)
    row(page, "Remind about your other characters", function(r)
        return checkbox(r, function() return s.remindAlts end, function(v) s.remindAlts = v; ns.Update() end)
    end)
    row(page, "Quieter when only alts are ready", function(r)
        return checkbox(r, function() return s.altDim end, function(v) s.altDim = v; ns.Update() end)
    end, "Dimmer and still, since you can't craft it here.")

    section(page, "Chat messages", "all off by default")
    row(page, "When a cooldown is ready", function(r)
        return checkbox(r, function() return s.chat end, function(v) s.chat = v end)
    end)
    row(page, "Heads-up before ready", function(r)
        return dropdown(r, function() return ns.EARLY_CHOICES end,
            function() return s.earlyWarn end, function(k) s.earlyWarn = k end, 160)
    end, "One line per cooldown, a while before it's ready.")
    row(page, "Summary at login", function(r)
        return checkbox(r, function() return s.loginSummary end, function(v) s.loginSummary = v end)
    end, "One chat line: what's ready and what's next, on every character.")

    section(page, "What to track")
    row(page, "Dedicated Study", function(r)
        return checkbox(r, function() return s.dedicatedStudy end, function(v) s.dedicatedStudy = v; ns.Update() end)
    end, "The 23 hour legacy perk. Picked up the next time you use it.")
    row(page, "Ignore cooldowns named", function(r)
        return editbox(r, 220, 200, function() return s.ignore or "" end, function(t)
            s.ignore = t
            ns.Update()
            refresh_all()
        end)
    end, "Part of a name is enough. Separate with commas. Press Enter.")

    section(page, "Broker bars")
    row(page, "Show timers as broker text", function(r)
        return checkbox(r, function() return s.brokerText end, function(v) s.brokerText = v; ns.Update() end)
    end, "Titan Panel, ElvUI and other broker bars show \"2 ready, next 3h 10m\".")
end

builders.characters = function(page)
    local s = ns.s
    local pool = { needs = {}, chars = {} }
    local dyn = {}   -- texts and rows placed by show()

    section(page, "Reagents")
    row(page, "Check reagents across characters", function(r)
        return checkbox(r, function() return s.reagentCheck end, function(v)
            s.reagentCheck = v
            if v and ns.Reagents_Count then ns.Reagents_Count() end
            refresh_all()
        end)
    end, "Each character counts its bags and bank when you log in on it.")
    local startY = page.y

    local function label(key, size, color)
        local fs = dyn[key]
        if not fs then
            fs = text(page.content, size, color)
            dyn[key] = fs
        end
        return fs
    end

    local function need_row(i)
        local r = pool.needs[i]
        if r then return r end
        r = CreateFrame("Frame", nil, page.content)
        r:SetHeight(ROW_H)
        local bg = tex(r, C.row)
        bg:SetAllPoints()
        r.text = text(r, FONT.label, C.text)
        r.text:SetWordWrap(true)
        r.note = text(r, FONT.note, C.dim)
        r.note:SetWordWrap(true)
        r.note:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -2)
        r.note:SetPoint("RIGHT", r.text, "RIGHT", 0, 0)
        r.rightGap = 92
        r.mail = flat_button(r, "Mail", 70, function()
            if r.need and ns.MailReagent(r.need) then refresh_all() end
        end)
        r.mail:SetPoint("RIGHT", -10, 0)
        pool.needs[i] = r
        return r
    end

    local function char_row(i)
        local r = pool.chars[i]
        if r then return r end
        r = CreateFrame("Frame", nil, page.content)
        r:SetHeight(ROW_H)
        local bg = tex(r, C.row)
        bg:SetAllPoints()
        r.text = text(r, FONT.label, C.text)
        r.text:SetWordWrap(true)
        r.note = text(r, FONT.note, C.dim)
        r.note:SetWordWrap(true)
        r.note:SetPoint("TOPLEFT", r.text, "BOTTOMLEFT", 0, -2)
        r.note:SetPoint("RIGHT", r.text, "RIGHT", 0, 0)
        r.rightGap = 102
        r.forget = flat_button(r, "Forget", 80, function()
            if r.ckey and r.ckey ~= ns.mykey then
                ns.acct.chars[r.ckey] = nil
                ns.prune_flags()
                ns.Update()
                refresh_all()
            end
        end)
        r.forget:SetPoint("RIGHT", -10, 0)
        pool.chars[i] = r
        return r
    end

    -- Places a list row at y and returns its height: taller when its text wraps.
    local function place(r, y)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", 0, -y)
        r.text:ClearAllPoints()
        r.text:SetPoint("TOPLEFT", 10, 0)
        r.text:SetPoint("RIGHT", r, "RIGHT", -r.rightGap, 0)
        local blockH = (r.text:GetStringHeight() or 14) + 2 + (r.note:GetStringHeight() or 12)
        local h = math.max(ROW_H, math.ceil(blockH) + 10)
        r:SetHeight(h)
        r.text:SetPoint("TOPLEFT", 10, -math.floor((h - blockH) / 2))
        r:Show()
        return h
    end

    local extras = CreateFrame("Frame", nil, page.content)
    extras:SetHeight(ROW_H * 2 + 4)
    local ex = { content = extras, flow = {}, y = 0 }
    row(ex, "Forget characters not seen in 90 days", function(r)
        return checkbox(r, function() return s.autoForget end, function(v) s.autoForget = v end)
    end, "Checked at login. Useful after deleting characters.")
    row(ex, "Recipes from dropped professions", function(r)
        return flat_button(r, "Clean up", 90, function() ns.CleanupRecipes(true); refresh_all() end)
    end, "Also happens on its own when you open a profession.")

    local function show()
        local y = startY
        -- Reagents
        local needs = ns.ReagentNeeds and ns.ReagentNeeds() or {}
        local info = label("needsInfo", 12, C.dim)
        info:ClearAllPoints()
        info:SetPoint("TOPLEFT", 10, -(y + 4))
        info:SetPoint("RIGHT", page.content, "RIGHT", -10, 0)
        if not s.reagentCheck then
            info:SetText("Turned off.")
        elseif #needs == 0 then
            info:SetText("Nobody is short of reagents for their next craft.")
        elseif ns.mailOpen then
            info:SetText("At the mailbox: Mail attaches the item and fills in the name.")
        else
            info:SetText("Visit a mailbox on a character with spares to mail them.")
        end
        y = y + 26
        for i, need in ipairs(needs) do
            local r = need_row(i)
            r.need = need
            r.text:SetText(string.format("%s needs %d %s", need.char, need.need - need.have, need.name))
            local donors = {}
            for _, d in ipairs(need.donors) do donors[#donors + 1] = d.char .. " (" .. d.count .. ")" end
            r.note:SetText(string.format("For %s. Has %d. %s", need.cooldown, need.have,
                #donors > 0 and ("Spares: " .. ns.short_list(donors, 3)) or "No spares on other characters."))
            local can = ns.CanMail(need)
            r.mail:SetShown(can)
            y = y + place(r, y) + 2
        end
        for i = #needs + 1, #pool.needs do pool.needs[i]:Hide() end

        -- Saved characters
        y = y + 10
        local head = label("charsHead", 11, C.gold)
        head:SetText("SAVED CHARACTERS")
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 4, -(y + 14))
        local line = dyn.charsLine
        if not line then
            line = tex(page.content, C.line, "ARTWORK")
            line:SetHeight(1)
            dyn.charsLine = line
        end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 0, -(y + 30))
        line:SetPoint("TOPRIGHT", 0, -(y + 30))
        y = y + 36

        local list, now = {}, GetServerTime()
        for ckey, c in pairs(ns.acct.chars) do list[#list + 1] = { ckey = ckey, c = c } end
        table.sort(list, function(a, b)
            if (a.ckey == ns.mykey) ~= (b.ckey == ns.mykey) then return a.ckey == ns.mykey end
            return a.ckey < b.ckey
        end)
        for i, it in ipairs(list) do
            local r = char_row(i)
            r.ckey = it.ckey
            local n = 0
            for _ in pairs(type(it.c.cooldowns) == "table" and it.c.cooldowns or {}) do n = n + 1 end
            r.text:SetText(ns.escape_pipes(it.ckey) .. (it.ckey == ns.mykey and "  (this character)" or ""))
            local seen
            if it.ckey == ns.mykey then
                seen = "online now"
            elseif type(it.c.lastSeen) == "number" then
                local days = math.floor((now - it.c.lastSeen) / 86400)
                seen = days < 1 and "seen today" or string.format("seen %d days ago", days)
            else
                seen = "not seen since this was added"
            end
            r.note:SetText(string.format("%d cooldowns, %s", n, seen))
            r.forget:SetShown(it.ckey ~= ns.mykey)
            y = y + place(r, y) + 2
        end
        for i = #list + 1, #pool.chars do pool.chars[i]:Hide() end

        extras:ClearAllPoints()
        extras:SetPoint("TOPLEFT", 0, -(y + 8))
        extras:SetPoint("TOPRIGHT", 0, -(y + 8))
        local exH = layout(ex)
        extras:SetHeight(exH)
        page.content:SetHeight(y + 8 + exH + 20)
    end

    refreshers[#refreshers + 1] = show
    page.onShow = show
    page.afterLayout = function(y) startY = y; show() end
end

builders.look = function(page)
    local s = ns.s
    local function changed() ns.Preview() end
    local function pick(list, key, width, note, label)
        row(page, label, function(r)
            return cycler(r, function() return list end,
                function() return s[key] end, function(k) s[key] = k; changed() end, width or 180)
        end, note)
    end
    local function color(label, key)
        row(page, label, function(r)
            return color_swatch(r, function() return s[key] end, function(c) s[key] = c; changed() end)
        end)
    end
    local function toggle(label, key, note, after)
        row(page, label, function(r)
            return checkbox(r, function() return s[key] end, function(v)
                s[key] = v
                if after then after() end
                changed()
            end)
        end, note)
    end

    section(page, "Presets")
    row(page, "Start from a look", function(r)
        local holder = CreateFrame("Frame", nil, r)
        local bw, gap = 92, 6
        holder:SetSize(#ns.PRESETS * bw + (#ns.PRESETS - 1) * gap, 26)
        for i, p in ipairs(ns.PRESETS) do
            local b = flat_button(holder, p.name, bw, function()
                ns.ApplyPreset(p.key)
                ns.Popup_ApplyScale()
                refresh_all()
                changed()
            end)
            b:SetPoint("LEFT", (i - 1) * (bw + gap), 0)
        end
        return holder
    end, "Sets colors, frame, text and animation. Tweak anything after.")
    row(page, "Show in the preview", function(r)
        return cycler(r, function() return ns.PREVIEW_CHOICES end,
            function() return ns.previewMode or "single" end,
            function(k) ns.previewMode = k; changed() end, 200)
    end, "Sample cooldowns, so you can style the busiest case.")

    section(page, "Text")
    row(page, "Reminder text", function(r)
        return editbox(r, 220, ns.MAX_MESSAGE_LENGTH, function() return ns.get_message() end,
            function(t) ns.set_message(t) end)
    end, "Replaces every reminder title except custom titles set in the Timers menu. Empty reverts to automatic titles based on profession. Press Enter to save.")
    pick(ns.DISPLAY_CHOICES, "display", nil, nil, "Show")
    pick(ns.FONT_CHOICES, "font", nil, nil, "Font")
    row(page, "Text size", function(r)
        return slider(r, 10, 32, 1, function() return s.textSize end,
            function(v) s.textSize = v; changed() end, "%d")
    end, "The lines under the title scale with it.")
    pick(ns.OUTLINE_CHOICES, "textOutline", nil, nil, "Outline")
    toggle("Shadow", "textShadow")
    color("Text color", "textColor")

    section(page, "Frame")
    pick(ns.FRAME_CHOICES, "frame", 220, nil, "Style")
    color("Background color", "bgColor")
    row(page, "Background opacity", function(r)
        return slider(r, 0, 1, 0.05, function() return s.bgAlpha end,
            function(v) s.bgAlpha = v; changed() end, "%.2f")
    end)
    toggle("Border", "border")
    color("Border color", "borderColor")
    row(page, "Size", function(r)
        return slider(r, ns.MIN_SCALE, ns.MAX_SCALE, 0.1, function() return ns.get_scale() end,
            function(v) s.scale = v; ns.Popup_ApplyScale(); changed() end, "%.1fx")
    end, "Scales the whole reminder.")

    section(page, "Icon")
    row(page, "Icon", function(r)
        return cycler(r, function() return ns.ICON_CHOICES end,
            function() return s.icon end, function(k) s.icon = k; changed() end, 220)
    end)
    row(page, "Icon size", function(r)
        return slider(r, 16, 64, 2, function() return s.iconSize end,
            function(v) s.iconSize = v; changed() end, "%d")
    end)
    pick(ns.ICON_POS_CHOICES, "iconPos", 200, nil, "Position")
    toggle("Zoom in", "iconZoom", "Crops the border on the game's own icons.")

    section(page, "Animation")
    pick(ns.ANIM_CHOICES, "animation", nil, nil, "Animation")
    row(page, "Speed", function(r)
        return slider(r, 0.5, 2, 0.25, function() return s.animSpeed end,
            function(v) s.animSpeed = v; changed() end, "%.2fx")
    end)
    pick(ns.ANIM_STOP_CHOICES, "animStop", nil, "The reminder stays; only the motion stops.", "Stop animating")
    row(page, "Dim when idle", function(r)
        return slider(r, 0.2, 1, 0.05, function() return s.idleAlpha end,
            function(v) s.idleAlpha = v; changed() end, "%.2f")
    end, "Opacity 5 seconds after the mouse leaves. 1.00 never dims. Not in the preview.")

    section(page, "Layout and position")
    pick(ns.LAYOUT_CHOICES, "layout", 220, nil, "Details")
    row(page, "Grow", function(r)
        return cycler(r, function() return ns.GROW_CHOICES end, function() return s.grow end,
            function(k) s.grow = k; ns.Popup_Repin(); changed() end, 120)
    end, "The other edge stays where you put it.")
    toggle("Lock position", "locked")
    toggle("Snap to grid", "snap", "Lines up on an 8 pixel grid when you let go.")
    row(page, "Move", function(r)
        local holder = CreateFrame("Frame", nil, r)
        holder:SetSize(196, 26)
        local center = flat_button(holder, "Center", 90, function() ns.Popup_Center() end)
        center:SetPoint("LEFT")
        local reset = flat_button(holder, "Reset", 90, function()
            s.point = nil
            ns.Popup_ResetPosition()
            changed()
        end)
        reset:SetPoint("RIGHT")
        return holder
    end, "Center keeps its height; Reset puts it back above the middle.")

    -- Keep the reminder on screen while this page is open.
    page.onShow = function() ns.Preview() end
    page.tick = function()
        if ns.previewUntil and ns.previewUntil - GetTime() < 4 then ns.Preview() end
    end
    page.onHide = function()
        ns.previewUntil = nil
        ns.previewMode = nil
        ns.Update()
    end
end

builders.more = function(page)
    local s = ns.s
    section(page, "Clicks")
    row(page, "Left-click opens the recipe", function(r)
        return checkbox(r, function() return s.clickOpens end, function(v) s.clickOpens = v end)
    end, "Opens the profession window with the recipe selected. Off: left-click dismisses.")
    row(page, "Shift-left-click crafts", function(r)
        return checkbox(r, function() return s.clickCrafts end, function(v)
            s.clickCrafts = v
            ns.awaitingCraft = nil
            ns.Update()
        end)
    end, "The first shift-click opens the profession if it's closed.")
    row(page, "Buttons on hover", function(r)
        return checkbox(r, function() return s.hoverButtons end, function(v) s.hoverButtons = v end)
    end, "Small snooze and close buttons fade in above the reminder while the mouse is over it.")

    section(page, "Minimap")
    row(page, "Minimap button", function(r)
        return checkbox(r, function() return not s.minimapHide end, function(v)
            s.minimapHide = not v
            ns.Minimap_Update()
        end)
    end, "Left-click opens this window, right-click lists your timers.")

    section(page, "Advanced")
    row(page, "Hours to assume", function(r)
        return editbox(r, 60, 5, function() return tostring(s.hours) end, function(t)
            local n = tonumber(t)
            if n and n > 0 then s.hours = n end
        end)
    end, "Used only when the game doesn't report a cooldown.")

    section(page, "Commands")
    local help = text(page.content, FONT.small, C.dim)
    help:SetText("/tmr  your timers and every command\n/tmr test  preview the reminder\n"
        .. "/tmr summary  what's ready and what's next\n"
        .. "/tmr scan  read the open profession window\n/tmr options  open this window")
    block(page, help, 90, { x = 10, pad = 4, full = true })
end

local PAGE_LIST = {
    { key = "timers", label = "Timers", title = "Timers", subtitle = "Every cooldown on every character." },
    { key = "alerts", label = "Notifications", title = "Notifications", subtitle = "Sound, chat messages, the notification panel and when the reminder shows." },
    { key = "look", label = "Look", title = "Look", subtitle = "How the reminder looks. It stays on screen while you edit." },
    { key = "characters", label = "Characters", title = "Characters", subtitle = "Reagents across characters, and saved characters." },
    { key = "more", label = "Clicks and more", title = "Clicks and more", subtitle = "Clicks, the minimap button and commands." },
}

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function select_page(key)
    if current and pages[current] then
        local old = pages[current]
        old.scroll:Hide()
        if old.onHide and old.key ~= key then old.onHide() end
    end
    if key == "panel" then key = "alerts" end   -- the Panel page is now part of Notifications
    local def
    for _, p in ipairs(PAGE_LIST) do
        if p.key == key then def = p end
    end
    if not pages[key] then
        local page = new_page(key, def.title, def.subtitle)
        builders[key](page)
    end
    current = key
    ns.s.settingsPage = key
    local page = pages[key]
    page.scroll:Show()
    page.scroll:SetVerticalScroll(0)
    win.title:SetText(def.title)
    win.subtitle:SetText(def.subtitle)
    for k, b in pairs(navButtons) do b.setSelected(k == key) end
    refresh_all()
    if page.onShow then page.onShow() end
end
ns.Settings_Select = select_page

local function save_position()
    local point, _, relPoint, x, y = win:GetPoint()
    ns.s.settingsPoint = { point, relPoint, x, y }
end

local function create()
    local s = ns.s
    win = CreateFrame("Frame", "TransmuteReminderSettings", UIParent)
    win:SetSize(W, H)
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetResizable(true)
    if win.SetResizeBounds then win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H) end
    local size = s.settingsSize
    if type(size) == "table" then
        win:SetSize(math.min(MAX_W, math.max(MIN_W, size[1])), math.min(MAX_H, math.max(MIN_H, size[2])))
    end
    local p = s.settingsPoint
    if p then
        win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        win:SetPoint("CENTER")
    end
    if UISpecialFrames then table.insert(UISpecialFrames, "TransmuteReminderSettings") end

    -- Layout: a left column with the banner on top and the page list under
    -- it, and a right side whose top band shows the selected page's title.
    -- The right side and the page list have solid backgrounds; the banner
    -- block fades from 20% on the left to solid, so the game shows through.
    local bg = tex(win, C.bg)
    bg:SetPoint("TOPLEFT", NAV_W, 0)
    bg:SetPoint("BOTTOMRIGHT")
    outline(win, C.border)

    local function drag_handle(f)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function() win:StartMoving() end)
        f:SetScript("OnDragStop", function()
            win:StopMovingOrSizing()
            save_position()
        end)
    end

    -- Banner block, top left (drag handle)
    local brand = CreateFrame("Frame", nil, win)
    brand:SetPoint("TOPLEFT")
    brand:SetSize(NAV_W, HEADER_H)
    drag_handle(brand)
    local hp = C.panel
    local bfade = tex(brand, { 1, 1, 1, 1 })
    bfade:SetAllPoints()
    if bfade.SetGradient and CreateColor then
        bfade:SetGradient("HORIZONTAL", CreateColor(hp[1], hp[2], hp[3], 0.7), CreateColor(hp[1], hp[2], hp[3], 1))
    else
        bfade:SetColorTexture(hp[1], hp[2], hp[3], 0.6)
    end
    -- Banner: 512x127 in a 512x128 texture, fitted inside the block.
    local name = brand:CreateTexture(nil, "ARTWORK")
    name:SetTexture(MEDIA .. "banner")
    name:SetTexCoord(0, 1, 0, 127 / 128)
    local bh = math.min(HEADER_H - 12, (NAV_W - 20) * 127 / 512)
    name:SetSize(bh * 512 / 127, bh)
    name:SetPoint("CENTER", 0, 0)
    local bline = tex(brand, C.gold, "ARTWORK")
    bline:SetHeight(1)
    bline:SetPoint("BOTTOMLEFT")
    bline:SetPoint("BOTTOMRIGHT")
    bline:SetAlpha(0.5)

    -- Page header, top right: the selected page's title and subtitle (drag handle)
    local header = CreateFrame("Frame", nil, win)
    header:SetPoint("TOPLEFT", NAV_W, 0)
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_H)
    drag_handle(header)
    local hbg = tex(header, hp)
    hbg:SetAllPoints()
    local hline = tex(header, C.gold, "ARTWORK")
    hline:SetHeight(1)
    hline:SetPoint("BOTTOMLEFT")
    hline:SetPoint("BOTTOMRIGHT")
    hline:SetAlpha(0.5)
    win.title = text(header, FONT.title, C.text)
    win.title:SetPoint("BOTTOMLEFT", header, "LEFT", PAD + 4, 2)
    win.subtitle = text(header, FONT.subtitle, C.dim)
    win.subtitle:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -6)
    win.subtitle:SetPoint("RIGHT", header, "RIGHT", -52, 0)

    -- Close X: small and quiet; brightens a little on hover.
    local close = CreateFrame("Button", nil, header)
    close:SetSize(28, 28)
    close:SetPoint("RIGHT", -10, 0)
    local x = close:CreateTexture(nil, "ARTWORK")
    x:SetTexture(MEDIA .. "close")
    x:SetSize(18, 18)
    x:SetPoint("CENTER")
    x:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.45)
    close:SetScript("OnEnter", function() x:SetVertexColor(C.text[1], C.text[2], C.text[3], 0.8) end)
    close:SetScript("OnLeave", function() x:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.45) end)
    close:SetScript("OnClick", function() win:Hide() end)

    -- Left column: the page list under the banner
    local nav = CreateFrame("Frame", nil, win)
    nav:SetPoint("TOPLEFT", 0, -HEADER_H)
    nav:SetPoint("BOTTOMLEFT", 0, 0)
    nav:SetWidth(NAV_W)
    local nbg = tex(nav, C.panel)
    nbg:SetAllPoints()
    local nshade = tex(nav, { 0, 0, 0, 0.25 })
    nshade:SetAllPoints()
    local nline = tex(win, C.line, "ARTWORK")
    nline:SetWidth(1)
    nline:SetPoint("TOPLEFT", NAV_W - 1, 0)
    nline:SetPoint("BOTTOMLEFT", NAV_W - 1, 0)
    for i, def in ipairs(PAGE_LIST) do
        local b = CreateFrame("Button", nil, nav)
        b:SetHeight(30)
        b:SetPoint("TOPLEFT", 0, -(6 + (i - 1) * 31))
        b:SetPoint("TOPRIGHT", -1, -(6 + (i - 1) * 31))
        local sel = fade(b, { C.accent[1], C.accent[2], C.accent[3], 0.45 })
        sel:SetPoint("TOPLEFT")
        sel:SetPoint("BOTTOMLEFT")
        local bar = tex(b, C.gold, "ARTWORK")
        bar:SetWidth(3)
        bar:SetPoint("TOPLEFT")
        bar:SetPoint("BOTTOMLEFT")
        local hover = fade(b, { 1, 1, 1, 0.08 })
        hover:SetPoint("TOPLEFT")
        hover:SetPoint("BOTTOMLEFT")
        -- The fades end two thirds of the way across the row.
        local function fit()
            local bw = b:GetWidth() or 0
            local w = (bw > 0 and bw or NAV_W - 1) * 2 / 3
            sel:SetWidth(w)
            hover:SetWidth(w)
        end
        fit()
        b:SetScript("OnSizeChanged", fit)
        hover:Hide()
        local label = text(b, FONT.nav, C.text)
        label:SetPoint("LEFT", 18, 0)
        label:SetText(def.label)
        b.setSelected = function(on)
            sel:SetShown(on)
            bar:SetShown(on)
            label:SetTextColor(on and C.gold[1] or C.text[1], on and C.gold[2] or C.text[2], on and C.gold[3] or C.text[3])
        end
        b:SetScript("OnEnter", function() hover:Show() end)
        b:SetScript("OnLeave", function() hover:Hide() end)
        b:SetScript("OnClick", function() select_page(def.key) end)
        navButtons[def.key] = b
    end

    -- Page body, under the page header
    win.body = CreateFrame("Frame", nil, win)
    win.body:SetPoint("TOPLEFT", NAV_W, -HEADER_H)
    win.body:SetPoint("BOTTOMRIGHT", 0, FOOTER_H)

    -- Footer
    local footer = CreateFrame("Frame", nil, win)
    footer:SetPoint("BOTTOMLEFT", NAV_W, 0)
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(FOOTER_H)
    local fline = tex(footer, C.line, "ARTWORK")
    fline:SetHeight(1)
    fline:SetPoint("TOPLEFT")
    fline:SetPoint("TOPRIGHT")
    local closeBtn = flat_button(footer, "Close", 110, function() win:Hide() end)
    closeBtn:SetPoint("RIGHT", -PAD, 0)
    local preview = flat_button(footer, "Test", 90, function() ns.Preview() end)
    preview:SetPoint("RIGHT", closeBtn, "LEFT", -10, 0)

    -- Timers count down while open; the Look page keeps its preview alive.
    local elapsed = 0
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 1 then return end
        elapsed = 0
        local page = current and pages[current]
        if page and page.tick then page.tick() end
    end)
    win:SetScript("OnHide", function()
        ns.Popup_OverSettings(false)
        ns.Panel_OverSettings(false)
        local page = current and pages[current]
        if page and page.onHide then page.onHide() end
    end)
    win:SetScript("OnShow", function()
        ns.Popup_OverSettings(true)
        ns.Panel_OverSettings(true)
        local page = current and pages[current]
        refresh_all()
        if page and page.onShow then page.onShow() end
    end)

    -- Resize grip, bottom right: three short diagonal lines.
    local grip = CreateFrame("Button", nil, win)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(footer:GetFrameLevel() + 5)
    local lines = {}
    for i = 1, 3 do
        local l = tex(grip, C.dim, "OVERLAY")
        l:SetSize(i * 5, 1)
        l:SetPoint("BOTTOMRIGHT", -1, i * 4 - 3)
        lines[i] = l
    end
    local function paint_grip(c) for _, l in ipairs(lines) do l:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end end
    grip:SetScript("OnEnter", function() paint_grip(C.gold) end)
    grip:SetScript("OnLeave", function() paint_grip(C.dim) end)
    grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        win:StopMovingOrSizing()
        ns.s.settingsSize = { math.floor(win:GetWidth() + 0.5), math.floor(win:GetHeight() + 0.5) }
        save_position()
    end)

    win:Hide()
end

-- True while the settings window is open.
function ns.Settings_IsShown()
    return win ~= nil and win:IsShown()
end

function ns.Settings_Open(key)
    if InCombatLockdown() then
        ns.print("settings open after combat.")
        return
    end
    if not win then create() end
    ns.Settings_Behind(ns.tradeOpen)
    win:Show()
    select_page(key or current or ns.s.settingsPage or "timers")
end

-- While a profession window is open this window sits below it, so both can
-- stay up without one covering the other.
function ns.Settings_Behind(on)
    if win then win:SetFrameStrata(on and "LOW" or "DIALOG") end
end

function ns.Settings_Toggle()
    if win and win:IsShown() then
        win:Hide()
    else
        ns.Settings_Open()
    end
end
