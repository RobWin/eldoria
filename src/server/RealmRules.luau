--!strict
-- Pure rules of a realm run (no Roblox services): where a character is placed, which extraction points a
-- solo player may use and which loot containers get a chest. rng() returns a number in [0, 1).

export type Zone = { x: number, z: number, radius: number }
export type Point = { x: number, y: number, z: number }
export type Probes = {
	terrainAt: (x: number, z: number) -> number?, -- surface height; nil without terrain or on water
	firstSolidIsTerrain: (x: number, z: number) -> boolean, -- nothing solid above the terrain
}

local RealmRules = {}

-- Only a small part of a SpawnZone's Radius is used, so players arrive near the authored centre.
RealmRules.SPAWN_RADIUS_FRACTION = 0.25
RealmRules.SPAWN_RADIUS_MAX = 30
RealmRules.SPAWN_ATTEMPTS = 24
RealmRules.CHEST_COUNT = 40

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function RealmRules.spawnRadius(radius: any): number
	if not isFinite(radius) or radius <= 0 then
		return 0
	end
	return math.min(radius * RealmRules.SPAWN_RADIUS_FRACTION, RealmRules.SPAWN_RADIUS_MAX)
end

-- One index in 1..n.
local function pickIndex(n: number, rng: () -> number): number
	return math.clamp(math.floor(rng() * n) + 1, 1, n)
end

-- A random ground point near a random zone centre. Open terrain is preferred; when every attempt lies
-- under something solid, the first point with terrain is used. nil = no terrain at any attempt. The
-- height always comes from terrainAt, never from the marker.
function RealmRules.pickSpawn(zones: { Zone }, rng: () -> number, probes: Probes): Point?
	if #zones == 0 then
		return nil
	end
	local covered: Point? = nil
	for _ = 1, RealmRules.SPAWN_ATTEMPTS do
		local zone = zones[pickIndex(#zones, rng)]
		local distance = RealmRules.spawnRadius(zone.radius) * math.sqrt(rng())
		local angle = 2 * math.pi * rng()
		local x = zone.x + distance * math.cos(angle)
		local z = zone.z + distance * math.sin(angle)
		local y = probes.terrainAt(x, z)
		if y ~= nil and isFinite(y) then
			local point = { x = x, y = y, z = z }
			if probes.firstSolidIsTerrain(x, z) then
				return point
			end
			covered = covered or point
		end
	end
	return covered
end

-- Key, CoOp, Hidden and unknown kinds are not usable in the solo slice.
function RealmRules.isFreeExtraction(kind: any): boolean
	return kind == "Free"
end

function RealmRules.horizontalDistance(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

-- Index and horizontal distance of the nearest point, or nil for an empty list.
function RealmRules.nearest(points: { { x: number, z: number } }, x: number, z: number): (number?, number)
	local best: number? = nil
	local bestDistance = math.huge
	for index, point in ipairs(points) do
		local distance = RealmRules.horizontalDistance(point.x, point.z, x, z)
		if distance < bestDistance then
			best, bestDistance = index, distance
		end
	end
	return best, bestDistance
end

-- Splits the loot markers into those a camp of the run layout guards (matched by instance) and the others.
function RealmRules.splitGuarded(markers: { any }, camps: { { containers: { any } } }): ({ any }, { any })
	local wanted: { [any]: boolean } = {}
	for _, camp in ipairs(camps) do
		for _, container in ipairs(camp.containers) do
			if container.instance ~= nil then
				wanted[container.instance] = true
			end
		end
	end
	local guarded, others = {}, {}
	for _, marker in ipairs(markers) do
		table.insert(if wanted[marker.instance] then guarded else others, marker)
	end
	return guarded, others
end

-- Up to `count` distinct entries of `list` in random order (partial Fisher-Yates on a copy).
function RealmRules.sample<T>(list: { T }, count: number, rng: () -> number): { T }
	local pool = table.clone(list)
	local out: { T } = {}
	for i = 1, math.min(count, #pool) do
		local j = i + pickIndex(#pool - i + 1, rng) - 1
		pool[i], pool[j] = pool[j], pool[i]
		table.insert(out, pool[i])
	end
	return out
end

return RealmRules
