--!strict
--[[
	The characters whose falls the server measures. EldoriaFallDamage.server fills it and steps it; in a place
	without fall damage it stays empty and moved() does nothing.

	Every server code that moves a player character calls FallDamage.moved(character) right before the move,
	else the way down counts as a fall.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rules = require(ReplicatedStorage:WaitForChild("Eldoria"):WaitForChild("FallDamageRules"))

local FallDamage = {}

local trackers: { [any]: any } = {}

function FallDamage.watch(character: any)
	trackers[character] = Rules.new()
end

function FallDamage.unwatch(character: any)
	trackers[character] = nil
end

function FallDamage.moved(character: any)
	local tracker = trackers[character]
	if tracker then
		Rules.moved(tracker)
	end
end

-- Part of MaxHealth the fall that ended with this sample costs, 0 for none. race = RaceData entry, nil without one.
function FallDamage.step(character: any, sample: any, race: any): number
	local tracker = trackers[character]
	local height = if tracker then Rules.step(tracker, sample) else nil
	return if height then Rules.fraction(height, race and race.FallMult) else 0
end

return FallDamage
