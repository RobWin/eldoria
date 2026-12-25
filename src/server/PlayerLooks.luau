--!strict
-- Chosen looks per player and race (issue #338 slice 1). Pure state with an injected clock: no services, no
-- Instances, nothing persisted (#12). EldoriaRaceSystem is the only writer; it draws what get() returns.

export type Context = {
	ready: boolean, -- profile load state is "Ready"
	race: string?, -- the race the player has selected
	alive: boolean,
	hasTemplates: (option: any) -> boolean, -- every kit piece of the option can be resolved
}

local PlayerLooks = {}

local COOLDOWN = 0.3
local MAX_LENGTH = 32

local function isShort(value: any): boolean
	return type(value) == "string" and #value <= MAX_LENGTH
end

-- deps: data (LookData), gate (the CooldownGate module), clock.
function PlayerLooks.new(deps: any): any
	local data, CooldownGate, clock = deps.data, deps.gate, deps.clock
	local rate = CooldownGate.new(COOLDOWN)
	local chosen: { [any]: { [string]: { [string]: string } } } = {} -- [player][raceId][slot] = optionId
	local looks = {}

	-- Returns true, or false and the reason. A refusal changes no stored look.
	function looks.select(
		player: any,
		raceId: any,
		slot: any,
		optionId: any,
		context: Context
	): (boolean, string?)
		if not CooldownGate.tryAcquire(rate, player, clock()) then
			return false, "rate"
		end
		if not (isShort(raceId) and isShort(slot) and isShort(optionId)) then
			return false, "invalid"
		end
		if not context.ready then
			return false, "not_ready"
		end
		if context.race ~= raceId then
			return false, "race"
		end
		if not context.alive then
			return false, "dead"
		end
		local option = data.option(raceId, slot, optionId)
		if not option then
			return false, "option"
		end
		if not context.hasTemplates(option) then
			return false, "templates"
		end
		local races = chosen[player] or {}
		chosen[player] = races
		local slots = races[raceId] or {}
		races[raceId] = slots
		slots[slot] = optionId
		return true, nil
	end

	-- A copy of the chosen slots of this race, or nil when the player never chose one.
	function looks.get(player: any, raceId: string): { [string]: string }?
		local slots = chosen[player] and chosen[player][raceId]
		return slots and table.clone(slots)
	end

	function looks.forget(player: any)
		chosen[player] = nil
		CooldownGate.forget(rate, player)
	end

	return looks
end

return PlayerLooks
