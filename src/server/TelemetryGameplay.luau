--!strict
-- Pure gameplay-fact -> telemetry mapping (issue #19, ADR 0023 amendment 3). No requires, no
-- Roblox API calls, no work on require. The telemetry object (Telemetry.new result) is injected.
--
-- Callers invoke these AFTER the authoritative commit. Nothing here throws on bad input (invalid
-- facts are skipped) and nothing yields. Event names must exist in TelemetryEvents.definitions.
--   died        -> custom "PlayerDeath" value 1 (no cause field)
--   enemyKilled -> counter "EnemyKilled" (CustomField01 = enemy id)
--   harvested   -> counter "ItemHarvested" (value = granted, CustomField01 = item id)
--   crafted     -> counter "ItemCrafted" (CustomField01 = recipe id)
--   consumed    -> counter "ItemConsumed" (CustomField01 = item id)
--   looted      -> counter "LootGranted" (value = placed amount, CustomField01 = item id,
--                  CustomField02 = source "Grant" | "Enemy" | "StarterChest")
--   joined      -> onboarding funnel step 1 "Player Joined", once per player per facade
export type Telemetry = {
	custom: (player: any, input: any) -> (boolean, string?),
	counter: (player: any, input: any) -> (boolean, string?),
	onboarding: (player: any, input: any) -> (boolean, string?),
}

export type Gameplay = {
	joined: (player: any) -> (),
	died: (player: any) -> (),
	enemyKilled: (player: any, enemyId: any) -> (),
	harvested: (player: any, itemId: any, granted: any) -> (),
	crafted: (player: any, recipeId: any) -> (),
	consumed: (player: any, itemId: any) -> (),
	looted: (player: any, itemId: any, source: any, amount: any) -> (),
}

local TelemetryGameplay = {}

TelemetryGameplay.JOIN_STEP_NAME = "Player Joined"
TelemetryGameplay.SOURCES = { Grant = true, Enemy = true, StarterChest = true } :: { [string]: boolean }

local function isId(value: any): boolean
	return type(value) == "string" and #value > 0
end

local function isPositive(value: any): boolean
	return type(value) == "number" and value == value and value > 0 and value ~= math.huge
end

function TelemetryGameplay.create(telemetry: Telemetry): Gameplay
	local joinedPlayers: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local self = {} :: Gameplay

	local function count(player: any, name: string, value: number, id: any, source: string?)
		if player == nil or not isId(id) then
			return
		end
		local fields: { [string]: string } = { CustomField01 = id :: string }
		if source ~= nil then
			fields.CustomField02 = source
		end
		telemetry.counter(player, { name = name, value = value, fields = fields })
	end

	function self.joined(player)
		if player == nil or joinedPlayers[player] then
			return
		end
		joinedPlayers[player] = true
		telemetry.onboarding(player, { step = 1, stepName = TelemetryGameplay.JOIN_STEP_NAME })
	end

	function self.died(player)
		if player == nil then
			return
		end
		telemetry.custom(player, { name = "PlayerDeath", value = 1 })
	end

	function self.enemyKilled(player, enemyId)
		count(player, "EnemyKilled", 1, enemyId, nil)
	end

	function self.harvested(player, itemId, granted)
		if not isPositive(granted) then
			return
		end
		count(player, "ItemHarvested", granted :: number, itemId, nil)
	end

	function self.crafted(player, recipeId)
		count(player, "ItemCrafted", 1, recipeId, nil)
	end

	function self.consumed(player, itemId)
		count(player, "ItemConsumed", 1, itemId, nil)
	end

	function self.looted(player, itemId, source, amount)
		if not isPositive(amount) or type(source) ~= "string" or not TelemetryGameplay.SOURCES[source] then
			return
		end
		count(player, "LootGranted", amount :: number, itemId, source)
	end

	return self
end

return TelemetryGameplay
