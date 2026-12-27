--!strict
--[[
	Where the starter mission "Erster Erfolg" (issue #443) stands: a chest 30 to 36 studs from the start point, a
	cart to one side of it and the weak guard between them. Pure: every world question is an injected probe, so the
	rules run in Lune with fakes. Only what the server can see counts (terrain, solid parts, the markers it was
	given); trees of the client are invisible, so open ground and clear boxes are checked, never assumed.

	ChestPlacement.evaluate decides the chest (flat, open terrain, its own box clear). It clears only the chest box,
	so the guard and the cart spots are checked here on their own. The cart stands beside the line from the start to
	the chest, never on it: ContainerAccess.refusal casts a ray from the head to the chest, and a cart on the way
	would make the chest impossible to open. All positions keep clear of the `avoid` circles (start zones, other
	start points, extraction points).

	probes:
	  terrainAt(x, z) -> number?                 terrain surface; nil without terrain or on water
	  firstSolidIsTerrain(x, z) -> boolean       nothing solid (canopy, roof) above the terrain
	  clearBox(centre, size) -> boolean          no collidable part in the axis-aligned box
	avoid: { { x, z, radius } }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ChestPlacement = require(ReplicatedStorage.Eldoria.ChestPlacement)

export type Vec = { x: number, y: number, z: number }
export type Probes = {
	terrainAt: (x: number, z: number) -> number?,
	firstSolidIsTerrain: (x: number, z: number) -> boolean,
	clearBox: (centre: Vec, size: Vec) -> boolean,
}
export type Circle = { x: number, z: number, radius: number }
export type Plan = {
	chest: Vec, -- bottom centre of the chest body
	chestFacing: { x: number, z: number }, -- unit vector from the chest toward the start
	cart: Vec, -- bottom centre of the cart; its long side runs along `chestFacing`
	guard: Vec, -- ground under the guard
	angle: number,
	distance: number,
}

local FirstSuccessPlacement = {}

FirstSuccessPlacement.ANGLE_STEPS = 16
FirstSuccessPlacement.DISTANCES = { 33, 30, 36 }
FirstSuccessPlacement.AVOID_MARGIN = 6 -- studs beyond a circle
FirstSuccessPlacement.MAX_HEIGHT_STEP = 3 -- chest, cart and guard stand on nearly one level
FirstSuccessPlacement.CART_SIDE = 8 -- studs from the line start-chest to the cart
FirstSuccessPlacement.GUARD_SIDE = 4.5
FirstSuccessPlacement.GUARD_FRONT = 3 -- the guard stands this far toward the start
FirstSuccessPlacement.CART_HALF_LENGTH = 3
FirstSuccessPlacement.CART_HALF_WIDTH = 1.8
local CHEST_BOX = { x = 5.8, y = 3.6, z = 5.8 } -- the chest turned to any side
local GUARD_BOX = { x = 3.5, y = 6, z = 3.5 }
local CART_BOX = { x = 7.5, y = 4, z = 7.5 }
local CART_SPREAD = 2

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function avoided(x: number, z: number, avoid: { Circle }): boolean
	for _, circle in ipairs(avoid) do
		local reach = circle.radius + FirstSuccessPlacement.AVOID_MARGIN
		local dx, dz = x - circle.x, z - circle.z
		if dx * dx + dz * dz < reach * reach then
			return true
		end
	end
	return false
end

-- Does the segment (ax, az)-(bx, bz) cross the rectangle around (cx, cz) whose long side runs along (ux, uz)?
-- Slab test in the frame of the rectangle; `grow` widens it for the width of a head.
function FirstSuccessPlacement.segmentHitsRect(
	ax: number,
	az: number,
	bx: number,
	bz: number,
	cx: number,
	cz: number,
	ux: number,
	uz: number,
	halfLength: number,
	halfWidth: number,
	grow: number
): boolean
	local function toLocal(x: number, z: number): (number, number)
		local dx, dz = x - cx, z - cz
		return dx * ux + dz * uz, -dx * uz + dz * ux -- along, across
	end
	local a1, a2 = toLocal(ax, az)
	local b1, b2 = toLocal(bx, bz)
	local lo, hi = 0, 1
	local limits = { halfLength + grow, halfWidth + grow }
	local from = { a1, a2 }
	local delta = { b1 - a1, b2 - a2 }
	for i = 1, 2 do
		local limit = limits[i]
		if math.abs(delta[i]) < 1e-9 then
			if from[i] < -limit or from[i] > limit then
				return false
			end
		else
			local t1 = (-limit - from[i]) / delta[i]
			local t2 = (limit - from[i]) / delta[i]
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			lo = math.max(lo, t1)
			hi = math.min(hi, t2)
			if lo > hi then
				return false
			end
		end
	end
	return true
end

local function level(x: number, z: number, around: { { number } }, probes: Probes): (number?, number?)
	local lowest, highest = math.huge, -math.huge
	for _, offset in ipairs(around) do
		local px, pz = x + offset[1], z + offset[2]
		local y = probes.terrainAt(px, pz)
		if y == nil or not isFinite(y) or not probes.firstSolidIsTerrain(px, pz) then
			return nil, nil
		end
		lowest = math.min(lowest, y)
		highest = math.max(highest, y)
	end
	return lowest, highest
end

-- One candidate: the chest at (cx, cz), seen from `origin`. nil when anything is not acceptable.
local function candidate(origin: Vec, cx: number, cz: number, probes: Probes, avoid: { Circle }): Plan?
	local dx, dz = origin.x - cx, origin.z - cz
	local length = math.sqrt(dx * dx + dz * dz)
	if length < 1e-6 then
		return nil
	end
	local ux, uz = dx / length, dz / length -- toward the start
	local vx, vz = -uz, ux -- to the side
	local S = FirstSuccessPlacement

	local gx = cx + vx * S.GUARD_SIDE + ux * S.GUARD_FRONT
	local gz = cz + vz * S.GUARD_SIDE + uz * S.GUARD_FRONT
	local kx = cx + vx * S.CART_SIDE + ux
	local kz = cz + vz * S.CART_SIDE + uz
	if avoided(cx, cz, avoid) or avoided(gx, gz, avoid) or avoided(kx, kz, avoid) then
		return nil
	end

	local chestProbes: ChestPlacement.Probes = {
		terrainAt = probes.terrainAt,
		firstSolidIsTerrain = probes.firstSolidIsTerrain,
		isClear = function(centre: ChestPlacement.Vec): boolean
			return probes.clearBox({ x = centre.x, y = centre.y + 0.55, z = centre.z }, CHEST_BOX)
		end,
	}
	local chest = ChestPlacement.evaluate(cx, cz, chestProbes)
	if chest == nil then
		return nil
	end

	-- The guard: one point of ground, standing room above it.
	local guardY = level(gx, gz, { { 0, 0 } }, probes)
	if guardY == nil or math.abs(guardY - chest.y) > S.MAX_HEIGHT_STEP then
		return nil
	end
	if not probes.clearBox({ x = gx, y = guardY + 3.2, z = gz }, GUARD_BOX) then
		return nil
	end

	-- The cart: centre and the four corners of its footprint, roughly level.
	local hl, hw = S.CART_HALF_LENGTH, S.CART_HALF_WIDTH
	local corners = { { 0, 0 } }
	for _, sl in ipairs({ -hl, hl }) do
		for _, sw in ipairs({ -hw, hw }) do
			table.insert(corners, { ux * sl + vx * sw, uz * sl + vz * sw })
		end
	end
	local lowest, highest = level(kx, kz, corners, probes)
	if lowest == nil or highest == nil or highest - lowest > CART_SPREAD then
		return nil
	end
	if math.abs(lowest - chest.y) > S.MAX_HEIGHT_STEP then
		return nil
	end
	if not probes.clearBox({ x = kx, y = lowest + 2, z = kz }, CART_BOX) then
		return nil
	end
	-- The cart must not stand on the way from the start to the chest (the head-to-chest ray of the access check).
	if S.segmentHitsRect(origin.x, origin.z, cx, cz, kx, kz, ux, uz, hl, hw, 1.5) then
		return nil
	end

	return {
		chest = { x = chest.x, y = chest.y, z = chest.z },
		chestFacing = { x = ux, z = uz },
		cart = { x = kx, y = lowest, z = kz },
		guard = { x = gx, y = guardY, z = gz },
		angle = 0,
		distance = length,
	}
end

-- First acceptable plan around `origin` (the player's start point), or nil. `firstAngle` (radians) only
-- decides in which direction the search begins, so two players do not always meet on the same side.
function FirstSuccessPlacement.plan(origin: Vec, firstAngle: number, probes: Probes, avoid: { Circle }): Plan?
	if not (isFinite(origin.x) and isFinite(origin.y) and isFinite(origin.z) and isFinite(firstAngle)) then
		return nil
	end
	local steps = FirstSuccessPlacement.ANGLE_STEPS
	for step = 0, steps - 1 do
		local angle = firstAngle + step * 2 * math.pi / steps
		for _, distance in ipairs(FirstSuccessPlacement.DISTANCES) do
			local found = candidate(
				origin,
				origin.x + math.cos(angle) * distance,
				origin.z + math.sin(angle) * distance,
				probes,
				avoid
			)
			if found then
				found.angle = angle
				return found
			end
		end
	end
	return nil
end

return FirstSuccessPlacement
