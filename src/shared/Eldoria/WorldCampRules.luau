--!strict
--[[
	Eldoria - site selection for the hideout models as scenery on the normal maps (pure: no Roblox Instances, no requires,
	no services, no random numbers). The server script src/server/WorldCamps.server.luau reads the world, calls these
	rules and places the models. Tests: tests/shared/WorldCampRulesCases.luau.

	Camps (tent + campfire) sit on a 55-95 stud ring around an enemy camp; houses stand at a loot chest with no enemy spawn
	within 75 studs, aligned so that the house's own chest spot lands on the chest. Everything is decorative: no loot.
	All distances are horizontal studs. Exclusions are plain circles { x, z, r, id? } or segments { ax, az, bx, bz, r }.
	ALL NUMBERS ARE PLACEHOLDERS until a Studio walk test.
]]

local WorldCampRules = {}

WorldCampRules.RING_MIN = 55
WorldCampRules.RING_MAX = 95
WorldCampRules.MAX_CAMPS = 12
WorldCampRules.MAX_HOUSES = 4
WorldCampRules.HOUSE_SPAWN_CLEARANCE = 75
WorldCampRules.CLUSTER_LINK = 60 -- spawns closer than this belong to one sandbox camp
WorldCampRules.MARGIN = 4 -- extra clearance to every exclusion
WorldCampRules.FIRE_RADIUS = 8
WorldCampRules.TENT_RADIUS = 11
WorldCampRules.TENT_DISTANCE = 17 -- campfire to tent, away from the enemy camp
WorldCampRules.CAMP_MAX_SPREAD = 1.5 -- terrain height spread under one camp item
WorldCampRules.HOUSE_MAX_SPREAD = 4
WorldCampRules.HOUSE_MAX_STEP = 1.5 -- door side: floor top above the ground in front of the door
WorldCampRules.LARGE_VISIBLE = 10 -- a visible non-collidable part this long (canopy) blocks
WorldCampRules.INVISIBLE = 0.9 -- from this transparency a part is not a visible obstacle

-- Game axes of the house stage (HideoutModels): x, y up, z towards the door, relative to the plot centre on the ground.
-- tests/shared/WorldCampRulesCases.luau pins these against the generated data.
WorldCampRules.HOUSE = {
	halfX = 25.1, -- foundation 50.2 wide
	halfZ = 21.1, -- foundation 42.2 deep
	frontZ = 30, -- the approach in front of the door that must stay free
	doorZ = 25.5, -- ground sampled here, three points across the door
	doorX = 3,
	floorRise = 1.4, -- floor top above the origin; the chest centre is 1.25 above the floor top
	chestHalf = 1.25,
	plinthRise = 1.2, -- the foundation box spans origin .. origin + 1.2
}

local YAW_STEP = math.pi / 2

-- Rotation of Roblox CFrame.Angles(0, yaw, 0) applied to the horizontal vector (x, z).
function WorldCampRules.rotate(yaw: number, x: number, z: number): (number, number)
	local c, s = math.cos(yaw), math.sin(yaw)
	return x * c + z * s, -x * s + z * c
end

local function distance(ax: number, az: number, bx: number, bz: number): number
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end
WorldCampRules.distance = distance

local function segmentDistance(px: number, pz: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local length2 = dx * dx + dz * dz
	if length2 == 0 then
		return distance(px, pz, ax, az)
	end
	local t = math.clamp(((px - ax) * dx + (pz - az) * dz) / length2, 0, 1)
	return distance(px, pz, ax + t * dx, az + t * dz)
end
WorldCampRules.segmentDistance = segmentDistance

-- Nine points: the centre and eight on the circle.
function WorldCampRules.circleSamples(x: number, z: number, radius: number): { { x: number, z: number } }
	local out = { { x = x, z = z } }
	for k = 0, 7 do
		local a = k * math.pi / 4
		table.insert(out, { x = x + radius * math.cos(a), z = z + radius * math.sin(a) })
	end
	return out
end

-- Groups of spawns, linked when two are closer than `link` (single linkage). Only groups of two or more count, the
-- anchor is the centre of the group. Order: by the first spawn of the group.
function WorldCampRules.clusterCamps(
	spawns: { any },
	link: number
): { { x: number, z: number, count: number } }
	local group: { number } = {}
	for i = 1, #spawns do
		group[i] = i
	end
	local function find(i: number): number
		while group[i] ~= i do
			group[i] = group[group[i]]
			i = group[i]
		end
		return i
	end
	for i = 1, #spawns do
		for j = i + 1, #spawns do
			if distance(spawns[i].x, spawns[i].z, spawns[j].x, spawns[j].z) < link then
				group[find(j)] = find(i)
			end
		end
	end
	local sums: { [number]: { x: number, z: number, count: number } } = {}
	local order: { number } = {}
	for i = 1, #spawns do
		local root = find(i)
		local entry = sums[root]
		if entry == nil then
			entry = { x = 0, z = 0, count = 0 }
			sums[root] = entry
			table.insert(order, root)
		end
		entry.x += spawns[i].x
		entry.z += spawns[i].z
		entry.count += 1
	end
	local out = {}
	for _, root in ipairs(order) do
		local entry = sums[root]
		if entry.count >= 2 then
			table.insert(out, { x = entry.x / entry.count, z = entry.z / entry.count, count = entry.count })
		end
	end
	return out
end

-- The first exclusion that a circle (x, z, radius) touches, with its margin, else nil. An exclusion with `ignore` as its id
-- is skipped.
local function circleHit(x: number, z: number, radius: number, exclusions: { any }, ignore: any?): any?
	local margin = WorldCampRules.MARGIN
	for _, e in ipairs(exclusions) do
		if ignore ~= nil and e.id == ignore then
			continue
		end
		local d
		if e.ax ~= nil then
			d = segmentDistance(x, z, e.ax, e.az, e.bx, e.bz)
		else
			d = distance(x, z, e.x, e.z)
		end
		if d <= e.r + radius + margin then
			return e
		end
	end
	return nil
end
WorldCampRules.circleHit = circleHit

-- Distance from (x, z) to the oriented rectangle of a house: 0 inside. Local axes: x across, z towards the door.
function WorldCampRules.rectDistance(opt: any, x: number, z: number): number
	local h = WorldCampRules.HOUSE
	local lx, lz = WorldCampRules.rotate(-opt.yaw, x - opt.ox, z - opt.oz)
	local dx = math.max(math.abs(lx) - h.halfX - 2, 0)
	local dz = math.max(-h.halfZ - 2 - lz, lz - h.frontZ, 0)
	return math.sqrt(dx * dx + dz * dz)
end

-- Is the house rectangle (with approach) free of every exclusion? Returns ok, kind of the hit.
function WorldCampRules.houseClear(opt: any, exclusions: { any }, ignore: any?): (boolean, string?)
	local margin = WorldCampRules.MARGIN
	for _, e in ipairs(exclusions) do
		if ignore ~= nil and e.id == ignore then
			continue
		end
		local d
		if e.ax ~= nil then
			d = math.huge
			local length = distance(e.ax, e.az, e.bx, e.bz)
			local steps = math.max(1, math.ceil(length / 4))
			for k = 0, steps do
				local t = k / steps
				d = math.min(
					d,
					WorldCampRules.rectDistance(opt, e.ax + (e.bx - e.ax) * t, e.az + (e.bz - e.az) * t)
				)
			end
		else
			d = WorldCampRules.rectDistance(opt, e.x, e.z)
		end
		if d <= e.r + margin then
			return false, e.kind or "excluded"
		end
	end
	return true, nil
end

-- Ring distances of an anchor: no radius -> 55..95 (sandbox); a guarded radius r -> from max(55, r + 13), five steps of 10.
function WorldCampRules.ringDistances(radius: number?): { number }
	local first = if radius == nil
		then WorldCampRules.RING_MIN
		else math.max(WorldCampRules.RING_MIN, radius + 13)
	local out = {}
	for k = 0, 4 do
		table.insert(out, first + k * 10)
	end
	return out
end

-- Candidate sites of one camp in a fixed order: the nearest ring first, twelve angles per ring, the start angle by
-- the camp index so neighbouring camps do not pick the same side.
function WorldCampRules.campCandidates(camp: any, index: number): { any }
	local out = {}
	local base = ((index * 17) % 30) * math.pi / 180
	for _, ring in ipairs(WorldCampRules.ringDistances(camp.radius)) do
		for k = 0, 11 do
			local a = base + k * math.pi / 6
			local ux, uz = math.cos(a), math.sin(a)
			local fx, fz = camp.x + ring * ux, camp.z + ring * uz
			table.insert(out, {
				ring = ring,
				fx = fx,
				fz = fz,
				tx = fx + WorldCampRules.TENT_DISTANCE * ux,
				tz = fz + WorldCampRules.TENT_DISTANCE * uz,
				tentYaw = math.atan2(-ux, -uz), -- the tent door (+z) looks at the fire
			})
		end
	end
	return out
end

local function segmentsOf(points: { any }, loop: boolean, r: number, kind: string, into: { any })
	for i, point in ipairs(points) do
		table.insert(into, { x = point.x, z = point.z, r = r, kind = kind })
		local nextPoint = points[i + 1] or (if loop and #points > 2 then points[1] else nil)
		if nextPoint ~= nil then
			table.insert(
				into,
				{ ax = point.x, az = point.z, bx = nextPoint.x, bz = nextPoint.z, r = r, kind = kind }
			)
		end
	end
end

-- The realm plan (RealmLayout.get()) as anchors (camps without a route, radius = the guarded radius), enemy spawns and
-- exclusions (camp areas, spawns, patrol rounds, starts, extractions).
function WorldCampRules.realmSites(plan: any): ({ any }, { any }, { any })
	local anchors, spawns, exclusions = {}, {}, {}
	for _, camp in ipairs(plan.camps) do
		if camp.route == nil then
			table.insert(anchors, { x = camp.x, z = camp.z, radius = camp.radius })
		end
		table.insert(spawns, { x = camp.x, z = camp.z })
		table.insert(exclusions, { x = camp.x, z = camp.z, r = camp.radius or 0, kind = "camp area" })
		for _, spot in ipairs(camp.spawns) do
			table.insert(spawns, { x = spot.x, z = spot.z })
			table.insert(exclusions, { x = spot.x, z = spot.z, r = 6, kind = "spawn" })
		end
		segmentsOf(camp.round, camp.loop, 5, "patrol", exclusions)
	end
	for _, start in ipairs(plan.starts) do
		table.insert(exclusions, { x = start.x, z = start.z, r = 12, kind = "start" })
	end
	for _, point in ipairs(plan.extraction) do
		table.insert(exclusions, { x = point.x, z = point.z, r = 14, kind = "extraction" })
	end
	return anchors, spawns, exclusions
end

-- Exclusions of the marker parts of the world. markers = { { tag, x, z, width?, depth? } } (width/depth: the size of a
-- HomePlot part). Every exclusion keeps its tag, so a user can tell a chest marker from the rest.
function WorldCampRules.markerExclusions(markers: { any }): { any }
	local out = {}
	for _, m in ipairs(markers) do
		local r = 6
		if m.tag == "HomePlot" and m.width ~= nil and m.depth ~= nil then
			r = 0.71 * math.max(m.width, m.depth) -- the plot square and its corners
		elseif m.tag == "ExtractionPoint" or m.tag == "SettlementChestAnchor" then
			r = 14
		end
		table.insert(out, { x = m.x, z = m.z, r = r, kind = "marker", tag = m.tag })
	end
	return out
end

-- The exclusions a house site sees: a LootContainer marker is where the chest stands, so it never blocks a house (the real
-- chests are excluded by id). Camps use the full list.
function WorldCampRules.houseExclusions(exclusions: { any }): { any }
	local out = {}
	for _, e in ipairs(exclusions) do
		if e.tag ~= "LootContainer" then
			table.insert(out, e)
		end
	end
	return out
end

-- Circles of a candidate against the exclusions: nil when free, else the kind of the first hit.
function WorldCampRules.campClear(c: any, exclusions: { any }): (boolean, string?)
	local fire = circleHit(c.fx, c.fz, WorldCampRules.FIRE_RADIUS, exclusions, nil)
	if fire ~= nil then
		return false, fire.kind or "excluded"
	end
	local tent = circleHit(c.tx, c.tz, WorldCampRules.TENT_RADIUS, exclusions, nil)
	if tent ~= nil then
		return false, tent.kind or "excluded"
	end
	return true, nil
end

local function count(reasons: { [string]: number }, reason: string)
	reasons[reason] = (reasons[reason] or 0) + 1
end

-- Walks the camps in order and asks `tryPlace(candidate, index)` -> ok, reason for each free candidate until one is
-- placed. A placed camp becomes an exclusion for the rest. Result: { placed, skipped = { [reason] = camps } }.
function WorldCampRules.selectCamps(
	camps: { any },
	exclusions: { any },
	tryPlace: (any, number) -> (boolean, string?)
): any
	local live = table.clone(exclusions)
	local result = { placed = 0, skipped = {} :: { [string]: number } }
	for index, camp in ipairs(camps) do
		if result.placed >= WorldCampRules.MAX_CAMPS then
			count(result.skipped, "camp cap")
			continue
		end
		local lastReason = "no free site"
		local done = false
		for _, c in ipairs(WorldCampRules.campCandidates(camp, index)) do
			local free, why = WorldCampRules.campClear(c, live)
			if not free then
				lastReason = why :: string
				continue
			end
			local ok, reason = tryPlace(c, index)
			if ok then
				done = true
				result.placed += 1
				table.insert(live, { x = c.fx, z = c.fz, r = WorldCampRules.FIRE_RADIUS, kind = "camp" })
				table.insert(live, { x = c.tx, z = c.tz, r = WorldCampRules.TENT_RADIUS, kind = "camp" })
				break
			end
			lastReason = reason or "refused"
		end
		if not done then
			count(result.skipped, lastReason)
		end
	end
	return result
end

-- Four turns of the house, the origin chosen so that the house's chest spot lands on (chestX, chestZ).
-- `chestCentre` = HideoutModels.stages.house.chest.centre. `first` rotates the order (0..3).
function WorldCampRules.houseOptions(
	chestX: number,
	chestZ: number,
	chestCentre: { number },
	first: number
): { any }
	local out = {}
	for k = 0, 3 do
		local yaw = ((k + first) % 4) * YAW_STEP
		local rx, rz = WorldCampRules.rotate(yaw, chestCentre[1], chestCentre[3])
		table.insert(out, { yaw = yaw, ox = chestX - rx, oz = chestZ - rz })
	end
	return out
end

-- Ground samples of one house option: foundation grid (5 x 5) and three points in front of the door.
function WorldCampRules.houseSamples(opt: any): ({ { x: number, z: number } }, { { x: number, z: number } })
	local h = WorldCampRules.HOUSE
	local function world(lx: number, lz: number): { x: number, z: number }
		local rx, rz = WorldCampRules.rotate(opt.yaw, lx, lz)
		return { x = opt.ox + rx, z = opt.oz + rz }
	end
	local foot = {}
	for i = 0, 4 do
		for j = 0, 4 do
			table.insert(foot, world(-h.halfX + i * h.halfX / 2, -h.halfZ + j * h.halfZ / 2))
		end
	end
	local door = {}
	for _, lx in ipairs({ -h.doorX, 0, h.doorX }) do
		table.insert(door, world(lx, h.doorZ))
	end
	return foot, door
end

-- Heights (n entries, nil = water or no terrain) -> the level of a camp item: origin height or nil, reason.
function WorldCampRules.campLevel(heights: { number? }, n: number): (number?, string?)
	if n == 0 then
		return nil, "no ground"
	end
	local high, low = -math.huge, math.huge
	for i = 1, n do
		local v = heights[i]
		if v == nil then
			return nil, "water"
		end
		high, low = math.max(high, v), math.min(low, v)
	end
	if high - low > WorldCampRules.CAMP_MAX_SPREAD then
		return nil, "slope"
	end
	return high - 0.2, nil
end

-- Heights of the foundation grid and the door points (arrays with holes: nil = water/none, pass `n` counts).
-- Returns { originY, floorTop, skirtBottom } or nil, reason.
function WorldCampRules.houseLevel(
	foot: { number? },
	footCount: number,
	door: { number? },
	doorCount: number
): (any, string?)
	local h = WorldCampRules.HOUSE
	local high, low = -math.huge, math.huge
	for i = 1, footCount do
		local v = foot[i]
		if v == nil then
			return nil, "water"
		end
		high, low = math.max(high, v), math.min(low, v)
	end
	if high - low > WorldCampRules.HOUSE_MAX_SPREAD then
		return nil, "slope"
	end
	local floorTop = high + 0.2
	for i = 1, doorCount do
		local v = door[i]
		if v == nil then
			return nil, "door water"
		end
		local step = floorTop - v
		if step > WorldCampRules.HOUSE_MAX_STEP then
			return nil, "door step"
		end
		if step < -0.1 then
			return nil, "door blocked"
		end
	end
	return { originY = floorTop - h.floorRise, floorTop = floorTop, skirtBottom = low - 0.5 }, nil
end

-- Houses at chests. chests = { { x, z, id } } in order, spawns = enemy places { x, z }. A chest with an enemy spawn within
-- HOUSE_SPAWN_CLEARANCE gets none. tryPlace(option, chest) -> ok, reason.
function WorldCampRules.selectHouses(
	chests: { any },
	spawns: { any },
	exclusions: { any },
	chestCentre: { number },
	tryPlace: (any, any) -> (boolean, string?)
): any
	local live = table.clone(exclusions)
	local result = { placed = 0, skipped = {} :: { [string]: number } }
	for index, chest in ipairs(chests) do
		if result.placed >= WorldCampRules.MAX_HOUSES then
			break
		end
		local near = false
		for _, s in ipairs(spawns) do
			if distance(chest.x, chest.z, s.x, s.z) < WorldCampRules.HOUSE_SPAWN_CLEARANCE then
				near = true
				break
			end
		end
		if near then
			count(result.skipped, "enemy near")
			continue
		end
		local lastReason = "no free site"
		for _, opt in ipairs(WorldCampRules.houseOptions(chest.x, chest.z, chestCentre, index % 4)) do
			local free, why = WorldCampRules.houseClear(opt, live, chest.id)
			if not free then
				lastReason = why :: string
				continue
			end
			local ok, reason = tryPlace(opt, chest)
			if ok then
				result.placed += 1
				-- a later house keeps away from this one (circle around the house, door side included)
				table.insert(live, { x = opt.ox, z = opt.oz, r = 34, kind = "house" })
				lastReason = ""
				break
			end
			lastReason = reason or "refused"
		end
		if lastReason ~= "" then
			count(result.skipped, lastReason)
		end
	end
	return result
end

-- Does a part of the world block a placement? info = { canCollide, transparency, size = {x,y,z}, marker }.
-- Markers are ignored; any collidable part blocks; a large visible non-collidable part (canopy) blocks.
function WorldCampRules.blocks(info: any): boolean
	if info.marker then
		return false
	end
	if info.canCollide then
		return true
	end
	if info.transparency >= WorldCampRules.INVISIBLE then
		return false
	end
	return math.max(info.size[1], info.size[2], info.size[3]) >= WorldCampRules.LARGE_VISIBLE
end

-- "water=2, slope=5" in a fixed order, "none" when empty.
function WorldCampRules.describe(reasons: { [string]: number }): string
	local keys = {}
	for key in pairs(reasons) do
		table.insert(keys, key)
	end
	table.sort(keys)
	local parts = {}
	for _, key in ipairs(keys) do
		table.insert(parts, `{key}={reasons[key]}`)
	end
	return if #parts == 0 then "none" else table.concat(parts, ", ")
end

function WorldCampRules.merge(into: { [string]: number }, from: { [string]: number })
	for key, n in pairs(from) do
		into[key] = (into[key] or 0) + n
	end
end

return WorldCampRules
