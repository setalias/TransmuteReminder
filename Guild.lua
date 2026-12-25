-- TransmuteReminder: guild sync.
--
-- Off until you turn it on (s.guildSync). Guildmates who run the addon swap
-- cooldown times through hidden addon messages, so the Characters page and
-- /tmr guild show who in your guild has a transmute or Mooncloth ready.
-- Guildmates' cooldowns never pop the reminder.
--
-- Messages (prefix "TMRSYNC", guild channel only):
--   H                                          hello: asks everyone to send theirs
--   C <tab> owner <tab> class <tab> key <tab> expiry <tab> name
--                                              one cooldown of one of the sender's characters
-- Each sender only sends cooldowns of its own characters that are in this
-- guild. Nothing is sent in combat or in an instance; messages wait in a
-- queue and go out one per second. Times are server time, the same for
-- everyone on the realm.
--
-- Saved in TransmuteReminderAccountDB.guild[guildName][ownerKey] =
--   { class, seen, cooldowns = { [key] = { name, expiry } } }

local _, ns = ...
local L = ns.L
local PREFIX = "TMRSYNC"
local SEND_GAP = 1           -- seconds between messages
local HELLO_GAP = 60         -- answer a hello at most once a minute
local FORGET_DAYS = 14       -- guildmates not heard from in this long are dropped
local MAX_NAME = 60
local MAX_OWNERS = 300       -- guildmates' characters kept per guild
local MAX_COOLDOWNS = 40     -- cooldowns kept per character
local MAX_AHEAD = 60 * 86400 -- a cooldown further out than this is not a cooldown

local s, me, mykey
local queue = {}
local lastAnswer = 0
local ticker

local function guild_name()
    if not (IsInGuild and IsInGuild()) or type(GetGuildInfo) ~= "function" then return nil end
    local name = GetGuildInfo("player")
    if type(name) ~= "string" or name == "" or ns.is_secret(name) then return nil end
    return name
end
ns.guild_name = guild_name

local function can_send()
    if not s.guildSync or InCombatLockdown() then return false end
    local inInstance = IsInInstance and IsInInstance()
    return not inInstance and guild_name() ~= nil
end

local function send_next()
    if #queue == 0 then
        if ticker and ticker.Cancel then ticker:Cancel() end
        ticker = nil
        return
    end
    if not can_send() then return end
    local msg = table.remove(queue, 1)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD")
    end
end

local function push(msg)
    for _, m in ipairs(queue) do if m == msg then return end end
    queue[#queue + 1] = msg
    if not ticker then ticker = C_Timer.NewTicker(SEND_GAP, send_next) end
end

-- Tabs and pipes would break a message or the text it is shown in.
local function clean(text)
    return (tostring(text or "?"):gsub("[\t|]", " "):sub(1, MAX_NAME))
end

local function cooldown_message(ckey, class, key, e)
    return table.concat({ "C", ckey, class or "", key, tostring(math.floor(e.expiry)), clean(e.name or key) }, "\t")
end

-- Queues every cooldown of your characters in this guild.
local function send_all()
    local guild = guild_name()
    if not guild then return end
    for ckey, c in pairs(ns.acct.chars) do
        if c.guild == guild and type(c.cooldowns) == "table" then
            for key, e in pairs(c.cooldowns) do
                if type(e.expiry) == "number" and ns.wanted(key, e) then
                    push(cooldown_message(ckey, c.class, key, e))
                end
            end
        end
    end
end

-- Called after this character's cooldown changes, so guildmates see it soon.
function ns.Guild_Changed(key)
    if not s or not s.guildSync then return end
    local e = me.cooldowns[key]
    if e and type(e.expiry) == "number" and me.guild and ns.wanted(key, e) then
        push(cooldown_message(mykey, me.class, key, e))
    end
end

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- A message comes from another player's game, so nothing in it is trusted:
-- names are cut and cleaned again, the class has to be a real one, the time
-- has to be a believable cooldown, and the lists cannot grow without end.
local function store(guild, owner, class, key, expiry, name)
    if ns.acct.chars[owner] then return end   -- one of yours: your own data is newer
    local now = GetServerTime()
    if expiry ~= expiry or expiry < now - FORGET_DAYS * 86400 or expiry > now + MAX_AHEAD then return end
    if #owner > MAX_NAME or #key > MAX_NAME or owner:find("[\t|%c]") or key:find("[\t|%c]") then return end
    ns.acct.guild = ns.acct.guild or {}
    local g = ns.acct.guild[guild] or {}
    ns.acct.guild[guild] = g
    local o = g[owner]
    -- 2.7.0 and older sent only the first name: the full name replaces it.
    local first, realm = owner:match("^(%S+) [^%-]+(%-.*)$")
    if first then g[first .. realm] = nil end
    if not o then
        if count(g) >= MAX_OWNERS then return end
        o = { cooldowns = {} }
        g[owner] = o
    end
    if not o.cooldowns[key] and count(o.cooldowns) >= MAX_COOLDOWNS then return end
    if class ~= "" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then o.class = class end
    o.seen = now
    o.cooldowns[key] = { name = clean(name), expiry = math.floor(expiry) }
end

local function on_message(text, sender)
    if not s.guildSync or type(text) ~= "string" or ns.is_secret(text) then return end
    local guild = guild_name()
    if not guild then return end
    if text == "H" then
        -- Your own hello comes back too. The sender is "Name", "Name-Realm" or "First Last".
        local short = type(sender) == "string" and sender:match("^[^-]+")
        if short == UnitName("player") or short == mykey:match("^[^-]+") then return end
        local now = GetServerTime()
        if now - lastAnswer >= HELLO_GAP then
            lastAnswer = now
            send_all()
        end
        return
    end
    local kind, owner, class, key, expiry, name = strsplit("\t", text)
    expiry = tonumber(expiry)
    if kind == "C" and owner and owner ~= "" and key and key ~= "" and expiry then
        store(guild, owner, class or "", key, expiry, name or key)
        if ns.Settings_Refresh and ns.Settings_IsShown and ns.Settings_IsShown() then ns.Settings_Refresh() end
    end
end
ns.Guild_OnMessage = on_message   -- for tests

-- Drops guildmates not heard from in FORGET_DAYS.
local function prune()
    local cutoff = GetServerTime() - FORGET_DAYS * 86400
    for _, g in pairs(ns.acct.guild or {}) do
        for owner, o in pairs(g) do
            if type(o.seen) ~= "number" or o.seen < cutoff then g[owner] = nil end
        end
    end
end

-- Says hello and sends ours. Runs at login and when the option is turned on.
function ns.Guild_Start()
    if not s.guildSync then return end
    me.guild = guild_name()
    if not me.guild then return end
    push("H")
    send_all()
end

-- Guildmates' cooldowns for this guild, sorted: ready first, then soonest.
-- { char, class, name, expiry, ready }
function ns.GuildItems()
    local list = {}
    local guild = guild_name()
    local g = guild and ns.acct.guild and ns.acct.guild[guild]
    if not g then return list end
    local now = GetServerTime()
    for owner, o in pairs(g) do
        for key, e in pairs(o.cooldowns or {}) do
            if type(e.expiry) == "number" and not ns.is_ignored(e.name or key) then
                list[#list + 1] = { char = ns.short_name(owner, g), charKey = owner, class = o.class, name = e.name or key,
                    expiry = e.expiry, ready = e.expiry <= now }
            end
        end
    end
    list = ns.merge_twins(list)
    table.sort(list, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        if a.expiry ~= b.expiry then return a.expiry < b.expiry end
        return a.char < b.char
    end)
    return list
end

-- /tmr guild
function ns.Guild_Print()
    if not s.guildSync then
        ns.print(L["guild sync is off. Turn it on in the settings, on the Characters page."])
        return
    end
    local list = ns.GuildItems()
    if #list == 0 then
        ns.print(L["no guildmates' cooldowns yet. They show up once guildmates with the addon log in."])
        return
    end
    ns.print(L["guild cooldowns:"])
    for _, it in ipairs(list) do
        print(string.format("  %s - %s: %s", ns.escape_pipes(it.char), ns.escape_pipes(it.name),
            it.ready and "|cff33ff33" .. L["ready"] .. "|r" or ns.format_duration(it.expiry - GetServerTime())))
    end
end

ns.OnInit(function()
    s, me, mykey = ns.s, ns.me, ns.mykey
    me.guild = guild_name()
    prune()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("CHAT_MSG_ADDON")
    f:RegisterEvent("PLAYER_GUILD_UPDATE")
    f:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
        if event == "PLAYER_GUILD_UPDATE" then
            me.guild = guild_name()
        elseif prefix == PREFIX and channel == "GUILD" then
            on_message(text, sender)
        end
    end)
    -- Guild info arrives a little after login.
    C_Timer.After(15, ns.Guild_Start)
end)
