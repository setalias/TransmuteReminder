-- TransmuteReminder: the entry under Options > AddOns.
--
-- The real settings live in TransmuteReminder's own window (Settings.lua).
-- This page only says so and opens it.

local ADDON_NAME, ns = ...
local L = ns.L

local settings_category

function ns.Options_Create()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        error(L["the Settings API is not available on this client"])
    end
    local panel = CreateFrame("Frame")
    panel:Hide()   -- created hidden, or Settings' first open skips OnShow
    panel.name = ADDON_NAME

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("TransmuteReminder")

    local info = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    info:SetText(L["Settings have their own window. Also on the minimap button and /tmr options."])

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(160, 26)
    open:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -14)
    open:SetText(L["Open settings"])
    open:SetScript("OnClick", function()
        -- Closing Blizzard's settings from addon code is blocked, so the
        -- window opens on top of it instead.
        ns.Settings_Open()
    end)

    ns.Options_Refresh = function()
        if ns.Settings_Refresh then ns.Settings_Refresh() end
        if ns.Welcome_Refresh then ns.Welcome_Refresh() end
    end

    settings_category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(settings_category)
    ns.options_category = settings_category
end

function ns.OpenOptions()
    if ns.Settings_Open then
        ns.Settings_Open()
        return
    end
    if settings_category and Settings.OpenToCategory then
        pcall(Settings.OpenToCategory, settings_category:GetID())
    end
end
