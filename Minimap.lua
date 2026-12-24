-- TransmuteReminder: the minimap button, broker text and the AddOn
-- Compartment entry. Their tooltip is ns.FillTooltip in Popup.lua.

local ADDON_NAME, ns = ...
-- The addon's painted icon from the kit, as in the compartment and the other addons' menus.
local LOGO_ICON = LibStub("ForeverKit-1").BadgeIcon("TransmuteReminder")
    or "Interface\\AddOns\\TransmuteReminder\\media\\icon"

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function place_minimap_button(b)
    local rad = math.rad(ns.s.minimapAngle)
    local r = (Minimap:GetWidth() / 2) + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

function ns.Minimap_Update()
    if ns.dbicon then
        if ns.s.minimapHide then ns.dbicon:Hide(ADDON_NAME) else ns.dbicon:Show(ADDON_NAME) end
        return
    end
    local b = ns.minimapButton
    if not b then return end
    if ns.s.minimapHide then
        b:Hide()
    else
        place_minimap_button(b)
        b:Show()
    end
end

-- Broker bars (Titan Panel, ElvUI and others) show this text.
function ns.Broker_Update()
    local obj = ns.ldbObject
    if not obj then return end
    local text = ns.s.brokerText and ns.BrokerText() or ADDON_NAME
    if obj.text ~= text then obj.text = text end
end

-- Left-click opens the settings window. Right-click scans: it reads the open
-- profession window, or just lists your timers when none is open.
-- "Swap the minimap button's clicks" turns the two around.
local function minimap_click(button)
    local scan = button == "RightButton"
    if ns.s.minimapScanLeft then scan = not scan end
    if not scan then
        if ns.Settings_Toggle then ns.Settings_Toggle() end
    elseif ns.tradeOpen then
        ns.scan(true)
    else
        ns.PrintStatus()
    end
end
ns.minimap_click = minimap_click

-- When another addon has loaded LibDataBroker and LibDBIcon (Naowh, ElvUI,
-- Titan Panel and others bundle them), register through them so minimap
-- button collectors and broker bars pick the button up. Nothing is bundled here.
local function register_dbicon()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBI = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBI) then return false end
    local obj = LDB:NewDataObject(ADDON_NAME, {
        type = "data source",
        text = ADDON_NAME,
        label = ADDON_NAME,
        icon = LOGO_ICON,
        OnClick = function(_, button) minimap_click(button) end,
        OnTooltipShow = function(tt) ns.FillTooltip(tt, "minimap") end,
    })
    if not obj then return false end
    local db = rawget(ns.s, "minimapIcon")
    if type(db) ~= "table" then
        db = { minimapPos = ns.s.minimapAngle }
        ns.s.minimapIcon = db
    end
    db.hide = ns.s.minimapHide and true or false
    DBI:Register(ADDON_NAME, obj, db)
    ns.dbicon = DBI
    ns.ldbObject = obj
    ns.Broker_Update()
    return true
end

function ns.Minimap_Create()
    local ok, registered = pcall(register_dbicon)
    if ok and registered then return end
    local b = CreateFrame("Button", "TransmuteReminderMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(LOGO_ICON)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -6)

    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    b:SetScript("OnClick", function(_, button) minimap_click(button) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        ns.FillTooltip(GameTooltip, "minimap")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            ns.s.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            place_minimap_button(self)
        end)
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    ns.minimapButton = b
    ns.Minimap_Update()
end

---------------------------------------------------------------------------
-- AddOn Compartment (the globals are named in the TOC file)
---------------------------------------------------------------------------

function TransmuteReminder_OnAddonCompartmentClick(_, button)
    if not ns.acct then return end
    minimap_click(button)
end

function TransmuteReminder_OnAddonCompartmentEnter(_, menuButtonFrame)
    if not ns.acct then return end
    GameTooltip:SetOwner(menuButtonFrame, "ANCHOR_LEFT")
    ns.FillTooltip(GameTooltip, "compartment")
    GameTooltip:Show()
end

function TransmuteReminder_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

