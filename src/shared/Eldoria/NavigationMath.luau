--!strict
--[[
	Eldoria navigation math: pure, no Instances, no requires.
	Convention: world -Z is NORTH (heading 0), +X is EAST (90), +Z SOUTH (180), -X WEST (270).
	Heading and bearing are degrees in [0, 360). Map space: u runs west to east (0..1), v runs
	north to south (0..1, v = 0 at extents.minZ).
]]

export type Extents = { minX: number, maxX: number, minZ: number, maxZ: number }

local NavigationMath = {}

NavigationMath.MAX_COORD = 1e6 -- sanity bound for any accepted coordinate

local DEG = 180 / math.pi
local EPS = 1e-9

function NavigationMath.isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

-- Wraps any finite angle into [0, 360).
function NavigationMath.normalizeDeg(deg: number): number
	local r = deg % 360
	if r ~= r or r >= 360 then
		return 0
	end
	return r
end

-- Signed shortest turn from `from` to `to` in (-180, 180].
function NavigationMath.signedDelta(from: number, to: number): number
	local d = (to - from) % 360
	if d > 180 then
		d -= 360
	end
	return d
end

local function headingOf(dx: number, dz: number): number?
	if not (NavigationMath.isFinite(dx) and NavigationMath.isFinite(dz)) then
		return nil
	end
	if dx * dx + dz * dz < EPS then
		return nil
	end
	return NavigationMath.normalizeDeg(math.atan2(dx, -dz) * DEG)
end

-- Heading of a look vector (only its X/Z part counts). nil for a zero or non-finite vector (looking
-- straight up or down); callers keep the previous heading then.
function NavigationMath.headingFromLook(lookX: number, lookZ: number, offsetDeg: number?): number?
	local h = headingOf(lookX, lookZ)
	if h == nil then
		return nil
	end
	return NavigationMath.normalizeDeg(h + (offsetDeg or 0))
end

-- Bearing from a position to a target; nil when they coincide or inputs are not finite.
function NavigationMath.bearingTo(px: number, pz: number, tx: number, tz: number): number?
	return headingOf(tx - px, tz - pz)
end

function NavigationMath.distance(px: number, pz: number, tx: number, tz: number): number
	local dx, dz = tx - px, tz - pz
	return math.sqrt(dx * dx + dz * dz)
end

-- Allocation-free variant: returns visible, offset (-1..1, clamped to the edge when not visible).
function NavigationMath.compassOffset(heading: number, bearing: number, halfFov: number): (boolean, number)
	local d = NavigationMath.signedDelta(heading, bearing)
	if d > halfFov then
		return false, 1
	elseif d < -halfFov then
		return false, -1
	end
	return true, d / halfFov
end

export type CompassMarker = { visible: boolean, offset: number, clamped: boolean }

-- Position of a bearing on the compass bar. offset is -1 (left edge) .. 1 (right edge) relative to the
-- centre; a bearing outside +-halfFov is clamped to the nearest edge with clamped = true, visible = false.
function NavigationMath.compassMarker(heading: number, bearing: number, halfFov: number): CompassMarker
	local d = NavigationMath.signedDelta(heading, bearing)
	if d > halfFov then
		return { visible = false, offset = 1, clamped = true }
	elseif d < -halfFov then
		return { visible = false, offset = -1, clamped = true }
	end
	return { visible = true, offset = d / halfFov, clamped = false }
end

local CARDINALS: { [number]: string } = {
	[0] = "N",
	[45] = "NE",
	[90] = "E",
	[135] = "SE",
	[180] = "S",
	[225] = "SW",
	[270] = "W",
	[315] = "NW",
}

-- Letter label for 0/45/90/... degrees, otherwise nil.
function NavigationMath.cardinalLabel(deg: number): string?
	return CARDINALS[NavigationMath.normalizeDeg(math.floor(deg + 0.5)) % 360]
end

-- Fills `out` (cleared first, reused by the caller) with the ticks inside +-halfFov of `heading`:
-- each entry { deg, offset } where deg is the normalised tick angle and offset is -1..1. Returns the count.
function NavigationMath.visibleTicks(
	heading: number,
	halfFov: number,
	step: number,
	out: { { deg: number, offset: number } }
): number
	local count = 0
	local first = math.ceil((heading - halfFov) / step)
	local last = math.floor((heading + halfFov) / step)
	for i = first, last do
		count += 1
		local deg = i * step
		local entry = out[count]
		if entry == nil then
			entry = { deg = 0, offset = 0 }
			out[count] = entry
		end
		entry.deg = NavigationMath.normalizeDeg(deg)
		entry.offset = (deg - heading) / halfFov
	end
	for i = #out, count + 1, -1 do
		out[i] = nil
	end
	return count
end

function NavigationMath.validExtents(e: any): boolean
	if type(e) ~= "table" then
		return false
	end
	for _, k in ipairs({ "minX", "maxX", "minZ", "maxZ" }) do
		local v = e[k]
		if not NavigationMath.isFinite(v) or math.abs(v) > NavigationMath.MAX_COORD then
			return false
		end
	end
	return e.maxX > e.minX and e.maxZ > e.minZ
end

function NavigationMath.contains(e: Extents, x: number, z: number): boolean
	return x >= e.minX and x <= e.maxX and z >= e.minZ and z <= e.maxZ
end

-- Clamps a point into the extents.
function NavigationMath.clampToExtents(e: Extents, x: number, z: number): (number, number)
	return math.clamp(x, e.minX, e.maxX), math.clamp(z, e.minZ, e.maxZ)
end

-- Waypoint validation (also reserved for the future server-validated party ping): type, finite,
-- bounded, inside extents. Returns true plus x/z (copies), or false plus a reason code.
function NavigationMath.validateWaypoint(e: any, x: any, z: any): (boolean, any, any)
	if not NavigationMath.validExtents(e) then
		return false, "bad_extents", nil
	end
	if type(x) ~= "number" or type(z) ~= "number" then
		return false, "bad_type", nil
	end
	if not (NavigationMath.isFinite(x) and NavigationMath.isFinite(z)) then
		return false, "not_finite", nil
	end
	if not NavigationMath.contains(e, x, z) then
		return false, "out_of_bounds", nil
	end
	return true, x, z
end

-- World X/Z to map space (u east, v south). Out-of-range inputs are clamped into 0..1.
function NavigationMath.worldToMap(e: Extents, x: number, z: number): (number, number)
	local u = (x - e.minX) / (e.maxX - e.minX)
	local v = (z - e.minZ) / (e.maxZ - e.minZ)
	return math.clamp(u, 0, 1), math.clamp(v, 0, 1)
end

-- Inverse of worldToMap (inputs clamped into 0..1).
function NavigationMath.mapToWorld(e: Extents, u: number, v: number): (number, number)
	u = math.clamp(u, 0, 1)
	v = math.clamp(v, 0, 1)
	return e.minX + u * (e.maxX - e.minX), e.minZ + v * (e.maxZ - e.minZ)
end

-- Map click snapping: the point nearest to map position (u, v) on a map of width x height pixels, if
-- within radiusPx. Points outside the extents are never returned.
function NavigationMath.snapToPoint(
	e: Extents,
	points: { any },
	u: number,
	v: number,
	width: number,
	height: number,
	radiusPx: number
): any
	local best, bestDistance = nil, radiusPx
	for _, point in ipairs(points) do
		if NavigationMath.contains(e, point.x, point.z) then
			local pu, pv = NavigationMath.worldToMap(e, point.x, point.z)
			local du, dv = (pu - u) * width, (pv - v) * height
			local d = math.sqrt(du * du + dv * dv)
			if d <= bestDistance then
				best, bestDistance = point, d
			end
		end
	end
	return best
end

return NavigationMath
