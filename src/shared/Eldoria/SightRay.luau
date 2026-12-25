--!strict
--[[
	Eldoria sight ray (#345) - pure helper: is the straight line between two points free of world blocks?
	Invisible parts without collision (harvested nodes, taken pickups, markers, zones) do not count, the same
	see-through rule as EnemyHost (CanCollide false and Transparency >= SEE_THROUGH). Such a part is skipped
	by casting again with it excluded, so a wall right behind it is still found. Anything else, a missing
	Position or running out of steps blocks (fail closed). The world comes in through `cast`:
	cast(origin, direction, ignore) -> { Instance, Position }? . Only the operators of Vector3 are used.
]]

local SightRay = {}

SightRay.MAX_STEPS = 16
SightRay.SEE_THROUGH = 0.9
SightRay.END_DISTANCE = 0.1 -- the line is clear when this little or less remains behind a see-through hit

function SightRay.seeThrough(part: any): boolean
	return part ~= nil
		and part:IsA("BasePart")
		and part.CanCollide == false
		and part.Transparency >= SightRay.SEE_THROUGH
end

function SightRay.clear(cast: (any, any, { any }) -> any, from: any, to: any, ignore: { any }): boolean
	local excluded = table.clone(ignore)
	for _ = 1, SightRay.MAX_STEPS do
		local hit = cast(from, to - from, excluded)
		if hit == nil then
			return true
		end
		local part, position = hit.Instance, hit.Position
		if position == nil or not SightRay.seeThrough(part) then
			return false
		end
		if (to - position).Magnitude <= SightRay.END_DISTANCE then
			return true
		end
		table.insert(excluded, part)
	end
	return false
end

return SightRay
