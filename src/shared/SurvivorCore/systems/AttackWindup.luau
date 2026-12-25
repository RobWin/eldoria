--!strict
--[[
	AttackWindup — pure decision rule for a mob attack that resolves after a wind-up.
	Content-free and require-free (no Instances, no `game`, no `script`), so Mobs.luau requires it
	and the Lune tests load it directly. The engine owns the rule; the game only supplies numbers
	(model attributes AttackWindup / AttackReach, read by Mobs.resolveMob).

	Decide({ mobAlive, targetAlive, distance, attackRange, reach, inArc, clear }) -> "land" | "whiff"
	  "land" iff the mob and the target are both alive and the target is still within
	  attackRange + reach studs, not outside the arc and not behind something solid when the wind-up ends;
	  otherwise "whiff".
	inArc(lookX, lookZ, toX, toZ, degrees) -> boolean
	  whether the horizontal offset lies within the arc of `degrees` around the look direction. Somebody
	  standing inside the mob (under 1.5 studs) always does.
]]

local AttackWindup = {}

export type Inputs = {
	mobAlive: boolean,
	targetAlive: boolean,
	distance: number,
	attackRange: number,
	reach: number?,
	inArc: boolean?, -- missing = not asked for
	clear: boolean?, -- nothing solid in between; missing = not asked for
}

local function finite(v: any): number?
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return nil
	end
	return v
end

function AttackWindup.Decide(inputs: Inputs): string
	if type(inputs) ~= "table" or inputs.mobAlive ~= true or inputs.targetAlive ~= true then
		return "whiff"
	end
	if inputs.inArc == false or inputs.clear == false then
		return "whiff"
	end
	local distance = finite(inputs.distance)
	local range = finite(inputs.attackRange)
	if distance == nil or range == nil then
		return "whiff"
	end
	local reach = finite(inputs.reach) or 0
	if reach < 0 then
		reach = 0
	end
	if distance <= range + reach then
		return "land"
	end
	return "whiff"
end

function AttackWindup.inArc(lookX: number, lookZ: number, toX: number, toZ: number, degrees: number): boolean
	local length, look = math.sqrt(toX * toX + toZ * toZ), math.sqrt(lookX * lookX + lookZ * lookZ)
	if length < 1.5 then
		return true
	end
	-- Not a number or no look direction: no hit.
	return look > 0 and (toX * lookX + toZ * lookZ) / (length * look) >= math.cos(math.rad(degrees / 2)) - 1e-6
end

return AttackWindup
