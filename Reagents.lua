-- TransmuteReminder: reagents across characters ("Check reagents across
-- characters" on the Characters page).
--
-- Each character remembers how many of every tracked recipe's reagents it has
-- (bags and bank). Then the settings can say who is short of what, who has
-- spares, and attach the item to a mail at the mailbox.

local _, ns = ...
local L = ns.L

local BAGS = { 0, 1, 2, 3, 4, 5 }   -- backpack, four bags, reagent bag
local COUNT_DELAY = 2              -- seconds to wait after bag changes before counting

ns.mailOpen = false

local function item_count(itemID)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if type(fn) ~= "function" then return nil end
    local ok, n = pcall(fn, itemID, true)   -- true: include the bank
    if ok and type(n) == "number" then return n end
    return nil
end

local function item_name(itemID)
    if C_Item and C_Item.GetItemNameByID then
        local ok, name = pcall(C_Item.GetItemNameByID, itemID)
        if ok and type(name) == "string" then return name end
    end
    return L["item %d"]:format(itemID)
end

local function char_name(ckey)
    local name, realm = ckey:match("^(.-)%-(.*)$")
    if name and realm == GetRealmName() then return name end
    return ckey
end

-- The recipe a character crafts for a cooldown: its pick, else the group's own.
local function recipe_for(c, key, e)
    local id = (type(c.picks) == "table" and c.picks[key]) or e.recipeID
    return id and type(c.recipes) == "table" and c.recipes[id]
end

-- Every reagent any character's tracked cooldowns use: { [itemID] = true }.
local function wanted_items()
    local set = {}
    for _, c in pairs(ns.acct.chars) do
        if type(c.recipes) == "table" then
            for _, rec in pairs(c.recipes) do
                if rec.group and type(rec.reagents) == "table" then
                    for _, r in ipairs(rec.reagents) do set[r.itemID] = true end
                end
            end
        end
    end
    return set
end

-- Counts this character's reagents (bags and bank).
function ns.Reagents_Count()
    if not (ns.s and ns.s.reagentCheck) then return end
    local items = {}
    for itemID in pairs(wanted_items()) do
        items[itemID] = item_count(itemID)
    end
    ns.me.items = items
    if ns.Options_Refresh then ns.Options_Refresh() end
end

-- Who is short of what: a list of
-- { charKey, char, cooldown, itemID, name, need, have, donors = { { charKey, char, count } } }.
function ns.ReagentNeeds()
    local needs = {}
    if not (ns.s and ns.s.reagentCheck) then return needs end
    local chars = ns.acct.chars
    for ckey, c in pairs(chars) do
        if type(c.cooldowns) == "table" and type(c.items) == "table" then
            for key, e in pairs(c.cooldowns) do
                local rec = ns.wanted(key, e) and recipe_for(c, key, e)
                if rec and type(rec.reagents) == "table" then
                    for _, r in ipairs(rec.reagents) do
                        local have = c.items[r.itemID]
                        if have and have < r.count then
                            local donors = {}
                            for dkey, d in pairs(chars) do
                                local n = dkey ~= ckey and type(d.items) == "table" and d.items[r.itemID]
                                if n and n > 0 then
                                    donors[#donors + 1] = { charKey = dkey, char = char_name(dkey), count = n }
                                end
                            end
                            table.sort(donors, function(a, b) return a.count > b.count end)
                            needs[#needs + 1] = {
                                charKey = ckey, char = char_name(ckey), cooldown = ns.short_label(e),
                                itemID = r.itemID, name = item_name(r.itemID),
                                need = r.count, have = have, donors = donors,
                            }
                        end
                    end
                end
            end
        end
    end
    table.sort(needs, function(a, b)
        if a.char ~= b.char then return a.char < b.char end
        return a.name < b.name
    end)
    return needs
end

-- True when this character can mail the item to the one who needs it.
function ns.CanMail(need)
    if not ns.mailOpen or need.charKey == ns.mykey then return false end
    for _, d in ipairs(need.donors) do
        if d.charKey == ns.mykey then return true end
    end
    return false
end

-- At the mailbox: fills in the recipient and attaches one stack of the item
-- from this character's bags. The player still presses Send.
function ns.MailReagent(need)
    if not ns.CanMail(need) or InCombatLockdown() then return false end
    local bagSlot
    for _, bag in ipairs(BAGS) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            if C_Container.GetContainerItemID(bag, slot) == need.itemID then
                bagSlot = { bag, slot }
                break
            end
        end
        if bagSlot then break end
    end
    if not bagSlot then
        ns.print(L["%s is in your bank, not your bags. Take it out first."]:format(need.name))
        return false
    end
    if MailFrameTab_OnClick then MailFrameTab_OnClick(nil, 2) end   -- the Send Mail tab
    if SendMailNameEditBox then SendMailNameEditBox:SetText(need.char) end
    -- Runs only from the player's click on the Mail button.
    C_Container.UseContainerItem(bagSlot[1], bagSlot[2])
    ns.print(L["attached %s for %s. Check the mail and press Send."]:format(need.name, need.char))
    return true
end

local frame = CreateFrame("Frame")
local pending = false

local function queue_count()
    if pending then return end
    pending = true
    C_Timer.After(COUNT_DELAY, function()
        pending = false
        ns.Reagents_Count()
    end)
end

frame:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SHOW" then
        ns.mailOpen = true
        if ns.Options_Refresh then ns.Options_Refresh() end
    elseif event == "MAIL_CLOSED" then
        ns.mailOpen = false
        if ns.Options_Refresh then ns.Options_Refresh() end
    else
        -- BAG_UPDATE_DELAYED, BANKFRAME_CLOSED
        queue_count()
    end
end)

-- Called from Core at login.
function ns.Reagents_Init()
    for _, event in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED" }) do
        frame:RegisterEvent(event)
    end
    C_Timer.After(3, ns.Reagents_Count)
end
