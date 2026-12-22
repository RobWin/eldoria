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

-- facts: destination, loaded, alive, distance, range, race, worn, extra (units beyond the starter kit).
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
	elseif facts.worn ~= 0 then
		return "worn_equipment"
	elseif facts.extra ~= 0 then
		return "not_empty"
	end
	return nil
end

-- Studio test mode can teleport. A hub always leaves; a realm only when this play test reached it
-- through a departure (it has a transit nonce). A realm opened directly keeps the player and runs again.
function TravelRules.canTeleport(isStudio: boolean, isHub: boolean, nonce: any): boolean
	return not isStudio or isHub or nonce ~= nil
end

TravelRules.MESSAGES = table.freeze({
	no_destination = "This gate leads nowhere yet",
	not_loaded = "Your profile is still loading",
	dead = "You cannot do that right now",
	out_of_range = "Move closer to the gate",
	no_race = "Choose your race in front of the gate first",
	worn_equipment = "Take off your equipment and put it into the settlement chest first",
	not_empty = "Put everything except your starter kit into the settlement chest first",
	travelling = "You are already travelling",
	arriving = "Your settlement chest is still on its way",
	busy = "Please wait a moment",
	cooldown = "Please wait a moment",
	studio = "This Studio session cannot travel between places; nothing was changed",
	not_ready = "The gates are not ready yet",
	invalid = "Your settlement chest cannot travel; nothing was changed",
} :: { [string]: string })

return TravelRules
