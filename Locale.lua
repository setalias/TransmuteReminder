-- TransmuteReminder: the translation table. L[english] gives the client's language, or the
-- English text itself when there is no translation. Locales/*.lua fill it, one file per language.

local _, ns = ...
local Kit = LibStub("ForeverKit-1")

ns.L, ns.AddLocale = Kit.NewLocale()
