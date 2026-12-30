--!strict
--[[
	Supply drops: pure, server-only selection rules (like WeaponLoot and ArmorLoot; no Roblox globals, no requires).
	Lives under src/server so chances never replicate (ADR-0006). ALL NUMBERS ARE PLACEHOLDERS until playtests.

	One bandage per kill, in addition to the normal loot. The random number `u` in [0, 1) is injected; the caller
	scales it by the enemy rank like the weapon and armor rolls. The module never grants anything.
]]

local SupplyLoot = {}

-- The item that drops (a stable definition id, ItemData.Items).
SupplyLoot.ITEM = "Bandage"

-- Enemy config.Template -> chance per kill (Normal rank) to drop one bandage. Absent templates (the undead too) never drop.
SupplyLoot.DROP_CHANCE = {
	Bandit = 0.2,
	Goblin = 0.1,
	OrcRaider = 0.1,
	DwarfOutlaw = 0.1,
	ElfRogue = 0.1,
	OrcShaman = 0.1,
	ShadowCultist = 0.1,
	Necromancer = 0.1,
	AxeKnight = 0.1,
} :: { [string]: number }

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- One kill: u decides whether a bandage drops. Returns the item id, or nil for none (also for an invalid u or an
-- unknown template).
function SupplyLoot.rollEnemyDrop(template: any, u: any): string?
	if type(template) ~= "string" or not isFinite(u) then
		return nil
	end
	local chance = SupplyLoot.DROP_CHANCE[template]
	if chance == nil or u >= chance then
		return nil
	end
	return SupplyLoot.ITEM
end

-- Problems as text; an empty list means the table is usable. itemExists is injected (ItemData lookup).
function SupplyLoot.validate(itemExists: ((itemId: string) -> boolean)?): { string }
	local problems: { string } = {}
	if itemExists and not itemExists(SupplyLoot.ITEM) then
		table.insert(problems, "unknown item id: " .. SupplyLoot.ITEM)
	end
	for template, chance in pairs(SupplyLoot.DROP_CHANCE) do
		if not isFinite(chance) or chance < 0 or chance > 1 then
			table.insert(problems, "drop chance must be in [0, 1]: " .. template)
		end
	end
	return problems
end

return SupplyLoot
