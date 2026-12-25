--!strict
-- Plain-number geometry of the enemy AI (no Roblox types, so every rule runs under Lune). Points are { x, y, z };
-- distances and directions are horizontal, angles are degrees.

export type Point = { x: number, y: number, z: number }

local EnemyGeometry = {}

function EnemyGeometry.distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Unit direction from a to b; (0, 0) when they are the same place.
function EnemyGeometry.direction(a: any, b: any): (number, number)
	local dx, dz = b.x - a.x, b.z - a.z
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 1e-6 then
		return 0, 0
	end
	return dx / length, dz / length
end

function EnemyGeometry.toward(from: any, to: any, studs: number): Point
	local dx, dz = EnemyGeometry.direction(from, to)
	return { x = from.x + dx * studs, y = from.y, z = from.z + dz * studs }
end

-- The point `radius` studs from centre, `degrees` turned away from the direction (dx, dz).
function EnemyGeometry.around(centre: any, dx: number, dz: number, degrees: number, radius: number): Point
	local angle = math.rad(degrees)
	local cos, sin = math.cos(angle), math.sin(angle)
	return {
		x = centre.x + (dx * cos - dz * sin) * radius,
		y = centre.y,
		z = centre.z + (dx * sin + dz * cos) * radius,
	}
end

-- Unsigned angle between two unit directions; 180 when one of them has no length (nothing is known to be ahead).
function EnemyGeometry.angle(ax: number, az: number, bx: number, bz: number): number
	if (ax == 0 and az == 0) or (bx == 0 and bz == 0) then
		return 180
	end
	return math.deg(math.acos(math.clamp(ax * bx + az * bz, -1, 1)))
end

return EnemyGeometry
