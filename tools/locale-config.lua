-- What tools/check-locales.lua checks in TransmuteReminder: the files whose L["..."] texts need a
-- translation, plus where a cooldown time came from (passed around as plain text, shown with L[]).
-- ptBR and ruRU are older partial files and are not checked.
return {
	locales = { "deDE", "frFR", "esES" },
	code = {
		"Core.lua", "Track.lua", "Alerts.lua", "Craft.lua", "Look.lua", "Popup.lua", "Minimap.lua",
		"Reagents.lua", "Panel.lua", "Worth.lua", "Options.lua", "Settings.lua", "Welcome.lua", "Guild.lua", "Commands.lua",
	},
	data = function()
		return {
			"read from game", "read from the item", "known item cooldown, game gave none",
			"using the last cooldown length seen", "known 23 hour cooldown, game gave none",
			"scanned from profession window",
		}
	end,
}
