--!strict
--[[
	Eldoria – game mode rules (pure data, no Roblox types).
	Normal mode is extraction + combat: no Hunger/Thirst (Energy and sprint stay). Hardcore mode
	adds survival (Hunger + Thirst, food and water). The Hunger/Thirst code is kept, only gated by
	rules(CURRENT).survival. See docs/adr/0020-survival-is-hardcore-mode-only.md.
]]

export type Rules = { survival: boolean }

local GameMode = {}

GameMode.MODES = {
	normal = { survival = false },
	hardcore = { survival = true },
} :: { [string]: Rules }

GameMode.CURRENT = "normal"

-- Rules of a mode id; an unknown or non-string id falls back to normal. Returns a fresh copy.
function GameMode.rules(id: any): Rules
	local rules = if type(id) == "string" then GameMode.MODES[id] else nil
	if rules == nil then
		rules = GameMode.MODES.normal
	end
	return { survival = (rules :: Rules).survival }
end

return GameMode
