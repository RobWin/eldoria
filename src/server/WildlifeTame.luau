--!strict
--[[
	Eldoria - where the tame animals live (pure: no Instances, no services). Two kinds:

	  showcase: one of each species on a ring around the spawn (hub and sandbox), on any solid floor
	  farm:     small fixed groups near the village centres of the realm map data (NavRealmData), on natural ground

	A group is { x, z, radius, active, members = { species } , spots = { { x, y, z } }?, tries }. Positions are studs.
	`floor` = FloorProbe: { floorAt(x, z, nearY, headroom) -> y?, clear(x, y, z, radius) -> boolean,
	passable(from, to) -> boolean }. `ground` = { surfaceAt, open } as in WildlifeRules.
]]

export type Point = { x: number, z: number }
export type Spot = { x: number, y: number, z: number }

local WildlifeTame = {}

-- PLACEHOLDER numbers (studs). Two showcase animals stay SHOWCASE_GAP - 2 * SHOWCASE_WANDER = 10 apart, more than
-- half a horse plus half a cow (8).
WildlifeTame.SHOWCASE = {
	"Deer",
	"Hen",
	"Cow",
	"Rabbit",
	"Horse",
	"Rooster",
	"Wolf",
	"Goose",
	"Pig",
	"RoeDeer",
	"Sheep",
	"Goat",
}
WildlifeTame.SHOWCASE_RADII = { 50, 44, 56, 62, 68 }
WildlifeTame.SHOWCASE_GAP = 22
WildlifeTame.SHOWCASE_WANDER = 6
WildlifeTame.SHOWCASE_RISE = 8 -- height difference to the spawn floor; more is a roof or another storey
WildlifeTame.FARM_WANDER = 9
WildlifeTame.FARM_TOTAL = 24
WildlifeTame.FARM_SPAWN = 300 -- WildlifeRules.DESPAWN
WildlifeTame.FARM_REMOVE = 340 -- a little farther, so a group at the edge does not flicker
WildlifeTame.VILLAGE_PREFIX = "village_"
-- Every village gets one of these sets.
WildlifeTame.FARMS = {
	{ { "Sheep", "Sheep", "Sheep" }, { "Hen", "Hen", "Hen", "Rooster" } },
	{ { "Cow", "Cow" }, { "Goose", "Goose", "Goose" }, { "Pig", "Pig" } },
	{ { "Horse", "Horse" }, { "Goat", "Goat" }, { "Hen", "Hen", "Rooster" } },
}
local SHOWCASE_TURNS = { 0, 6, -6 } -- degrees off the slot's own angle
local SPOT_CLEAR = 4.5
local HEADROOM = 6
local TALL: { [string]: number } = { Deer = 9, Horse = 9 }
local LEVEL_RISE = 2.5
local FLOOR_STEP = 2.5
local FLOOR_RISE = 1.5
local GROUND_STEP = 2.5
local GROUP_TRIES = 12
local GROUP_RADIUS = 10
local GROUP_GAP = 30
local SMALL: { [string]: boolean } = { Hen = true, Rooster = true, Goose = true }

local function distance(a: any, b: any): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

function WildlifeTame.headroom(species: string): number
	return TALL[species] or HEADROOM
end

-- Room between two animals of a group.
function WildlifeTame.spacing(species: string): number
	return if SMALL[species] then 3 else 7
end

function WildlifeTame.free(at: Point, others: { any }, gap: number): boolean
	for _, other in others do
		if distance(at, other) < gap then
			return false
		end
	end
	return true
end

-- The floor goes on all around the spot: no crate, table, stall roof or ledge.
local function level(floor: any, x: number, y: number, z: number, headroom: number): boolean
	for _, side in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		local reach = WildlifeTame.SHOWCASE_WANDER
		local there = floor.floorAt(x + side[1] * reach, z + side[2] * reach, y, headroom)
		if not there or math.abs(there - y) > LEVEL_RISE then
			return false
		end
	end
	return true
end

-- Spot of showcase animal `index` around the spawn, or nil. `taken` = the spots of the others.
function WildlifeTame.showcaseSpot(index: number, spawn: Spot, taken: { Spot }, floor: any): Spot?
	local headroom = WildlifeTame.headroom(WildlifeTame.SHOWCASE[index])
	for _, radius in WildlifeTame.SHOWCASE_RADII do
		for _, turn in SHOWCASE_TURNS do
			local angle = (index - 1) / #WildlifeTame.SHOWCASE * 2 * math.pi + math.rad(turn)
			local x, z = spawn.x + math.cos(angle) * radius, spawn.z + math.sin(angle) * radius
			if WildlifeTame.free({ x = x, z = z }, taken, WildlifeTame.SHOWCASE_GAP) then
				local y = floor.floorAt(x, z, spawn.y, headroom)
				if
					y
					and math.abs(y - spawn.y) <= WildlifeTame.SHOWCASE_RISE
					and floor.clear(x, y, z, SPOT_CLEAR)
					and level(floor, x, y, z, headroom)
				then
					return { x = x, y = y, z = z }
				end
			end
		end
	end
	return nil
end

-- May a showcase animal walk in a straight line: solid floor without steps or walls all the way.
function WildlifeTame.floorWalkable(floor: any, from: Spot, to: Point, headroom: number): boolean
	local steps = math.max(1, math.ceil(distance(from, to) / FLOOR_STEP))
	local last = from
	for i = 1, steps do
		local t = i / steps
		local x, z = from.x + (to.x - from.x) * t, from.z + (to.z - from.z) * t
		local y = floor.floorAt(x, z, last.y, headroom)
		if not y or math.abs(y - last.y) > FLOOR_RISE then
			return false
		end
		local here = { x = x, y = y, z = z }
		if not floor.passable(last, here) then
			return false
		end
		last = here
	end
	return floor.clear(last.x, last.y, last.z, SPOT_CLEAR)
end

-- The farm groups of a map: data = an entry of NavRealmData.realms, or nil.
function WildlifeTame.farmGroups(data: any): { any }
	local groups = {}
	local village = 0
	for _, poi in if data then data.pois else {} do
		if string.sub(poi.id, 1, #WildlifeTame.VILLAGE_PREFIX) == WildlifeTame.VILLAGE_PREFIX then
			village += 1
			for _, members in WildlifeTame.FARMS[(village - 1) % #WildlifeTame.FARMS + 1] do
				table.insert(groups, {
					village = poi.id,
					x = poi.x,
					z = poi.z,
					radius = poi.radius,
					members = members,
					spots = nil,
					tries = 0,
					active = false,
				})
			end
		end
	end
	return groups
end

-- Fixed spots of a group near its village centre, or nil. standable = WildlifeRules.standable, `groups` = all groups.
function WildlifeTame.groupSpots(
	group: any,
	groups: { any },
	standable: (any, number, number) -> number?,
	ground: any,
	random: () -> number
): { Spot }?
	local taken = {}
	for _, other in groups do
		if other ~= group and other.spots then
			table.insert(taken, other.spots[1])
		end
	end
	for _ = 1, GROUP_TRIES do
		local angle = random() * 2 * math.pi
		local radius = group.radius * (0.15 + 0.65 * random())
		local centre = { x = group.x + math.cos(angle) * radius, z = group.z + math.sin(angle) * radius }
		if not WildlifeTame.free(centre, taken, GROUP_GAP) or not standable(ground, centre.x, centre.z) then
			continue
		end
		local spots: { Spot } = {}
		for _ = 1, #group.members * 5 do
			local x = centre.x + (random() * 2 - 1) * GROUP_RADIUS
			local z = centre.z + (random() * 2 - 1) * GROUP_RADIUS
			local gap = WildlifeTame.spacing(group.members[#spots + 1])
			local y = if WildlifeTame.free({ x = x, z = z }, spots, gap) then standable(ground, x, z) else nil
			if y then
				table.insert(spots, { x = x, y = y, z = z })
				if #spots == #group.members then
					return spots
				end
			end
		end
	end
	return nil
end

-- May a farm animal walk in a straight line: natural ground under open sky all the way (no walls, no houses).
function WildlifeTame.groundWalkable(
	standable: (any, number, number) -> number?,
	ground: any,
	from: Point,
	to: Point
): boolean
	local steps = math.max(1, math.ceil(distance(from, to) / GROUND_STEP))
	for i = 1, steps do
		local t = i / steps
		if not standable(ground, from.x + (to.x - from.x) * t, from.z + (to.z - from.z) * t) then
			return false
		end
	end
	return true
end

local function nearest(at: Point, players: { Point }): number
	local best = math.huge
	for _, player in players do
		best = math.min(best, distance(at, player))
	end
	return best
end

-- Is a player close enough to look for the spots of a group that has none yet.
function WildlifeTame.wanted(group: any, players: { Point }): boolean
	return nearest(group, players) <= WildlifeTame.FARM_SPAWN + group.radius
end

-- Sets group.active: groups with spots near a player, active ones first, then by distance, FARM_TOTAL animals at most.
function WildlifeTame.updateActive(groups: { any }, players: { Point })
	local order = {}
	for index, group in groups do
		local d = if group.spots then nearest(group.spots[1], players) else math.huge
		local limit = if group.active then WildlifeTame.FARM_REMOVE else WildlifeTame.FARM_SPAWN
		if d <= limit then
			table.insert(order, { group = group, kept = group.active, d = d, index = index })
		end
		group.active = false
	end
	table.sort(order, function(a, b)
		if a.kept ~= b.kept then
			return a.kept
		end
		return if a.d ~= b.d then a.d < b.d else a.index < b.index
	end)
	local total = 0
	for _, item in order do
		if total + #item.group.members <= WildlifeTame.FARM_TOTAL then
			total += #item.group.members
			item.group.active = true
		end
	end
end

return WildlifeTame
