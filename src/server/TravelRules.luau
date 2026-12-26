--!strict
-- Pure rules of using a hub gate (no Roblox services).

local TravelRules = {}

-- Distance from a point to a box, both in the box's own space (0 inside).
function TravelRules.boxDistance(x: number, y: number, z: number, sx: number, sy: number, sz: number): number
	local dx = math.max(math.abs(x) - sx / 2, 0)
	local dy = math.max(math.abs(y) - sy / 2, 0)
	local dz = math.max(math.abs(z) - sz / 2, 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- facts: destination, loaded, alive, distance, range, race.
-- nil = may leave the hub, else the refusal code.
function TravelRules.departureRefusal(facts: any): string?
	if facts.destination == nil then
		return "no_destination"
	elseif facts.loaded ~= true then
		return "not_loaded"
	elseif facts.alive ~= true then
		return "dead"
	elseif type(facts.distance) ~= "number" or not (facts.distance <= facts.range) then
		return "out_of_range"
	elseif facts.race == nil then
		return "no_race"
	end
	return nil
end

-- Studio test mode can teleport. A hub always leaves; a realm only when this play test reached it
-- through a departure (it has a transit nonce). A realm opened directly keeps the player and runs again.
function TravelRules.canTeleport(isStudio: boolean, isHub: boolean, nonce: any): boolean
	return not isStudio or isHub or nonce ~= nil
end

-- Departure confirmation: the first trigger asks, a second one of the same player on the same gate
-- within CONFIRM_SECONDS departs. pending: { [player]: { gate, expiresAt } }, owned by the caller,
-- one-shot and cleared on leave. `now` is injected.
TravelRules.CONFIRM_SECONDS = 8

-- Returns "ask" (entry stored) or "depart" (entry consumed).
function TravelRules.confirmStep(pending: { [any]: any }, player: any, gate: any, now: number): string
	local entry = pending[player]
	pending[player] = nil
	if entry ~= nil and entry.gate == gate and now <= entry.expiresAt then
		return "depart"
	end
	pending[player] = { gate = gate, expiresAt = now + TravelRules.CONFIRM_SECONDS }
	return "ask"
end

function TravelRules.clearConfirm(pending: { [any]: any }, player: any)
	pending[player] = nil
end

-- Player-facing messages are Loc catalog keys ({ key, args }); the client turns them into its language.
TravelRules.CONFIRM_MESSAGE =
	table.freeze({ key = "travel.confirm", args = table.freeze({ seconds = TravelRules.CONFIRM_SECONDS }) })

TravelRules.FALLBACK_MESSAGE = table.freeze({ key = "refusal.illegal_state" })

local function message(key: string): { key: string }
	return table.freeze({ key = key })
end

TravelRules.MESSAGES = table.freeze({
	no_destination = message("travel.no_destination"),
	not_loaded = message("travel.not_loaded"),
	dead = message("travel.dead"),
	out_of_range = message("travel.out_of_range"),
	no_race = message("travel.no_race"),
	not_removed = message("travel.not_removed"),
	travelling = message("travel.travelling"),
	arriving = message("travel.arriving"),
	busy = message("travel.busy"),
	cooldown = message("travel.cooldown"),
	studio = message("travel.studio"),
	not_ready = message("travel.not_ready"),
	invalid = message("travel.invalid"),
} :: { [string]: { key: string } })

return TravelRules
