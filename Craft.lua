-- TransmuteReminder: click-to-craft and the Shift-right-click menu.
--
-- Blizzard only lets addons craft while that profession's window is open. So
-- the first left-click opens the profession to the chosen recipe, and the next
-- left-click crafts it. If the addon opened the window, it closes it again once
-- the craft goes through.
--
-- Each cooldown group remembers which of its recipes to craft (for the Arcanite
-- group: Arcanite, Earth to Water, and so on). The Shift-right-click menu changes it.
-- Nothing here runs in combat.

local _, ns = ...
local L = ns.L

ns.focusKey = nil         -- cooldown group the player picked in the menu; shown first
ns.awaitingCraft = nil    -- recipe whose window we opened; the next click crafts it
ns.openedForCraft = nil   -- recipe we opened the window for, so we can close it after
ns.tradeOpen = false      -- a profession window is open

---------------------------------------------------------------------------
-- Recipe details (captured while the profession window is open)
---------------------------------------------------------------------------

local function item_icon(itemID)
    if C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
        if ok and icon then return icon end
    end
    if GetItemIcon then return GetItemIcon(itemID) end
end

local function item_name(itemID)
    if C_Item and C_Item.GetItemNameByID then
        local ok, name = pcall(C_Item.GetItemNameByID, itemID)
        if ok and type(name) == "string" then return name end
    end
    if GetItemInfo then
        local name = GetItemInfo(itemID)
        if type(name) == "string" then return name end
    end
end

local function item_count(itemID)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not fn then return nil end
    local ok, n = pcall(fn, itemID)
    if ok and type(n) == "number" then return n end
end

-- The result item and reagents of a recipe, or nil. Called by the scan.
function ns.recipe_details(id)
    local ui = C_TradeSkillUI
    if not (ui and ui.GetRecipeSchematic) then return nil end
    local ok, sch = pcall(ui.GetRecipeSchematic, id, false)
    if not ok or type(sch) ~= "table" then return nil end
    local d = {}
    if type(sch.outputItemID) == "number" then
        d.output = sch.outputItemID
        d.outIcon = item_icon(sch.outputItemID)
        d.outCount = type(sch.quantityMin) == "number" and sch.quantityMin > 0 and sch.quantityMin or nil
    end
    local reagents = {}
    for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
        local r = type(slot.reagents) == "table" and slot.reagents[1]
        local need = slot.quantityRequired or 0
        if r and type(r.itemID) == "number" and need > 0 and slot.required ~= false then
            reagents[#reagents + 1] = { itemID = r.itemID, count = need }
        end
    end
    if #reagents > 0 then d.reagents = reagents end
    return d
end

---------------------------------------------------------------------------
-- Groups and picks
---------------------------------------------------------------------------

local function me() return ns.me end

-- Learned recipes sharing a cooldown group, the representative first.
function ns.GroupRecipes(key)
    local entry = me().cooldowns[key]
    local repID = entry and entry.recipeID
    local list = {}
    for id, rec in pairs(me().recipes) do
        if rec.group == key then list[#list + 1] = { id = id, rec = rec } end
    end
    table.sort(list, function(a, b)
        if a.id == repID then return true end
        if b.id == repID then return false end
        return (a.rec.name or "") < (b.rec.name or "")
    end)
    return list
end

-- The recipe left-click crafts for a cooldown group.
function ns.GetPick(key)
    local picks = me().picks
    local id = picks and picks[key]
    local rec = id and me().recipes[id]
    if rec and rec.group == key then return id end
    local entry = me().cooldowns[key]
    return entry and entry.recipeID
end

function ns.SetPick(key, id)
    me().picks[key] = id
    ns.focusKey = key
    ns.awaitingCraft = nil
    ns.Update()
end

-- Display name and icon for a recipe: the result item when known.
function ns.RecipeDisplay(id)
    local rec = me().recipes[id] or {}
    local name = rec.output and item_name(rec.output)
    if not name then
        name = ns.short_label({ name = rec.name or tostring(id), transmute = rec.transmute })
    end
    return name, rec.outIcon or rec.icon
end

-- Reagents you are short of: list of { name, have, need }. Empty when you have
-- everything; nil when the reagents are not known.
function ns.MissingReagents(id)
    local rec = me().recipes[id]
    if not rec or not rec.reagents then return nil end
    local missing = {}
    for _, r in ipairs(rec.reagents) do
        local have = item_count(r.itemID)
        if have and have < r.count then
            missing[#missing + 1] = { name = item_name(r.itemID) or L["item %d"]:format(r.itemID), have = have, need = r.count }
        end
    end
    return missing
end

-- What left-click would craft for the reminder's main item, or nil.
function ns.CraftInfo(item)
    local s = ns.s
    if not (s and s.clickCrafts) or not item or item.fake or item.char then return nil end
    local id = ns.GetPick(item.key)
    if not id then return nil end
    local name, icon = ns.RecipeDisplay(id)
    local missing = ns.MissingReagents(id)
    return {
        id = id,
        name = name,
        icon = icon,
        transmute = item.transmute,
        missing = (missing and #missing > 0) and missing or nil,
        awaiting = ns.awaitingCraft == id,
        casting = ns.craftingNow == id,
    }
end

---------------------------------------------------------------------------
-- Crafting
---------------------------------------------------------------------------

local function recipe_in_open_window(id)
    if not ns.tradeOpen then return false end
    if ProfessionsFrame and ProfessionsFrame.IsShown and not ProfessionsFrame:IsShown() then return false end
    local ui = C_TradeSkillUI
    if ui and ui.GetAllRecipeIDs then
        local ok, ids = pcall(ui.GetAllRecipeIDs)
        if ok and type(ids) == "table" then
            for _, rid in ipairs(ids) do
                if rid == id then return true end
            end
        end
    end
    return false
end

local function open_recipe(id)
    if C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
        return (pcall(C_TradeSkillUI.OpenRecipe, id))
    end
    return false
end

local function missing_text(missing)
    local parts = {}
    for _, m in ipairs(missing) do
        parts[#parts + 1] = string.format("%s (%d/%d)", m.name, m.have, m.need)
    end
    return table.concat(parts, ", ")
end
ns.missing_text = missing_text

-- Left-click on the reminder: opens the profession window with the chosen
-- recipe selected. Returns true if it opened.
function ns.OpenPick(item)
    if InCombatLockdown() or not item or item.fake or item.char then return false end
    local id = ns.GetPick(item.key)
    return id and open_recipe(id) or false
end

-- While a craft the reminder started is casting, the reminder says so
-- ("Transmuting: Gold Bar") and clicks do nothing. ns.craftingNow is cleared
-- when the cast fails or is interrupted, or after CRAFT_WAIT seconds as a
-- backstop. A cast that succeeds keeps it: the cooldown starting is what takes
-- the reminder away, and until that is read the line should not flip back to
-- "Click to transmute".
local CRAFT_WAIT = 40   -- longer than any craft's cast
local craftToken = 0

local function set_crafting(id)
    craftToken = craftToken + 1
    ns.craftingNow = id
    if not id then return end
    local token = craftToken
    C_Timer.After(CRAFT_WAIT, function()
        if token == craftToken and ns.craftingNow then
            ns.craftingNow = nil
            ns.Update()
        end
    end)
end


-- Any cast of a tracked cooldown, however it was started (the reminder, the
-- profession window, a bag item like the Salt Shaker): the reminder's title
-- says what is being made while it casts. ns.castingNow = { spell, key }.
-- A cast that goes through keeps it until the cooldown is read (that takes
-- the reminder away) or CRAFT_WAIT seconds pass.
ns.castingNow = nil
local castToken = 0

-- The cooldown key a spell belongs to on this character, or nil.
local function key_for_spell(spellID)
    local rec = me().recipes[spellID]
    if rec and rec.group then return rec.group end
    for key, e in pairs(me().cooldowns) do
        if e.spellID == spellID or e.recipeID == spellID then return key end
        if e.itemID and ns.item_spell and ns.item_spell(e.itemID) == spellID then return key end
    end
end

local function set_casting(cast)
    castToken = castToken + 1
    ns.castingNow = cast
    ns.Update()
end

local castAny = CreateFrame("Frame")
for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_SUCCEEDED",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
    castAny:RegisterUnitEvent(ev, "player")
end
castAny:SetScript("OnEvent", function(_, event, _, _, spellID)
    if type(spellID) ~= "number" or (ns.is_secret and ns.is_secret(spellID)) then return end
    if (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED")
        and ns.craftingNow and spellID == ns.craftingNow then
        set_crafting(nil)
        ns.Update()
    end
    local cast = ns.castingNow
    if event == "UNIT_SPELLCAST_START" then
        if InCombatLockdown() or not ns.s then return end
        local key = key_for_spell(spellID)
        if key then set_casting({ spell = spellID, key = key }) end
    elseif not cast or cast.spell ~= spellID then
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        cast.done = true
        local token = castToken
        C_Timer.After(CRAFT_WAIT, function()
            if token == castToken then set_casting(nil) end
        end)
    elseif event == "UNIT_SPELLCAST_STOP" then
        -- STOP also comes with a cast that went through, sometimes before
        -- SUCCEEDED: give SUCCEEDED a moment to arrive.
        local token = castToken
        C_Timer.After(0.5, function()
            if token == castToken and ns.castingNow and not ns.castingNow.done then set_casting(nil) end
        end)
    else
        set_casting(nil)
    end
end)

-- The reminder's title while one of its cooldowns is being cast, or nil:
-- "Transmuting: Gold Bar", "Crafting: Refined Deeprock Salt", "Casting: X".
function ns.CastTitle(own)
    for _, item in ipairs(own or {}) do
        local craft = ns.CraftInfo(item)
        if craft and craft.casting then
            return (craft.transmute and L["Transmuting: %s"] or L["Crafting: %s"]):format(craft.name)
        end
        local cast = ns.castingNow
        if cast and cast.key == item.key then
            local rec = me().recipes[cast.spell]
            if rec then
                local name = ns.RecipeDisplay(cast.spell)
                return (item.transmute and L["Transmuting: %s"] or L["Crafting: %s"]):format(name)
            end
            local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(cast.spell))
                or (GetSpellInfo and GetSpellInfo(cast.spell)) or item.name
            return (item.itemID and L["Crafting: %s"] or L["Casting: %s"]):format(name)
        end
    end
end

-- Left-click on the reminder. Returns true if it handled the click.
function ns.Craft(item)
    if InCombatLockdown() then return true end
    local info = ns.CraftInfo(item)
    if not info then return false end

    if info.missing then
        -- The reminder already says "Missing: ..." in red, so no chat line.
        open_recipe(info.id)
        return true
    end

    if info.casting then return true end   -- already on its way

    if not recipe_in_open_window(info.id) then
        if open_recipe(info.id) then
            ns.awaitingCraft = info.id
            ns.openedForCraft = info.id
            -- Crafting needs a click of its own (a hardware event) once the
            -- window has the recipe, so the next click crafts. Crafting
            -- on this click, on a timer, and from a protected action button
            -- (spell and /cast macro) were all tried: the game ignores them.
            ns.Update()
        else
            ns.print(L["couldn't open the profession window. Open it yourself and click again."])
        end
        return true
    end

    ns.awaitingCraft = nil
    local ok, err = pcall(C_TradeSkillUI.CraftRecipe, info.id, 1)
    if ok then
        set_crafting(info.id)
    else
        ns.print(L["crafting failed: %s"]:format(tostring(err)))
    end
    ns.Update()
    return true
end

-- Called by Core after a successful cast.
function ns.OnCraftCast(spellID)
    if ns.openedForCraft and spellID == ns.openedForCraft then
        ns.openedForCraft = nil
        if C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill then
            pcall(C_TradeSkillUI.CloseTradeSkill)
        end
    end
end

function ns.OnTradeSkillClosed()
    ns.tradeOpen = false
    if ns.Settings_Behind then ns.Settings_Behind(false) end
    ns.awaitingCraft = nil
    ns.openedForCraft = nil
    ns.Update()
end

---------------------------------------------------------------------------
-- Shift-right-click menu
---------------------------------------------------------------------------

local function icon_text(icon, text)
    if icon then return "|T" .. icon .. ":16:16:0:0|t " .. text end
    return text
end

function ns.OpenMenu(owner)
    if InCombatLockdown() then return end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ns.Snooze()
        return
    end
    local s = ns.s
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("TransmuteReminder")
        local own = ns.ready_own()
        for _, it in ipairs(own) do
            local recipes = ns.GroupRecipes(it.key)
            if #recipes > 0 and s.clickCrafts then
                root:CreateDivider()
                root:CreateTitle(L["%s: choose what to craft"]:format(it.transmute and L["Transmute"] or ns.short_label(it)))
                for _, r in ipairs(recipes) do
                    local name, icon = ns.RecipeDisplay(r.id)
                    local missing = ns.MissingReagents(r.id)
                    local label = icon_text(icon, ns.escape_pipes(name))
                    if missing and #missing > 0 then
                        label = label .. "  |cffff6666(" .. L["missing reagents"] .. ")|r"
                    end
                    local worth = s.showWorth and ns.WorthTag(r.rec)
                    if worth then label = label .. "  " .. worth end
                    local key, id = it.key, r.id
                    root:CreateRadio(label,
                        function() return ns.GetPick(key) == id end,
                        function() ns.SetPick(key, id) end)
                end
            end
        end
        root:CreateDivider()
        if s.snoozeMinutes > 0 and s.snoozeMinutes ~= 60 then
            root:CreateButton(L["Snooze %d minutes"]:format(s.snoozeMinutes), function() ns.Snooze() end)
        end
        root:CreateButton(L["Snooze 1 hour"], function() ns.Snooze(60) end)
        root:CreateButton(L["Dismiss"], function() ns.Dismiss() end)
        -- One "stop reminding" entry per cooldown that is showing.
        local seen = {}
        local alts = s.remindAlts and ns.ready_alts() or {}
        for _, list in ipairs({ own, alts }) do
            for _, it in ipairs(list) do
                if not seen[it.key] then
                    seen[it.key] = true
                    local key, label = it.key, ns.short_label(it)
                    root:CreateButton(L["Stop reminding about %s"]:format(ns.escape_pipes(label)),
                        function() ns.StopReminding(key, label) end)
                end
            end
        end
        if #own > 0 then
            root:CreateButton(L["Open profession"], function() ns.OpenProfession() end)
        end
        root:CreateButton(L["Options"], function() ns.OpenOptions() end)
    end)
end
