--!strict
-- Pure spawning rules of the ambient animals (no Instances, no services). Positions are { x, z } in studs.
-- `probes` = { surfaceAt(x, z) -> (y?, materialName?), open(x, z) -> nothing solid above the terrain }.

export type Point = { x: number, z: number }

local WildlifeRules = {}

WildlifeRules.RING_MIN = 80
WildlifeRules.RING_MAX = 200
WildlifeRules.DESPAWN = 300
WildlifeRules.PER_PLAYER = 6
WildlifeRules.TOTAL = 24
WildlifeRules.HERD_RADIUS = 10
WildlifeRules.SPECIES = { "Deer", "RoeDeer", "Rabbit" } -- ambient only; the wolf stays an enemy
WildlifeRules.HERD = { Deer = { 2, 4 }, RoeDeer = { 1, 3 }, Rabbit = { 2, 4 } }
-- Natural ground; water, paving and built materials are refused.
WildlifeRules.MATERIALS =
	{ Grass = true, LeafyGrass = true, Ground = true, Mud = true, Sand = true, Snow = true }
local PATH_STEP = 5
local SPOT_TRIES = 8

local function distance(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Which animals a place role gets: `ambient` around players, `showcase` around the spawn, `farm` in the villages.
WildlifeRules.MODES = {
	hub = { ambient = false, showcase = true, farm = false },
	sandbox = { ambient = true, showcase = true, farm = false },
	realm = { ambient = true, showcase = false, farm = true },
}

function WildlifeRules.modes(role: any): any
	return (WildlifeRules.MODES :: any)[role]
end

function WildlifeRules.nearest(position: Point, players: { Point }): (number, Point?)
	local best, at = math.huge, nil
	for _, player in players do
		local d = distance(position, player)
		if d < best then
			best, at = d, player
		end
	end
	return best, at
end

-- Is a player sprinting: horizontal speed (studs/s) of at least `enter` times the own base speed of the race
-- (MovementClips.SPRINT_ENTER and baseSpeed). Walking and jogging at the base speed never count.
function WildlifeRules.sprinting(velocityX: number, velocityZ: number, base: number, enter: number): boolean
	return math.sqrt(velocityX ^ 2 + velocityZ ^ 2) >= enter * base
end

-- Ground height where an animal may stand, else nil.
function WildlifeRules.standable(probes: any, x: number, z: number): number?
	local y, material = probes.surfaceAt(x, z)
	if y == nil or not WildlifeRules.MATERIALS[material] or not probes.open(x, z) then
		return nil
	end
	return y
end

-- May an animal walk in a straight line: natural dry ground all the way, open sky at the goal.
function WildlifeRules.walkable(probes: any, from: Point, to: Point): boolean
	local steps = math.max(1, math.ceil(distance(from, to) / PATH_STEP))
	for i = 1, steps do
		local t = i / steps
		local _, material = probes.surfaceAt(from.x + (to.x - from.x) * t, from.z + (to.z - from.z) * t)
		if not WildlifeRules.MATERIALS[material] then
			return false
		end
	end
	return probes.open(to.x, to.z)
end

local function inRing(position: Point, players: { Point }): boolean
	local d = WildlifeRules.nearest(position, players)
	return d >= WildlifeRules.RING_MIN and d <= WildlifeRules.RING_MAX
end

-- One herd for one player, or nil: { species, spots = { { x, y, z } } }. `animals` = positions of all living ones,
-- `species` = the species whose model is built.
function WildlifeRules.plan(
	player: Point,
	players: { Point },
	animals: { Point },
	species: { string },
	random: () -> number,
	probes: any
): any
	local near = 0
	for _, animal in animals do
		if distance(player, animal) <= WildlifeRules.DESPAWN then
			near += 1
		end
	end
	local room = math.min(WildlifeRules.PER_PLAYER - near, WildlifeRules.TOTAL - #animals)
	if room <= 0 or #species == 0 then
		return nil
	end
	local kind = species[math.min(#species, math.floor(random() * #species) + 1)]
	local herd = (WildlifeRules.HERD :: any)[kind]
	local size = math.min(room, herd[1] + math.floor(random() * (herd[2] - herd[1] + 1)))
	for _ = 1, SPOT_TRIES do
		local angle = random() * 2 * math.pi
		local radius = WildlifeRules.RING_MIN + random() * (WildlifeRules.RING_MAX - WildlifeRules.RING_MIN)
		local centre = { x = player.x + math.cos(angle) * radius, z = player.z + math.sin(angle) * radius }
		if not inRing(centre, players) or not WildlifeRules.standable(probes, centre.x, centre.z) then
			continue
		end
		local spots = {}
		for _ = 1, size * 3 do
			local x = centre.x + (random() * 2 - 1) * WildlifeRules.HERD_RADIUS
			local z = centre.z + (random() * 2 - 1) * WildlifeRules.HERD_RADIUS
			local y = WildlifeRules.standable(probes, x, z)
			if y and inRing({ x = x, z = z }, players) then
				table.insert(spots, { x = x, y = y, z = z })
				if #spots == size then
					break
				end
			end
		end
		if #spots > 0 then
			return { species = kind, spots = spots }
		end
	end
	return nil
end

return WildlifeRules
