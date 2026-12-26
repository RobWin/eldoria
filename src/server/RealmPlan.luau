--!strict
-- Pure layout of a realm run (no Roblox services, no random numbers): fixed start points, guarded loot
-- camps with bosses, and extraction points. The same markers and terrain always give the same plan, so
-- the points are predefined; the start used by a player is picked at random elsewhere (RealmRules).
-- Points authored in Studio win: any RunStart or EnemyCamp marker replaces the computed list of that
-- kind, authored extraction points are always kept. tools/studio/realm-layout-bake.luau writes the
-- computed plan into the place as such markers, to be moved by hand.
-- A camp marker with a guard id (attribute GuardSite) is a guard camp: it is added to the other camps, guards
-- exactly the containers linked to its site, and is never dropped. Containers with a guard id belong to nobody else.
-- Distances are horizontal studs. ALL NUMBERS ARE PLACEHOLDERS until playtests.

-- instance: the marker, opaque here. guard: the id of the guarded site a container belongs to.
export type Spot = { x: number, y: number, z: number, instance: any?, guard: string? }
export type Camp = {
	x: number,
	y: number,
	z: number,
	boss: boolean,
	containers: { Spot }, -- the loot markers this camp guards
	spawns: { Spot }, -- enemy places; the first one is the boss's in a boss camp
	guard: string?, -- only a guard camp: the id of its site
	guardKind: string?, -- for example "bandit" (RealmEnemies)
	authored: boolean?, -- spawns are SpawnPoint parts: every one is manned, on the floor below it
	dropped: number?, -- SpawnPoint parts beyond MAX_SPAWNS
	mob: { [string]: number }?, -- validated marker attributes of MOB_LIMITS
	radius: number, -- the area its enemies defend (EnemyBrain)
	round: { Spot }, -- the way its patrol walks; empty = nobody can walk around here
	loop: boolean, -- the round is closed; otherwise there and back
	route: string?, -- only a patrol: the name of its way; all its enemies walk it
}
-- A way from EnemyPatrol markers. One point only = a guarded spot on the road.
export type Patrol = { name: string, points: { Spot }, loop: boolean, boss: boolean, guardKind: string? }
export type Extraction = { x: number, y: number, z: number, authored: boolean, instance: any? }
export type Bounds = { minX: number, maxX: number, minZ: number, maxZ: number }
export type Input = {
	containers: { Spot },
	starts: { Spot },
	-- Spot plus boss: boolean?, guardKind: string?, points: { Spot }? (SpawnPoint parts, guard camps only),
	-- radius: number?, mob: { [string]: number }?, problems: { string }?
	camps: { any },
	patrols: { Patrol }?,
	extraction: { Spot },
	fallbackStarts: { Spot }?, -- SpawnZone centres, used when no start can be computed
	bounds: Bounds?, -- the 2D map; computed extraction points stay inside it
}
export type Probes = {
	terrainAt: (x: number, z: number) -> number?, -- nil without terrain or on water
	firstSolidIsTerrain: (x: number, z: number) -> boolean, -- nothing solid above the terrain
}
export type Plan = {
	starts: { Spot },
	camps: { Camp },
	extraction: { Extraction },
	guards: { [any]: string }, -- container instance -> guard id; its loot is locked until the camps are cleared
	problems: { string },
	sites: { [string]: boolean }?, -- RealmLayout only: the ids of the guard camps; nil = unknown
	unknownGuards: boolean?, -- RealmLayout only: the guard links could not be read, so every container counts as guarded
}

local RealmPlan = {}

RealmPlan.START_COUNT = 20
RealmPlan.START_SPACING = 600
RealmPlan.SAFE_RADIUS = 220 -- start to every loot site; enemies notice players from at most 60 studs
RealmPlan.LOOT_RADIUS = 900 -- camps "around" a start
RealmPlan.MIN_CAMPS_PER_START = 2
RealmPlan.CAMPS_PER_START = 4
RealmPlan.SITE_SPACING = 180
RealmPlan.CONTAINER_RADIUS = 60
RealmPlan.CONTAINERS_PER_CAMP = 3
RealmPlan.MAX_SPAWNS = 5
-- Optional attributes of an EnemyCamp marker and their largest value (whole numbers from 1). They replace the
-- values of the enemy kind for every enemy of the camp.
RealmPlan.MOB_LIMITS = { AggroRange = 200, LeashRange = 500, WanderRadius = 100 }
RealmPlan.EXTRACT_MIN = 1000 -- about 1 minute at 16 studs/s
RealmPlan.EXTRACT_MAX = 2500 -- about 2.5 minutes
RealmPlan.EXTRACT_PER_START = 2
RealmPlan.EXTRACT_CLEARANCE = 150
RealmPlan.EXTRACT_SPACING = 500
RealmPlan.EXTRACT_MAP_MARGIN = 100 -- to the edge of the 2D map, so the marker can be seen

-- An enemy camp defends this area unless its marker says otherwise (attribute GuardRadius, within the limits).
RealmPlan.GUARD_RADIUS = 90
RealmPlan.GUARD_RADIUS_MIN = 25
RealmPlan.GUARD_RADIUS_MAX = 250
RealmPlan.LEASH_RADIUS_MIN = 10 -- without GuardRadius the area follows LeashRange, down to this
RealmPlan.PATROL_REACH = 250 -- farthest point of a way from its middle: enemies vanish 500 studs from a player

local START_RINGS = { 300, 450 }
local EXTRACT_RINGS = { 1500, 1250, 1800, 2200 }
local SPAWN_RINGS = { 16, 24, 32 }
local PATROL_SPAWN_RINGS = { 6, 12, 18 }
local GUARD_SPAWN_RINGS = { 16, 24, 32, 40, 52, 64, 80 } -- a wreck or a mound covers the inner ones
local FLAT_SAMPLE = 6 -- studs around a point
local FLAT_SPREAD = 5 -- largest height difference there
local ROUND_MAX = 50 -- studs of a camp's round around it
local ROUND_POINTS = 8
local ROUTE_SAMPLES = 48
local ROUTE_MAX_WATER = 1 -- samples without dry terrain on the direct way
local ROUTE_MAX_SLOPE = 1 -- height per horizontal stud between two samples (about 45 degrees)

local function distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function nearestDistance(point: any, list: { any }): number
	local best = math.huge
	for _, other in ipairs(list) do
		best = math.min(best, distance(point, other))
	end
	return best
end

local function onRing(centre: any, radius: number, index: number, count: number): (number, number)
	local angle = 2 * math.pi * index / count
	return centre.x + radius * math.cos(angle), centre.z + radius * math.sin(angle)
end

-- Open, dry and nearly level ground, or nil.
local function standable(x: number, z: number, probes: Probes): Spot?
	local y = probes.terrainAt(x, z)
	if y == nil or y ~= y or math.abs(y) == math.huge or not probes.firstSolidIsTerrain(x, z) then
		return nil
	end
	local low, high = y, y
	for index = 0, 3 do
		local side = probes.terrainAt(onRing({ x = x, z = z }, FLAT_SAMPLE, index, 4))
		if side == nil then
			return nil
		end
		low, high = math.min(low, side), math.max(high, side)
	end
	return if high - low <= FLAT_SPREAD then { x = x, y = y, z = z } else nil
end

-- A rough look along the direct way; no path finding. A wall steeper than the limit always blocks.
local function walkable(from: Spot, to: Spot, probes: Probes): boolean
	local step = distance(from, to) / ROUTE_SAMPLES
	local water = 0
	local last, gap = from.y, 1
	for index = 1, ROUTE_SAMPLES do
		local t = index / ROUTE_SAMPLES
		local y = probes.terrainAt(from.x + (to.x - from.x) * t, from.z + (to.z - from.z) * t)
		if y == nil then
			water += 1
			gap += 1
		elseif math.abs(y - last) > ROUTE_MAX_SLOPE * step * gap then
			return false
		else
			last, gap = y, 1
		end
	end
	return water <= ROUTE_MAX_WATER
end

local function byPosition(a: any, b: any): boolean
	if a.x ~= b.x then
		return a.x < b.x
	elseif a.z ~= b.z then
		return a.z < b.z
	end
	return a.y < b.y
end

local function sorted(list: { any }): { any }
	local copy = table.clone(list)
	table.sort(copy, byPosition)
	return copy
end

-- Enemy places around a camp, spread over the directions.
local function enemySpots(centre: any, rings: { number }, probes: Probes): { Spot }
	local out: { Spot } = {}
	for _, radius in ipairs(rings) do
		for _, index in ipairs({ 0, 4, 2, 6, 1, 5, 3, 7 }) do
			if #out >= RealmPlan.MAX_SPAWNS then
				return out
			end
			local x, z = onRing(centre, radius, index, 8)
			if nearestDistance({ x = x, z = z }, out) >= 10 then
				local spot = standable(x, z, probes)
				if spot then
					table.insert(out, spot)
				end
			end
		end
	end
	return out
end

-- The valid mob attributes of a camp marker (nil = none) and what is wrong with the others, which are ignored.
function RealmPlan.mobOverrides(read: (name: string) -> any): ({ [string]: number }?, { string })
	local out: { [string]: number }? = nil
	local problems: { string } = {}
	for _, name in ipairs({ "AggroRange", "LeashRange", "WanderRadius" }) do
		local value = read(name)
		local limit = RealmPlan.MOB_LIMITS[name]
		if value == nil then
			continue
		elseif type(value) == "number" and value >= 1 and value <= limit and value % 1 == 0 then
			local map = out or {}
			map[name] = value
			out = map
		else
			table.insert(
				problems,
				string.format(
					"attribute %s = %s ignored, not a whole number from 1 to %d",
					name,
					tostring(value),
					limit
				)
			)
		end
	end
	return out, problems
end

-- The attribute GuardRadius of a marker within the limits, nil = not set.
local function ownRadius(marker: any): number?
	local value = marker.radius
	if type(value) ~= "number" or value ~= value then
		return nil
	end
	return math.clamp(value, RealmPlan.GUARD_RADIUS_MIN, RealmPlan.GUARD_RADIUS_MAX)
end

local function farthestDistance(point: any, list: { any }): number
	local farthest = 0
	for _, other in ipairs(list) do
		farthest = math.max(farthest, distance(point, other))
	end
	return farthest
end

-- The area of a camp: its GuardRadius as given, else its LeashRange, else the default. The last two grow when an
-- enemy place lies outside, so nobody starts outside its area.
local function areaRadius(marker: any, spawns: { Spot }): number
	local own = ownRadius(marker)
	if own then
		return own
	end
	local leash = marker.mob and marker.mob.LeashRange
	local radius = if leash
		then math.clamp(leash, RealmPlan.LEASH_RADIUS_MIN, RealmPlan.GUARD_RADIUS_MAX)
		else RealmPlan.GUARD_RADIUS
	local farthest = farthestDistance(marker, spawns)
	return if farthest > radius then farthest + 5 else radius
end

-- A closed round about a camp, over the ground on which an enemy can stand; fewer than four points are no round.
local function roundAbout(centre: any, radius: number, probes: Probes): { Spot }
	local out: { Spot } = {}
	for index = 0, ROUND_POINTS - 1 do
		local x, z = onRing(centre, math.min(radius * 0.6, ROUND_MAX), index, ROUND_POINTS)
		local spot = standable(x, z, probes)
		if spot then
			table.insert(out, spot)
		end
	end
	return if #out >= 4 then out else {}
end

-- The enemies of a way stand at its first point; its place is the middle, so the whole way is near it.
local function makePatrolCamp(patrol: Patrol, probes: Probes): Camp
	local x, z = 0, 0
	local round: { Spot } = {}
	for _, point in ipairs(patrol.points) do
		x += point.x / #patrol.points
		z += point.z / #patrol.points
		-- On a bridge or a floor the marker is the only height known.
		table.insert(round, { x = point.x, y = probes.terrainAt(point.x, point.z) or point.y, z = point.z })
	end
	local first = round[1]
	return {
		x = x,
		y = first.y,
		z = z,
		boss = patrol.boss,
		containers = {},
		spawns = enemySpots(first, PATROL_SPAWN_RINGS, probes),
		guardKind = patrol.guardKind or "bandit",
		radius = RealmPlan.GUARD_RADIUS,
		round = round,
		loop = patrol.loop,
		route = patrol.name,
	}
end

local function makeCamp(centre: any, boss: boolean, containers: { Spot }, probes: Probes): Camp
	local guarded: { Spot } = {}
	for _, container in ipairs(containers) do
		if distance(centre, container) <= RealmPlan.CONTAINER_RADIUS then
			table.insert(guarded, container)
		end
	end
	table.sort(guarded, function(a, b)
		local da, db = distance(centre, a), distance(centre, b)
		return if da ~= db then da < db else byPosition(a, b)
	end)
	while #guarded > RealmPlan.CONTAINERS_PER_CAMP do
		table.remove(guarded)
	end
	local spawns = enemySpots(centre, SPAWN_RINGS, probes)
	local radius = areaRadius(centre, spawns)
	return {
		x = centre.x,
		y = centre.y,
		z = centre.z,
		boss = boss,
		containers = guarded,
		spawns = spawns,
		guardKind = centre.guardKind,
		mob = centre.mob,
		radius = radius,
		round = roundAbout(centre, radius, probes),
		loop = true,
	}
end

-- A guard camp takes every container of its site, at any distance and in any number. SpawnPoint parts replace the
-- computed enemy places; their order does not depend on the order of the parts in the place.
local function makeGuardCamp(marker: any, containers: { Spot }, probes: Probes): Camp
	local linked: { Spot } = {}
	for _, container in ipairs(containers) do
		if container.guard == marker.guard then
			table.insert(linked, container)
		end
	end
	local points: { Spot } = sorted(marker.points or {})
	local authored = #points > 0
	local dropped = math.max(#points - RealmPlan.MAX_SPAWNS, 0)
	for _ = 1, dropped do
		table.remove(points)
	end
	local spawns = if authored then points else enemySpots(marker, GUARD_SPAWN_RINGS, probes)
	local radius = areaRadius(marker, spawns)
	return {
		x = marker.x,
		y = marker.y,
		z = marker.z,
		boss = marker.boss == true,
		containers = linked,
		spawns = spawns,
		guard = marker.guard,
		guardKind = marker.guardKind,
		authored = if authored then true else nil,
		dropped = if dropped > 0 then dropped else nil,
		mob = marker.mob,
		radius = radius,
		-- A round lies on the terrain, which is below a platform or a hall: those enemies stroll instead.
		round = if authored then {} else roundAbout(marker, radius, probes),
		loop = true,
	}
end

-- Loot sites: containers thinned out to one per SITE_SPACING, only where enemies can stand and
-- not next to a guard camp.
local function lootSites(containers: { Spot }, guardCamps: { Camp }, probes: Probes): { Camp }
	local sites: { Camp } = {}
	for _, container in ipairs(containers) do
		if
			nearestDistance(container, sites) >= RealmPlan.SITE_SPACING
			and nearestDistance(container, guardCamps) >= RealmPlan.SITE_SPACING
		then
			local camp = makeCamp(container, false, containers, probes)
			if #camp.spawns > 0 then
				table.insert(sites, camp)
			end
		end
	end
	return sites
end

local function campsAround(start: Spot, sites: { Camp }): { Camp }
	local out: { Camp } = {}
	for _, site in ipairs(sites) do
		if distance(start, site) <= RealmPlan.LOOT_RADIUS then
			table.insert(out, site)
		end
	end
	table.sort(out, function(a, b)
		local da, db = distance(start, a), distance(start, b)
		return if da ~= db then da < db else byPosition(a, b)
	end)
	return out
end

-- Farthest-first choice, so the starts spread over the whole map.
local function chooseStarts(
	sites: { Camp },
	guarded: { any }, -- guard camps and the points of patrols
	containers: { Spot },
	probes: Probes
): { Spot }
	local candidates: { any } = {}
	for _, site in ipairs(sites) do
		for _, radius in ipairs(START_RINGS) do
			for index = 0, 7 do
				local x, z = onRing(site, radius, index, 8)
				local candidate: any = { x = x, y = 0, z = z, gap = math.huge }
				-- Every container counts, also one without a camp: chests attract players and fights.
				if
					nearestDistance(candidate, containers) >= RealmPlan.SAFE_RADIUS
					and nearestDistance(candidate, guarded) >= RealmPlan.SAFE_RADIUS
					and #campsAround(candidate, sites) >= RealmPlan.MIN_CAMPS_PER_START
				then
					table.insert(candidates, candidate)
				end
			end
		end
	end
	local starts: { Spot } = {}
	while #starts < RealmPlan.START_COUNT do
		local best: number? = nil
		for index, candidate in ipairs(candidates) do
			if
				candidate.gap >= RealmPlan.START_SPACING
				and (best == nil or candidate.gap > candidates[best].gap)
			then
				best = index
			end
		end
		if best == nil then
			break
		end
		local chosen = candidates[best]
		chosen.gap = -1 -- used or unusable
		local spot = standable(chosen.x, chosen.z, probes)
		if spot then
			table.insert(starts, spot)
			for _, candidate in ipairs(candidates) do
				candidate.gap = math.min(candidate.gap, distance(candidate, spot))
			end
		end
	end
	return starts
end

-- The nearest camps of every start; the farthest of them holds the boss unless one is near already.
local function chooseCamps(starts: { Spot }, sites: { Camp }): { Camp }
	local used: { [Camp]: boolean } = {}
	local out: { Camp } = {}
	for _, start in ipairs(starts) do
		local around = campsAround(start, sites)
		local hasBoss = false
		local last: Camp? = nil
		for index = 1, math.min(#around, RealmPlan.CAMPS_PER_START) do
			local camp = around[index]
			hasBoss = hasBoss or camp.boss
			last = camp
			if not used[camp] then
				used[camp] = true
				table.insert(out, camp)
			end
		end
		if last and not hasBoss then
			last.boss = true
		end
	end
	return out
end

local function onMap(x: number, z: number, bounds: Bounds?): boolean
	if bounds == nil then
		return true
	end
	local margin = RealmPlan.EXTRACT_MAP_MARGIN
	return x >= bounds.minX + margin
		and x <= bounds.maxX - margin
		and z >= bounds.minZ + margin
		and z <= bounds.maxZ - margin
end

local function addExtraction(
	starts: { Spot },
	camps: { Camp },
	containers: { Spot },
	points: { Extraction },
	bounds: Bounds?,
	probes: Probes
)
	local function reachable(start: Spot): number
		local count = 0
		for _, point in ipairs(points) do
			local d = distance(start, point)
			if
				d >= RealmPlan.EXTRACT_MIN
				and d <= RealmPlan.EXTRACT_MAX
				and walkable(start, point, probes)
			then
				count += 1
			end
		end
		return count
	end
	for number, start in ipairs(starts) do
		local missing = RealmPlan.EXTRACT_PER_START - reachable(start)
		for _, radius in ipairs(EXTRACT_RINGS) do
			for step = 0, 15 do
				if missing <= 0 then
					break
				end
				-- 5 is coprime to 16: neighbours in the list lie in different directions.
				local x, z = onRing(start, radius, (number + step * 5) % 16, 16)
				local at = { x = x, z = z }
				if
					onMap(x, z, bounds)
					and nearestDistance(at, camps) >= RealmPlan.EXTRACT_CLEARANCE
					and nearestDistance(at, containers) >= RealmPlan.CONTAINER_RADIUS
					and nearestDistance(at, starts) >= RealmPlan.EXTRACT_MIN / 2
					and nearestDistance(at, points) >= RealmPlan.EXTRACT_SPACING
				then
					local spot = standable(x, z, probes)
					if spot and walkable(start, spot, probes) then
						table.insert(points, { x = spot.x, y = spot.y, z = spot.z, authored = false })
						missing -= 1
					end
				end
			end
		end
	end
end

-- What is wrong with the guarded sites; a person has to fix the markers in Studio.
local function guardProblems(camps: { Camp }, containers: { Spot }): { string }
	local problems: { string } = {}
	local campsOf: { [string]: number } = {}
	for _, camp in ipairs(camps) do
		if camp.guard ~= nil then
			campsOf[camp.guard] = (campsOf[camp.guard] or 0) + 1
			if campsOf[camp.guard] == 2 then
				table.insert(
					problems,
					string.format("guard site %s: several camps, all of them must be cleared", camp.guard)
				)
			end
			if camp.dropped ~= nil then
				table.insert(
					problems,
					string.format(
						"guard camp %s: %d SpawnPoint parts too many, only %d are used",
						camp.guard,
						camp.dropped,
						RealmPlan.MAX_SPAWNS
					)
				)
			end
			if #camp.containers == 0 then
				table.insert(problems, string.format("guard camp %s: no linked loot container", camp.guard))
			end
			if #camp.spawns == 0 then
				table.insert(
					problems,
					string.format("guard camp %s: no enemy place, it locks nothing", camp.guard)
				)
			end
		end
	end
	for _, camp in ipairs(camps) do
		local near: Camp? = nil
		for _, other in ipairs(camps) do
			if
				camp.guard == nil
				and other.guard ~= nil
				and distance(camp, other) < RealmPlan.SITE_SPACING
				and (near == nil or distance(camp, other) < distance(camp, near))
			then
				near = other
			end
		end
		if near then
			table.insert(
				problems,
				string.format(
					"camp (%.0f, %.0f): only %.0f studs from guard camp %s",
					camp.x,
					camp.z,
					distance(camp, near),
					tostring(near.guard)
				)
			)
		end
	end
	local reported: { [string]: boolean } = {}
	for _, container in ipairs(containers) do
		local guard = container.guard
		if guard ~= nil and campsOf[guard] == nil and not reported[guard] then
			reported[guard] = true
			table.insert(
				problems,
				string.format(
					"container (%.0f, %.0f): guard site %s has no camp, its loot stays locked",
					container.x,
					container.z,
					guard
				)
			)
		end
	end
	return problems
end

local function findProblems(plan: Plan, input: Input, computed: number, probes: Probes): { string }
	local problems = guardProblems(plan.camps, sorted(input.containers))
	local function report(start: Spot, text: string)
		table.insert(problems, string.format("start (%.0f, %.0f): %s", start.x, start.z, text))
	end
	if #input.starts == 0 and computed < RealmPlan.START_COUNT then
		table.insert(
			problems,
			string.format("only %d of %d starts could be computed", computed, RealmPlan.START_COUNT)
		)
	end
	if #plan.camps == 0 then
		table.insert(problems, "no camps")
	end
	for _, camp in ipairs(plan.camps) do
		if camp.route ~= nil then
			local farthest = 0
			for _, point in ipairs(camp.round) do
				farthest = math.max(farthest, distance(camp, point))
			end
			if farthest > RealmPlan.PATROL_REACH then
				table.insert(
					problems,
					string.format(
						"patrol %s: a point is %.0f studs from its middle, split it (limit %d)",
						camp.route,
						farthest,
						RealmPlan.PATROL_REACH
					)
				)
			end
		end
		if #camp.spawns == 0 and camp.guard == nil then
			table.insert(problems, string.format("camp (%.0f, %.0f): no enemy place", camp.x, camp.z))
		end
	end
	for _, marker in ipairs(input.starts) do
		if probes.terrainAt(marker.x, marker.z) == nil then
			report(marker, "no dry terrain")
		end
	end
	local cutOff: { Spot } = {} -- starts whose nearest extraction point (the one the HUD shows) is cut off
	for _, start in ipairs(plan.starts) do
		local nearest: Extraction? = nil
		for _, point in ipairs(plan.extraction) do
			if nearest == nil or distance(start, point) < distance(start, nearest) then
				nearest = point
			end
		end
		if nearest and not walkable(start, nearest, probes) then
			table.insert(cutOff, start)
		end
		if nearestDistance(start, plan.camps) < RealmPlan.SAFE_RADIUS then
			report(start, "closer than " .. RealmPlan.SAFE_RADIUS .. " studs to a camp")
		end
		local camps, bosses, exits = 0, 0, 0
		for _, camp in ipairs(plan.camps) do
			if distance(start, camp) <= RealmPlan.LOOT_RADIUS then
				camps += 1
				bosses += if camp.boss then 1 else 0
			end
		end
		for _, point in ipairs(plan.extraction) do
			if distance(start, point) <= RealmPlan.EXTRACT_MAX and walkable(start, point, probes) then
				exits += 1
			end
		end
		if camps == 0 then
			report(start, "no camp in reach")
		elseif bosses == 0 then
			report(start, "no boss in reach")
		end
		if exits == 0 then
			report(start, "no extraction point on a direct dry way")
		end
	end
	if #cutOff > 0 then
		table.insert(
			problems,
			string.format(
				"%d starts: the nearest extraction point is not on a direct dry way (first at (%.0f, %.0f))",
				#cutOff,
				cutOff[1].x,
				cutOff[1].z
			)
		)
	end
	return problems
end

-- What is wrong with the opt-ins of the camp markers themselves.
local function markerProblems(markers: { any }): { string }
	local problems: { string } = {}
	for _, marker in ipairs(markers) do
		local function report(text: string)
			table.insert(problems, string.format("camp marker (%.0f, %.0f): %s", marker.x, marker.z, text))
		end
		if marker.guard == nil and marker.points ~= nil and #marker.points > 0 then
			report("SpawnPoint parts need the attribute GuardSite, ignored")
		end
		local radius = ownRadius(marker)
		local farthest = farthestDistance(marker, marker.points or {})
		if marker.guard ~= nil and radius and farthest > radius then
			report(
				string.format("a SpawnPoint is %.0f studs away, outside GuardRadius %.0f", farthest, radius)
			)
		end
		for _, problem in ipairs(marker.problems or {}) do
			report(problem)
		end
	end
	return problems
end

function RealmPlan.build(input: Input, probes: Probes): Plan
	local containers = sorted(input.containers)
	local free: { Spot } = {} -- containers no guard camp owns
	local guards: { [any]: string } = {}
	for _, container in ipairs(containers) do
		if container.guard == nil then
			table.insert(free, container)
		elseif container.instance ~= nil then
			guards[container.instance] = container.guard
		end
	end
	local authoredCamps: { Camp } = {}
	local guardCamps: { Camp } = {}
	for _, marker in ipairs(sorted(input.camps)) do
		if marker.guard ~= nil then
			table.insert(guardCamps, makeGuardCamp(marker, containers, probes))
		else
			table.insert(authoredCamps, makeCamp(marker, marker.boss == true, free, probes))
		end
	end
	local patrolCamps: { Camp } = {}
	local guarded: { any } = table.clone(guardCamps)
	for _, patrol in ipairs(input.patrols or {}) do
		local camp = makePatrolCamp(patrol, probes)
		table.insert(patrolCamps, camp)
		for _, point in ipairs(camp.round) do
			table.insert(guarded, point)
		end
	end
	local hasCamps = #authoredCamps > 0
	local sites = if hasCamps then authoredCamps else lootSites(free, guardCamps, probes)

	local starts: { Spot } = {}
	if #input.starts > 0 then
		for _, marker in ipairs(sorted(input.starts)) do
			local y = probes.terrainAt(marker.x, marker.z) or marker.y
			table.insert(starts, { x = marker.x, y = y, z = marker.z })
		end
	else
		starts = chooseStarts(sites, guarded, containers, probes)
	end
	local computed = if #input.starts > 0 then 0 else #starts
	if #starts == 0 and input.fallbackStarts ~= nil then
		for _, marker in ipairs(sorted(input.fallbackStarts)) do
			local y = probes.terrainAt(marker.x, marker.z)
			if y ~= nil then
				table.insert(starts, { x = marker.x, y = y, z = marker.z })
			end
		end
		-- These starts were not chosen for safety: drop what lies too near to them. Guard camps stay: without
		-- them their loot would be locked for good.
		local function clear(list: { Camp }): { Camp }
			local out: { Camp } = {}
			for _, camp in ipairs(list) do
				if nearestDistance(camp, starts) >= RealmPlan.SAFE_RADIUS then
					table.insert(out, camp)
				end
			end
			return out
		end
		sites, authoredCamps = clear(sites), clear(authoredCamps)
	end
	local camps = if hasCamps then authoredCamps else chooseCamps(starts, sites)
	for _, camp in ipairs(guardCamps) do
		table.insert(camps, camp) -- after the others, so the enemies of those stay the same
	end
	for _, camp in ipairs(patrolCamps) do
		table.insert(camps, camp)
	end

	local extraction: { Extraction } = {}
	for _, marker in ipairs(sorted(input.extraction)) do
		table.insert(
			extraction,
			{ x = marker.x, y = marker.y, z = marker.z, authored = true, instance = marker.instance }
		)
	end
	addExtraction(starts, camps, containers, extraction, input.bounds, probes)

	local plan: Plan =
		{ starts = starts, camps = camps, extraction = extraction, guards = guards, problems = {} }
	plan.problems = findProblems(plan, input, computed, probes)
	for _, problem in ipairs(markerProblems(sorted(input.camps))) do
		table.insert(plan.problems, problem)
	end
	return plan
end

return RealmPlan
