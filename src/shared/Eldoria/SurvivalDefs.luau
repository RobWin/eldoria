--!strict
--[[
	Eldoria – survival item definitions (Layer 5B, shared, pure; no Roblox services, no require).

	Maps a Consumable ItemData id to the Hunger/Thirst points it restores when used. Omitted fields
	count as 0. The server port validates this table strictly with
	SurvivorCoreAdapter.toSurvivalItemDefs (items must be registered Consumables, amounts finite
	and within 0..100, at least one amount > 0, no unknown fields) and halts the boot on any
	rejection. Hunger and thirst never kill (owner decision "start gently"). They only slow the
	health regeneration, which exists in the hub alone (PlaceConfig healthRegen), so outside the hub restoring
	them has no effect on health. The items are placeholders (HealAmount = 1); their only
	source is the Eldoria starter chest (Studio world only).
]]

local SurvivalDefs = {}

SurvivalDefs.Defs = {
	WaterFlask = { thirst = 35 },
	Bread = { hunger = 30 },
	Wildberries = { hunger = 10, thirst = 5 },
}

return SurvivalDefs
