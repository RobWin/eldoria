--!nonstrict
-- The container Search key (HousePieces.SEARCH_KEY_NAME) must not share a key with another bound action.
-- subject = { pieces, healing, spell, uiConfig, files = { [path]: text } } (client sources and the SurvivorCore client).
type Case = { name: string, run: (any) -> () }

local DOOR_KEY = "E"

local cases: { Case } = {
	{
		name = "container search key is N and not quick heal, spell, door or UI keys",
		run = function(s)
			local key = s.pieces.SEARCH_KEY_NAME
			assert(key == "N", "search key is N")
			assert(key ~= s.healing.KEY_NAME, "differs from quick heal")
			assert(key ~= s.spell.CAST_KEY and key ~= s.spell.NEXT_KEY, "differs from spell keys")
			assert(key ~= DOOR_KEY, "differs from the door key")
			for action, name in pairs(s.uiConfig.DEFAULTS.Keybinds) do
				assert(key ~= name, "differs from UI key " .. action)
			end
		end,
	},
	{
		name = "container search key is not used by any client or SurvivorCore client KeyCode",
		run = function(s)
			local key = s.pieces.SEARCH_KEY_NAME
			local seen = 0
			for path, text in pairs(s.files) do
				for name in string.gmatch(text, "Enum%.KeyCode%.(%w+)") do
					seen += 1
					assert(name ~= key, "KeyCode." .. key .. " already used in " .. path)
				end
			end
			assert(seen > 0, "scan found KeyCode names")
		end,
	},
}

return cases
