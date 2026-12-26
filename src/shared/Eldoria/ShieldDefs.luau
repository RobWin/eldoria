--!strict
--[[
	Shield rows for the rolled condition (rarity and durability) of WeaponInstances. Name, armor and canBlock stay in
	ItemData; the rows are NOT part of WeaponDefs.rows, because loot, catalog and melee stats read those as weapons.
	A row has no `damage`: its records carry the fixed damageRoll 1 and never show a damage. Pure data; the only require
	is WeaponDefs. docs/WEAPON-ITEMS.md "Shields".
]]

local WeaponDefs = require(script.Parent.WeaponDefs)

export type Row = {
	id: string, -- ItemData id
	weaponType: string,
	baseDurability: number, -- Common; ItemRules scales it by rarity
	baseValue: number,
	statsStatus: string,
}

local ShieldDefs = {}

-- PLACEHOLDER numbers until playtests.
ShieldDefs.rows = {
	{
		id = "WoodenShield",
		weaponType = "shield",
		baseDurability = 100,
		baseValue = 20,
		statsStatus = "placeholder-playtest-pending",
	},
	{
		id = "ShieldHumanHeater",
		weaponType = "shield",
		baseDurability = 100,
		baseValue = 20,
		statsStatus = "placeholder-playtest-pending",
	},
	{
		id = "ShieldElfLeaf",
		weaponType = "shield",
		baseDurability = 100,
		baseValue = 20,
		statsStatus = "placeholder-playtest-pending",
	},
	{
		id = "ShieldDwarfIronbound",
		weaponType = "shield",
		baseDurability = 100,
		baseValue = 20,
		statsStatus = "placeholder-playtest-pending",
	},
	{
		id = "ShieldOrcScrapwood",
		weaponType = "shield",
		baseDurability = 100,
		baseValue = 20,
		statsStatus = "placeholder-playtest-pending",
	},
} :: { Row }

ShieldDefs.byId = {} :: { [string]: Row }
for _, row in ipairs(ShieldDefs.rows) do
	ShieldDefs.byId[row.id] = row
end

-- True when the units of the item have a rolled condition record (weapon or shield), so without a record no rarity may
-- be shown. The one predicate of the inventory grid, the hotbar and the panels.
function ShieldDefs.isConditioned(itemId: string?): boolean
	return itemId ~= nil and (WeaponDefs.isRolled(itemId) or ShieldDefs.byId[itemId] ~= nil)
end

return ShieldDefs
