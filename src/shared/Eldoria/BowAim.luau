--!strict
-- Pure aim maths of the bow client (no requires, no services). The Vector3 values come from the caller; this module only
-- uses their operators. The result is an aim HINT: the server derives origin, direction and hit itself
-- (vendor Combat.onBowRelease) and refuses a point that is not finite or not inside +-1e6.

local BowAim = {}

BowAim.MAX_COORDINATE = 1e6 -- vendor Combat MAX_AIM_MAGNITUDE

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- Same rule as the server's isSanePoint.
function BowAim.isSane(point: any): boolean
	for _, value in ipairs({ point.X, point.Y, point.Z }) do
		if not finite(value) or math.abs(value) >= BowAim.MAX_COORDINATE then
			return false
		end
	end
	return true
end

-- Segment to raycast for the screen centre: start and span (direction * range). It starts where the camera ray passes the
-- character, so nothing between the camera and the character can be hit. nil for unusable input.
function BowAim.cast(cameraPosition: any, direction: any, characterPosition: any, range: any): (any, any)
	if not finite(range) or range <= 0 then
		return nil, nil
	end
	if
		not (BowAim.isSane(cameraPosition) and BowAim.isSane(direction) and BowAim.isSane(characterPosition))
	then
		return nil, nil
	end
	if direction.Magnitude < 1e-6 then
		return nil, nil
	end
	local unit = direction.Unit
	local skip = math.max(0, (characterPosition - cameraPosition):Dot(unit))
	return cameraPosition + unit * skip, unit * range
end

-- The point to send: the hit, or the end of the segment (maximum range) without one. nil when it is not sane.
function BowAim.point(start: any, span: any, hitPosition: any): any
	local point = if hitPosition ~= nil then hitPosition else start + span
	return if BowAim.isSane(point) then point else nil
end

return table.freeze(BowAim)
