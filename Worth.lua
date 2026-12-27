-- TransmuteReminder: what a cooldown is worth and who has its materials.
--
-- Prices come from whichever auction addon is installed (Kit.AUCTION_SOURCES:
-- Auctionator, auxForever, TradeSkillMaster, Auctioneer, AHDB) and stock from
-- Syndicator. All are optional: without an auction addon no price is shown, and
-- without Syndicator the counts are the ones Reagents.lua keeps (bags and bank). Shown in tooltips, the recipe
-- menu, the settings' list of cooldowns and the chat lists of /tmr and scans. A price that isn't known is left out, never guessed.

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")

local CALLER = "TransmuteReminder"   -- some auction addons want to know who is asking
local AFTER_CUT = 0.95               -- the faction auction house keeps 5%
local OLD_PRICE_DAYS = 3             -- older prices are pointed out

local GREEN, RED = "|cff66ff66", "|cffff6666"
local YELLOW, GREY = "|cffffd24d", "|cff999999"

---------------------------------------------------------------------------
-- Prices (the installed auction addon)
---------------------------------------------------------------------------

-- True when an auction addon is there to ask.
function ns.HasPrices() return #Kit.AuctionSources() > 0 end

-- What a vendor sells an item for, or nil. Only Auctionator keeps that.
local function vendor_price(itemID)
    local a = Auctionator
    local api = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(api) ~= "table" or type(api.GetVendorPriceByItemID) ~= "function" then return nil end
    local ok, n = pcall(api.GetVendorPriceByItemID, CALLER, itemID)
    if ok and type(n) == "number" and n > 0 then return n end
    return nil
end

-- What a material costs: the auction house or a vendor, whichever is less.
local function buy_price(itemID)
    local auction = Kit.AuctionPrice(CALLER, itemID)
    local vendor = vendor_price(itemID)
    if auction and vendor then return math.min(auction, vendor) end
    return auction or vendor
end

-- What crafting a saved recipe brings: { sale, cost, profit, age } in copper
-- and days, or nil when nobody knows what the result sells for. cost and
-- profit are nil when a material has no price.
function ns.RecipeWorth(rec)
    if type(rec) ~= "table" or not rec.output then return nil end
    local price, age = Kit.AuctionPrice(CALLER, rec.output)
    if not price then return nil end
    local w = { sale = math.floor(price * (rec.outCount or 1) * AFTER_CUT), age = age }
    if type(rec.reagents) == "table" then
        local cost = 0
        for _, r in ipairs(rec.reagents) do
            local each = buy_price(r.itemID)
            if not each then cost = nil break end
            cost = cost + each * r.count
        end
        if cost then
            w.cost = math.floor(cost + 0.5)
            w.profit = w.sale - w.cost
        end
    end
    return w
end

-- "62g 40s", "40s 5c" or "5c".
function ns.money(copper)
    copper = math.floor(math.abs(copper) + 0.5)
    local g, sv, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local G, S, K = GOLD_AMOUNT_SYMBOL or "g", SILVER_AMOUNT_SYMBOL or "s", COPPER_AMOUNT_SYMBOL or "c"
    if g > 0 then return sv > 0 and (g .. G .. " " .. sv .. S) or (g .. G) end
    if sv > 0 then return c > 0 and (sv .. S .. " " .. c .. K) or (sv .. S) end
    return c .. K
end

-- A short colored profit for menus ("+4g 20s", "-1g"), or nil when unknown.
function ns.WorthTag(rec)
    local w = ns.RecipeWorth(rec)
    if not w or not w.profit then return nil end
    return (w.profit >= 0 and GREEN .. "+" or RED .. "-") .. ns.money(w.profit) .. "|r"
end

-- What one craft of a recipe brings, in words: "11s 52c profit" in green, "2g
-- loss" in red, "sells for 9g" when a material has no price. nil when the price
-- isn't known or the setting is off.
function ns.WorthText(rec)
    local w = ns.s.showWorth and ns.RecipeWorth(rec)
    if not w then return nil end
    if not w.profit then return GREY .. L["sells for %s"]:format(ns.money(w.sale)) .. "|r" end
    if w.profit < 0 then return RED .. L["%s loss"]:format(ns.money(w.profit)) .. "|r" end
    return GREEN .. L["%s profit"]:format(ns.money(w.profit)) .. "|r"
end

local function recipe_name(rec)
    return ns.escape_pipes(ns.short_label(rec))
end

-- The recipe of the same cooldown with the highest profit, when that is
-- another one than rec: recipe, profit.
local function better_recipe(c, rec, profit)
    local best, most = nil, profit
    for _, other in pairs(c.recipes) do
        if other ~= rec and rec.group and other.group == rec.group then
            local w = ns.RecipeWorth(other)
            if w and w.profit and w.profit > 0 and w.profit > most then best, most = other, w.profit end
        end
    end
    return best, most
end

---------------------------------------------------------------------------
-- Who has an item (Syndicator, else our own counts)
---------------------------------------------------------------------------

-- What Syndicator knows about an item: { [character name] = { bags, bank,
-- mail } }, and the set of characters it keeps track of. nil without it.
-- Only characters you can mail: same faction and ruleset.
local function syndicator_counts(itemID)
    local api = type(Syndicator) == "table" and Syndicator.API
    if type(api) ~= "table" or type(api.GetInventoryInfoByItemID) ~= "function" then return nil end
    local ok, counts, known = pcall(function()
        if api.IsReady and not api.IsReady() then return nil end
        local info = api.GetInventoryInfoByItemID(itemID, true, true)
        if type(info) ~= "table" then return nil end
        local byName, seen = {}, {}
        for _, fullName in ipairs(api.GetAllCharacters()) do
            local d = api.GetCharacter(fullName).details
            -- Characters hidden in Syndicator keep our own count.
            if d.show == nil or d.show.inventory ~= false then seen[d.character] = true end
        end
        for _, ch in ipairs(info.characters or {}) do
            byName[ch.character] = { bags = ch.bags or 0, bank = ch.bank or 0, mail = ch.mail or 0 }
        end
        return byName, seen
    end)
    if ok then return counts, known end
    return nil
end

-- Every character of yours with the item, most first:
-- { charKey, char, count, bank, mail }. count is everything together; bank and
-- mail are only known through Syndicator.
function ns.WhoHas(itemID)
    local list, keys = {}, {}
    local byName, known = syndicator_counts(itemID)
    byName, known = byName or {}, known or {}
    local function add(ckey, count, bank, mail)
        keys[ckey] = true
        if count > 0 then list[#list + 1] = { charKey = ckey, count = count, bank = bank, mail = mail } end
    end
    for ckey, c in pairs(ns.acct.chars) do
        local name = ckey:match("^(.-)%-") or ckey
        local h = byName[name]
        if h then
            add(ckey, h.bags + h.bank + h.mail, h.bank, h.mail)
        elseif ckey == ns.mykey then
            add(ckey, ns.reagent_count(itemID) or 0)
        elseif not known[name] and ns.s.reagentCheck and type(c.items) == "table" then
            add(ckey, c.items[itemID] or 0)
        end
        byName[name] = nil
    end
    -- Characters only Syndicator has seen.
    local realm = ns.mykey:match("%-(.*)$") or ""
    for name, h in pairs(byName) do
        add(name .. "-" .. realm, h.bags + h.bank + h.mail, h.bank, h.mail)
    end
    for ckey in pairs(ns.acct.chars) do keys[ckey] = true end
    for _, h in ipairs(list) do h.char = ns.short_name(h.charKey, keys) end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.char < b.char
    end)
    return list
end

-- "Im Main 12 (10 in bank)".
local function holder_text(h)
    local where = {}
    if (h.bank or 0) > 0 then where[#where + 1] = L["%d in bank"]:format(h.bank) end
    if (h.mail or 0) > 0 then where[#where + 1] = L["%d in mail"]:format(h.mail) end
    local text = ns.escape_pipes(h.char) .. " " .. h.count
    if #where > 0 then text = text .. " (" .. table.concat(where, ", ") .. ")" end
    return text
end

---------------------------------------------------------------------------
-- Tooltip lines
---------------------------------------------------------------------------

local function worth_lines(tt, c, rec)
    local w = ns.RecipeWorth(rec)
    if not w then return false end
    local name = recipe_name(rec)
    if w.profit then
        local line = w.profit >= 0 and GREEN .. L["%s: %s profit"] or RED .. L["%s: %s loss"]
        tt:AddLine(line:format(name, ns.money(w.profit)) .. "|r", 1, 1, 1, true)
        tt:AddLine(GREY .. L["Sells for %s, materials %s"]:format(ns.money(w.sale), ns.money(w.cost)) .. "|r", 1, 1, 1, true)
        local best, most = better_recipe(c, rec, w.profit)
        if best then
            tt:AddLine(YELLOW .. L["Most profit: %s, %s"]:format(recipe_name(best), ns.money(most)) .. "|r", 1, 1, 1, true)
        end
    else
        tt:AddLine(L["%s: sells for %s"]:format(name, ns.money(w.sale)), 1, 1, 1, true)
    end
    if w.age and w.age >= OLD_PRICE_DAYS then
        tt:AddLine(GREY .. L["Prices are %d days old"]:format(w.age) .. "|r", 1, 1, 1, true)
    end
    return true
end

-- One line per material: green when the crafter has enough, gold when your
-- characters together do, grey otherwise.
local function material_lines(tt, ckey, rec)
    if type(rec.reagents) ~= "table" then return false end
    for _, r in ipairs(rec.reagents) do
        local holders, texts, total, mine = ns.WhoHas(r.itemID), {}, 0, 0
        for i, h in ipairs(holders) do
            texts[i] = holder_text(h)
            total = total + h.count
            if h.charKey == ckey then mine = h.count end
        end
        local name = ns.escape_pipes(ns.reagent_name(r.itemID))
        local color = mine >= r.count and GREEN or total >= r.count and YELLOW or GREY
        local text = #texts > 0 and L["%s x%d: %s"]:format(name, r.count, ns.short_list(texts, ns.MAX_LISTED))
            or L["%s x%d: nobody has any"]:format(name, r.count)
        tt:AddLine(color .. text .. "|r", 1, 1, 1, true)
    end
    return #rec.reagents > 0
end

-- The recipe a listed cooldown would craft, and its character's record.
-- it: { key, charKey } as the item lists hold them.
local function item_recipe(it)
    local ckey = it and (it.charKey or ns.mykey)
    local c = ckey and ns.acct.chars[ckey]
    local e = c and type(c.cooldowns) == "table" and c.cooldowns[it.key]
    return e and ns.recipe_for(c, it.key, e) or nil, c, ckey
end

-- WorthText for a listed cooldown. The recipe is named when it isn't the one
-- the cooldown is listed under (you picked another transmute).
function ns.ItemWorthText(it)
    local rec = item_recipe(it)
    local text = rec and ns.WorthText(rec)
    if not text then return nil end
    local name = ns.short_label(rec)
    if name ~= ns.short_label(it) then return ns.escape_pipes(name) .. ": " .. text end
    return text
end

-- Adds what a cooldown is worth and who has its materials to a tooltip.
-- it: { key, charKey } as the item lists hold them. Returns true when it
-- added anything.
function ns.AddDetails(tt, it)
    local rec, c, ckey = item_recipe(it)
    if not rec then return false end
    local added = ns.s.showWorth and worth_lines(tt, c, rec)
    return ns.s.showMaterials and material_lines(tt, ckey, rec) or added or false
end
