--[[
	Eldoria - the elven tree city "Goldlaubkron" of the combined place "Vier Reiche" (Studio tool, NOT shipped, not mapped
	in any project file). It replaces the small settlement of vr_strongholds at the same spot by 37 connected trees.

	  local C = require(game.ServerStorage._VR_Tools.ElfCity)
	  C.plan()      trees, levels, bridges, houses, stairs, paths, camps, chests, triangles; pure data, touches nothing
	  C.preview()   plan plus the checks against the real place (terrain, roads, places, starts, exits); writes nothing
	  C.build()     needs ServerStorage.VR_KitLib (vr_kitplace.prepare); the output of vr_strongholds is optional
	  C.clear()     removes the city and puts everything that was moved away back

	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only. Deterministic, no random numbers. The city
	is assembled detached; every check runs before the first change of the place.

	OUTPUT  workspace.VierReiche_Elfenstadt, one Model per tree, bridge, path and the gate (atomic streaming).
	MOVED   to ServerStorage.VierReiche_Elfenstadt_Ablage, never destroyed: the old Goldlaubkron (parts, kit visuals and
	its attribute Site_Goldlaubkron), every plant higher than LOW_PLANT inside the city, lower plants only where a trunk,
	a stair, a path or the gate stands. clear() puts them back below the same parents.

	RE-RUNS  vr_strongholds.build("elves") while the city stands: the stored site is gone and the camps of the city block
	every spot near it, so Goldlaubkron is reported as skipped. vr_kitplace skips a settlement without parts. After
	C.clear() the old settlement is back; run KitPlace.clear("elves") and build("elves") once if the kit was rebuilt.
	PLACE LIST  NavRealmData is only read, like in vr_strongholds, which has no entry for its elf settlements either.

	LEVELS  30 / 76 / 122 studs above the ground. A bridge joins two decks of the same level; its walkway has the slight
	sag of the kit span (2.5 studs in the middle). One span = 2 x env-elfkit-bridge-half = 60 studs. The ring radii and
	deck sizes below follow from that length. Height changes only by the spiral ramps around the trunks.
	Angles are degrees from +x to +z, as in vr_strongholds. All sizes are placeholders until playtests.
	MARKERS  same contract as vr_strongholds. The additional attribute LootTier (1 to 3) is not read by the game yet; the
	better loot of the upper levels is today only the higher number of chests.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local LIB, OUT, STASH = "VR_KitLib", "VierReiche_Elfenstadt", "VierReiche_Elfenstadt_Ablage"
local OLD, OLD_ROOT, OLD_VISUALS = "Goldlaubkron", "VierReiche_Baumhaeuser", "VierReiche_KitVisuals"
local CENTRE = { x = -5920, y = 6, z = -1960 }
local GATE = 135 -- south-west, like the gate of the old settlement
local LEVELS = { 30, 76, 122 }
local SPAN = 60
local CITY_RADIUS, GATE_RADIUS, ROAD_RADIUS = 500, 430, 135
local LOW_PLANT = 12
local FIRST, SWEEP, HOLE = 35, 290, 200 -- stair: start, length and begin of the opening in the deck above, degrees
local TRIANGLE_BUDGET = 3000000

-- Roads of vr_landscape within 850 studs of the centre, "width:x,z,x,z,...". Farther roads cannot touch the city.
local ROADS = {
	"28:-6693,-1731,-6625,-1625",
	"28:-6625,-1625,-6000,-375",
	"20:-7125,-1500,-6926,-1500,-6886,-1507,-6833,-1524,-6782,-1546,-6625,-1625",
	"14:-5139,-2108,-5051,-2119,-4988,-2124,-4795,-2125,-4756,-2133,-4710,-2149,-4652,-2174,-4594,-2203,-4539,-2235,-4499,-2261,-4454,-2296,-4375,-2375",
}
local START_CLEARANCE, EXIT_CLEARANCE, CAMP_CLEARANCE, LOOT_CLEARANCE = 230, 60, 110, 20

-- Triangles per mesh of the kit modules used here, from assets/specs (the test compares them).
-- stylua: ignore
local TRIANGLES = {
	["bridge-half"] = "deck=1788,rails=2424,bowers=1718,foliage=2880,glow=112",
	["bridge-portal"] = "portal=2500,foliage=1728,glow=112",
	["canopy-gold-a"] = "leaves_low=2980,leaves_up=2980",
	["canopy-silver-a"] = "leaves_low=2980,leaves_up=2980",
	["canopy-silver-b"] = "leaves_low=2980,leaves_up=2980",
	["house-gable"] = "walls=576,windows=2880,lattice=1368,frame=2472,roof=1072,roof_trim=2606,glow=173",
	["house-spire"] = "walls=472,windows=2240,lattice=1368,frame=2472,roof=1496,roof_trim=2020,gablets=1504,glow=173",
	["lantern-hanging"] = "chain=326,glow=56",
	["lantern-post"] = "post=1038,glow=56",
	["mound-l"] = "mound=1236",
	["mound-s"] = "mound=1236",
	["platform-l"] = "deck=1482",
	["platform-s"] = "deck=1482",
	["railing-l"] = "railing=1216",
	["root-door-l"] = "arch=2948,glow=112",
	["root-door-s"] = "arch=2948,glow=112",
	["slimtree"] = "shaft_lower=1344,shaft_upper=1944,limbs_1=1212,limbs_2=1212,limbs_3=1212",
	["slimtree-foot"] = "roots=2460",
	["stair-end-l"] = "treads=572,rail=904",
	["stair-end-s"] = "treads=572,rail=904",
	["stair-l"] = "treads=844,rail=1008",
	["stair-s"] = "treads=844,rail=1112",
	["trunk-l"] = "foot=2200,room=2048,room_lamp=48,roots_1=1800,roots_2=1200,roots_3=588,roots_4=1470,shaft_lower=2852,shaft_upper=2628,climbers=1288,limb_1=852,limb_2=852,limb_3=852,limb_4=852,limb_5=852,limb_6=852,limb_7=852,limb_8=852,limb_9=852,limb_10=852,limb_11=852,limb_12=852",
	["trunk-s"] = "foot=2200,room=2048,room_lamp=48,roots_1=1800,roots_2=1200,roots_3=588,roots_4=1470,shaft_lower=2852,shaft_upper=2628,climbers=1288,limb_1=852,limb_2=852,limb_3=852,limb_4=852,limb_5=852,limb_6=852,limb_7=852,limb_8=852,limb_9=852,limb_10=852,limb_11=852,limb_12=852",
}

-- Snap points of the canopies, "x,y,z,scale,use" in Blender axes: a copy of CANOPIES in vr_kitplace.luau.
-- stylua: ignore
local CANOPIES = {
	["trunk-l"] = {
		"-32.33,-41.33,109.48,1.25,s",
		"-13.08,-40.47,97.74,1.03,s",
		"-48.08,-27.48,104.91,0.92,s",
		"-44.53,33.55,115.7,1.25,s",
		"-46,8.65,106.23,1.04,s",
		"-39,47.1,112.26,0.97,s",
		"28.98,50.68,113.5,1.19,g",
		"15.51,47.68,99.76,0.86,g",
		"49.08,42.21,109.01,1.03,g",
		"50.8,-25.09,119.8,1.25,s",
		"50.53,-6.04,109.32,1.07,s",
		"41.91,-40.8,116.07,0.92,s",
		"-6.76,-47.3,146.3,1.25,g",
		"12.91,-36.57,132.2,1.02,g",
		"-25.19,-43.07,141,1.11,g",
		"-43.81,-6.01,156.41,1.31,s",
		"-32.4,-25.88,139.34,0.95,s",
		"-46.24,7.55,148.76,1.18,s",
		"-10.26,45.63,150.33,1.31,s",
		"-28.84,29.44,137.29,1.12,s",
		"3.9,55.43,145.45,1.03,s",
		"42.46,19.82,160.44,1.31,s",
		"27.54,28.24,141.57,1.17,s",
		"47.27,0.31,150.73,0.97,s",
		"27.23,-38.74,156.34,1.31,s",
		"35.32,-23.8,138.92,1,s",
		"10.86,-51.93,148.28,1.05,s",
		"-20.56,-11.86,174.43,1.38,s",
		"-18.71,-5.63,143.08,1.16,s",
		"-14.76,-22.28,154.15,1.2,s",
		"-1.79,23.57,172.45,1.25,g",
		"-6.19,19.13,142.47,1.07,g",
		"9.81,24.11,153.57,1.09,g",
		"23.27,-11.37,173.44,1.38,s",
		"23.63,1.51,142.67,1.2,s",
		"23.33,-18.09,154.32,1.01,s",
		"-12.5,-21.65,164,1.25,s",
		"-13.75,23.82,168.1,1.25,s",
		"26.25,0,164,1.25,s",
		"-0,-5,207.05,1.25,s",
		"-10.53,8.84,198.85,1.25,s",
		"14.1,5.13,196.8,1.25,s",
		"3.04,17.23,190.65,1.25,s",
		"-20,-0,188.6,1.25,s",
		"21.51,30.72,147.6,1.25,s",
		"-36.93,6.51,149.65,1.25,s",
		"5.86,-33.24,151.7,1.25,s",
	},
	["trunk-s"] = {
		"-32.33,-34.62,97.88,1,s",
		"-12.57,-40.42,87.56,0.76,s",
		"-44.11,-27.81,93.58,0.72,s",
		"-40.32,30.15,103.24,1,s",
		"-43.95,6.66,94.71,0.89,s",
		"-36.5,42.42,100.27,0.86,s",
		"24.44,46.58,101.52,0.95,g",
		"8.53,42.55,88.72,0.7,g",
		"40.69,37.79,95.87,0.69,g",
		"46.65,-20.77,106.84,1,s",
		"40.64,-2.7,96.34,0.79,s",
		"36.08,-38.13,103.84,0.82,s",
		"-5.3,-42.46,130.32,1,g",
		"14.43,-36.18,117.36,0.72,g",
		"-20.95,-43.61,126.28,0.74,g",
		"-37.2,-13.94,139.4,1.05,s",
		"-26.69,-21.17,123.67,0.88,s",
		"-44.19,3.65,131.82,0.94,s",
		"-13.44,40.43,133.96,1.05,s",
		"-22.85,27.24,120.14,0.94,s",
		"0.52,51.96,129.11,0.94,s",
		"42.7,10.35,143.04,1.05,s",
		"29.4,23.55,125.42,0.94,s",
		"48.38,-1.67,134.97,0.76,s",
		"23.22,-35.93,139.44,1.05,s",
		"33.85,-23.4,122.67,0.91,s",
		"12.22,-42.88,129.79,0.8,s",
		"-12.65,-17,155.84,1.1,s",
		"-17.2,-4.17,126.3,0.82,s",
		"-10.91,-20.83,137.15,0.82,s",
		"2.93,21.42,154,1,g",
		"-6.37,16.9,125.83,0.83,g",
		"9.53,20.75,135.9,0.83,g",
		"21.39,-10.32,154.92,1.1,s",
		"20.64,-0.36,126.16,0.81,s",
		"20.86,-15.43,136.04,0.89,s",
		"-10,-17.32,144,1,s",
		"-11,19.05,147.6,1,s",
		"21,0,144,1,s",
		"-0,-4,181.8,1,s",
		"-8.43,7.07,174.6,1,s",
		"11.28,4.1,172.8,1,s",
		"2.43,13.79,167.4,1,s",
		"-16,-0,165.6,1,s",
		"17.21,24.57,129.6,1,s",
		"-29.54,5.21,131.4,1,s",
		"4.69,-26.59,133.2,1,s",
	},
	["slimtree"] = {
		"-6.13,-23.46,56.08,0.8,s",
		"1.72,-22.39,47.09,0.59,s",
		"-17.38,-1.83,79.6,0.85,s",
		"-11.05,-8.3,64.29,0.71,s",
		"-13.28,23.73,58.24,0.8,g",
		"-20.38,14.27,51.11,0.6,g",
		"10.09,21.31,82.44,0.85,s",
		"1.88,17.88,66.07,0.66,s",
		"27.96,4.36,59.92,0.8,s",
		"19.92,15.31,48.61,0.6,s",
		"15.53,-10.96,86.96,0.85,s",
		"17.73,-4.09,65.81,0.72,s",
		"0,0,92,0.95,s",
	},
}

-- ---------------------------------------------------------------------------------------------- helpers

local lastYield = 0
local function breathe()
	if os.clock() - lastYield > 0.03 then
		task.wait()
		lastYield = os.clock()
	end
end

local function fail(message)
	return { ok = false, error = message }
end

local function guardRun()
	if game:GetService("RunService"):IsRunning() then
		return "run this in Edit mode, not during a playtest"
	end
	return nil
end

local function style(material, r, g, b, extra)
	local out = { material = Enum.Material[material], color = Color3.fromRGB(r, g, b) }
	for key, value in extra or {} do
		out[key] = value
	end
	return out
end

local GLOW = { ghost = true, noShadow = true }
local S = {
	hidden = style("Wood", 170, 150, 116, { transparency = 1, noShadow = true }), -- collision below a kit mesh
	bark = style("Wood", 178, 184, 188),
	root = style("Wood", 158, 164, 168, { ghost = true }),
	plank = style("WoodPlanks", 170, 150, 116),
	step = style("Wood", 186, 172, 142),
	pale = style("WoodPlanks", 206, 200, 182),
	rail = style("Wood", 214, 214, 208, { ghost = true, noShadow = true }),
	furniture = style("Wood", 150, 122, 88),
	cloth = style("Fabric", 88, 122, 104),
	stone = style("Limestone", 170, 176, 174),
	path = style("Limestone", 186, 184, 170, { ghost = true, noShadow = true }),
	silver = style("Neon", 206, 226, 240, GLOW),
	amber = style("Neon", 255, 206, 112, GLOW),
}
local WARM = Color3.fromRGB(255, 222, 160)

local function polar(angle, radius)
	local a = math.rad(angle)
	return math.cos(a) * radius, math.sin(a) * radius
end

-- Smallest difference of two angles, 0 to 180.
local function apart(a, b)
	return math.abs((a - b + 180) % 360 - 180)
end

local function segmentDistance(ax, az, bx, bz, x, z)
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / len2, 0, 1) else 0
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

-- Rectangle seen from a trunk: across the ray `angle` half a width, along it from r0 to r1.
local function rect(angle, half, r0, r1)
	local cx, cz = polar(angle, (r0 + r1) / 2)
	local ux, uz = polar(angle, 1)
	return { x = cx, z = cz, ux = ux, uz = uz, along = (r1 - r0) / 2, across = half }
end

local function overlap(a, b)
	local dx, dz = b.x - a.x, b.z - a.z
	for _, axis in { { a.ux, a.uz }, { -a.uz, a.ux }, { b.ux, b.uz }, { -b.uz, b.ux } } do
		local reach = 0
		for _, box in { a, b } do
			reach += box.along * math.abs(box.ux * axis[1] + box.uz * axis[2])
			reach += box.across * math.abs(-box.uz * axis[1] + box.ux * axis[2])
		end
		if math.abs(dx * axis[1] + dz * axis[2]) >= reach then
			return false
		end
	end
	return true
end

-- ---------------------------------------------------------------------------------------------- plan

-- Houses are the kit house times WIDE (across and deep) and TALL: the room of the plain kit is too small for the camera.
-- Unscaled, in its own frame: walls 14 x 12, the frame of the kit a little wider, the roof 24.4 x 24.2 from 10.9 studs up.
local WIDE, TALL = 1.5, 1.2
local BASE_HALF, BASE_IN, BASE_OUT = 9.4 * WIDE, 8.4 * WIDE, 7.3 * WIDE
local ROOF_HALF, ROOF_DEEP = 12.2 * WIDE, 12.1 * WIDE
local WALL_HALF, WALL_BACK, DOOR_HALF = 7 * WIDE, 6.4 * WIDE, 4.2 * WIDE
local EAVES = 10.93 -- unscaled height at which the roof parts of the kit begin
local ROOF_TOP = 44.3 -- the highest tip stays below the floor of the deck above (46 studs up, 1.5 thick)
local LANE = 5 -- half width that is kept free in front of a bridge

-- Radii that make every bridge a whole number of spans. The decks overlap a bridge by one stud at both ends.
local function solveRings()
	local eighth, sixteenth = math.sin(math.rad(22.5)), math.sin(math.rad(11.25))
	local inner = { outer = 48 }
	inner.radius = (2 * inner.outer - 2 + SPAN) / (2 * eighth)
	local great = { outer = inner.radius - inner.outer + 2 - SPAN, radius = 0 }
	-- Middle ring: neighbours one span apart and one span from the inner ring.
	local low, high = 30, 44
	local function middleAt(outer)
		local radius = (2 * outer - 2 + SPAN) / (2 * sixteenth)
		local gap2 = radius ^ 2 + inner.radius ^ 2 - 2 * radius * inner.radius * math.cos(math.rad(11.25))
		return radius, math.sqrt(gap2) - (inner.outer + outer - 2 + SPAN)
	end
	for _ = 1, 60 do
		local mid = (low + high) / 2
		local _, off = middleAt(mid)
		if off < 0 then
			low = mid
		else
			high = mid
		end
	end
	local middle = { outer = low, radius = middleAt(low) }
	-- Outer ring: one span outwards, two spans to the neighbour.
	local base = middle.radius + middle.outer - 2 + SPAN
	local outer = { outer = (2 * sixteenth * base + 2 - 2 * SPAN) / (2 - 2 * sixteenth) }
	outer.radius = base + outer.outer
	return great, inner, middle, outer
end

local function newTree(id, kind, angle, ring, base)
	local x, z = polar(angle, ring.radius)
	local k = ring.outer / base.outer
	return {
		id = id,
		kind = kind,
		angle = angle,
		x = x, -- relative to the centre; made absolute at the end
		z = z,
		k = k,
		R = base.R * k,
		inner = base.inner * k,
		outer = ring.outer,
		house = base.house,
		yaw = angle,
		grow = base.grow or 0,
		decks = {},
		stairs = {}, -- { from = level (0 = ground), to = level, kit = boolean }
	}
end

local function addDeck(tree, level, want, guards, extraChests)
	tree.decks[level] = {
		id = tree.id .. "_E" .. level,
		level = level,
		y = LEVELS[level],
		want = want,
		guards = guards,
		extra = extraChests,
		bridges = {}, -- directions
		houses = {}, -- angles
		spots = {}, -- free places on the deck
	}
end

local function stairAt(tree, level, side)
	for _, stair in tree.stairs do
		if stair[side] == level then
			return stair
		end
	end
	return nil
end

-- Up to `want` of the angles, as far from each other as possible and at least `gap` apart.
local function spread(angles, want, gap)
	local best, bestScore = {}, -1
	for _, start in angles do
		local chosen, closest = { start }, 360
		while #chosen < want do
			local pick, far = nil, gap
			for _, angle in angles do
				local near = 360
				for _, other in chosen do
					near = math.min(near, apart(angle, other))
				end
				if near >= far + (if pick then 0.001 else 0) then
					pick, far = angle, near
				end
			end
			if pick == nil then
				break
			end
			table.insert(chosen, pick)
			closest = math.min(closest, far)
		end
		local score = #chosen * 1000 + closest
		if score > bestScore + 0.001 then
			best, bestScore = chosen, score
		end
	end
	return if want > 0 then best else {}
end

local function houseRects(tree, angle)
	local h = tree.house
	return rect(angle, BASE_HALF, h - BASE_IN, h + BASE_OUT),
		rect(angle, ROOF_HALF, h - ROOF_DEEP, h + ROOF_DEEP),
		rect(angle, DOOR_HALF, h - BASE_IN - 8, h - BASE_IN)
end

-- Angles where a house fits: free of bridges, its door not in front of the trunk, the stair opening or a low stair.
local function houseAngles(tree, deck, yaw)
	local down, up = stairAt(tree, deck.level, "to"), stairAt(tree, deck.level, "from")
	local out = {}
	for angle = 0, 356, 4 do
		local base, roof, door = houseRects(tree, angle)
		local free = tree.house - BASE_IN - 8 > tree.R
		for _, bridge in deck.bridges do
			free = free
				and not overlap(base, rect(bridge, LANE, (tree.R + tree.inner) / 2, tree.outer + SPAN))
				and not overlap(roof, rect(bridge, 6.6, tree.outer - 1, tree.outer + SPAN))
		end
		local function zone(from, to)
			local a = from
			while a <= to do
				local block = rect(yaw + a, 2.5, tree.R, tree.inner + 1)
				free = free and not overlap(base, block) and not overlap(door, block)
				a += 5
			end
		end
		if free and down then
			zone(HOLE, FIRST + SWEEP)
		end
		if free and up then
			zone(FIRST, FIRST + SWEEP * 12 / (LEVELS[up.to] - deck.y))
		end
		if free then
			table.insert(out, angle)
		end
	end
	return out
end

local function roofGap(tree)
	return 2 * math.deg(math.atan(ROOF_HALF / (tree.house - ROOF_DEEP))) + 0.5
end

-- Where a walker enters the ground stair, and the point before it outside of the stair.
local function stairFoot(tree, yaw)
	local ax, az = polar(yaw + 12, tree.inner + 8)
	local bx, bz = polar(yaw + 26, (tree.R + tree.inner) / 2)
	return tree.x + ax, tree.z + az, tree.x + bx, tree.z + bz
end

-- Start of the side path to a tree: on the ring road, or for the middle ring on a spoke between two inner trees.
local function pathStart(tree, x, z)
	if tree.kind == "middle" then
		local spoke = math.round(tree.angle / 45) * 45
		local sx, sz = polar(spoke, 262)
		return sx, sz, spoke
	end
	local sx, sz = polar(math.deg(math.atan2(z, x)), ROAD_RADIUS)
	return sx, sz, nil
end

local function pathFits(tree, yaw)
	local x, z = stairFoot(tree, yaw)
	local sx, sz = pathStart(tree, x, z)
	return segmentDistance(sx, sz, x, z, tree.x, tree.z) >= tree.inner + 6
end

-- Turns the stairs so that most houses fit, then places houses, guards and additional chests.
local function furnish(tree)
	local bestScore, bestYaw = -1, tree.yaw
	for turn = 0, if #tree.stairs == 0 or tree.kind == "great" then 0 else 35 do
		local yaw = tree.yaw + turn * 10
		if stairAt(tree, 0, "from") == nil or tree.kind == "great" or pathFits(tree, yaw) then
			local score = 0
			for _, deck in tree.decks do
				score += #spread(houseAngles(tree, deck, yaw), deck.want, roofGap(tree))
			end
			if score > bestScore then
				bestScore, bestYaw = score, yaw
			end
		end
	end
	assert(bestScore >= 0, tree.id .. ": no direction for the stair")
	tree.yaw = bestYaw % 360
	for _, deck in tree.decks do
		deck.houses = spread(houseAngles(tree, deck, tree.yaw), deck.want, roofGap(tree))
		table.sort(deck.houses)
		local radius = if tree.kind == "outer"
			then (tree.R + tree.outer) / 2
			else (tree.inner + tree.outer) / 2
		local free = {}
		for angle = 0, 355, 5 do
			local spot = rect(angle, 3.6, radius - 3.6, radius + 3.6)
			local ok = true
			for _, house in deck.houses do
				local base, _, door = houseRects(tree, house)
				ok = ok and not overlap(spot, base) and not overlap(spot, door)
			end
			for _, bridge in deck.bridges do
				ok = ok and not overlap(spot, rect(bridge, LANE, tree.R, tree.outer + SPAN))
			end
			if ok then
				table.insert(free, angle)
			end
		end
		deck.spotRadius = radius
		deck.spots = spread(free, deck.guards + deck.extra, 6)
	end
end

-- The bridge between two placed trees; both decks of the level get its direction.
local function joinTrees(a, b, level, look)
	local dx, dz = b.x - a.x, b.z - a.z
	local distance = math.sqrt(dx * dx + dz * dz)
	local direction = math.deg(math.atan2(dz, dx))
	local length = distance - a.outer - b.outer + 2
	local spans = math.round(length / SPAN)
	assert(spans >= 1 and math.abs(length - spans * SPAN) < 0.01, a.id .. ": bridge of " .. length)
	local ox, oz = polar(direction, a.outer - 1)
	table.insert(a.decks[level].bridges, direction)
	table.insert(b.decks[level].bridges, direction + 180)
	return {
		id = string.format("Bruecke_%s_%s_E%d", string.sub(a.id, 12), string.sub(b.id, 12), level),
		a = a.id,
		b = b.id,
		level = level,
		y = LEVELS[level],
		spans = spans,
		length = length,
		direction = direction,
		x = a.x + ox,
		z = a.z + oz,
		look = look,
	}
end

-- Unscaled sizes of the kinds of trees.
local KIT_L = { outer = 54, inner = 33, R = 20, house = 86, grow = 84 }
local KIT_S = { outer = 48, inner = 29, R = 16, house = 47.5 }
local KIT_M = { outer = 48, inner = 29, R = 16, house = 35.2 }
local KIT_SLIM = { outer = 23, inner = 9, R = 9, house = 0 }

local function makePlan()
	local great, inner, middle, outer = solveRings()
	local trees, bridges = {}, {}
	local function add(tree)
		table.insert(trees, tree)
		return tree
	end
	local centre = add(newTree("Elfenstadt_Mitte", "great", 0, great, KIT_L))
	centre.yaw = GATE
	addDeck(centre, 1, 3, 3, 1)
	addDeck(centre, 2, 3, 5, 1)
	addDeck(centre, 3, 2, 5, 3)
	for level = 1, 3 do
		table.insert(centre.stairs, { from = level - 1, to = level, kit = true })
	end
	local rings = { {}, {}, {} }
	for index = 0, 7 do
		local tree = add(newTree("Elfenstadt_I" .. index + 1, "inner", 22.5 + 45 * index, inner, KIT_S))
		addDeck(tree, 1, 2, 2, 0)
		addDeck(tree, 2, 2, 3, 1)
		if index % 2 == 0 then
			tree.grow = 86
			addDeck(tree, 3, 1, 4, 2)
			table.insert(tree.stairs, { from = 0, to = 1, kit = true })
		else
			tree.grow = 38
			table.insert(tree.stairs, { from = 1, to = 2, kit = false })
		end
		rings[1][index] = tree
	end
	local ground = { [0] = true, [3] = true, [8] = true, [12] = true }
	for index = 0, 15 do
		local angle = 11.25 + 22.5 * index
		if apart(angle, GATE) > 12 then -- two trees of each ring are left out for the avenue
			local tree = add(newTree("Elfenstadt_M" .. index + 1, "middle", angle, middle, KIT_M))
			addDeck(tree, 1, 2, 2, 0)
			if ground[index] then
				table.insert(tree.stairs, { from = 0, to = 1, kit = false })
			end
			rings[2][index] = tree
			local slim = add(newTree("Elfenstadt_A" .. index + 1, "outer", angle, outer, KIT_SLIM))
			addDeck(slim, 1, 0, if index % 2 == 0 then 1 else 0, if index % 2 == 0 then 1 else 0)
			rings[3][index] = slim
		end
	end

	local function connect(a, b, level, look)
		if a and b then
			table.insert(bridges, joinTrees(a, b, level, look))
		end
	end
	for index = 0, 7 do
		local tree, after = rings[1][index], rings[1][(index + 1) % 8]
		connect(centre, tree, 1, "full")
		connect(centre, tree, 2, "rails")
		if tree.decks[3] then
			connect(centre, tree, 3, "rails")
		end
		connect(tree, after, 1, "deck")
		connect(tree, after, 2, "deck")
		connect(tree, rings[2][index * 2], 1, "deck")
		connect(tree, rings[2][index * 2 + 1], 1, "deck")
	end
	for index = 0, 15 do
		local after = (index + 1) % 16
		connect(rings[2][index], rings[2][after], 1, "deck")
		connect(rings[2][index], rings[3][index], 1, "deck")
		if index % 2 == 1 then
			connect(rings[3][index], rings[3][after], 1, "deck")
		end
	end
	for _, tree in trees do
		furnish(tree)
	end

	-- Ground: the avenue from the gate to the root door, the ring road, and a side path to every ground stair.
	local paths = {}
	local function path(name, points)
		table.insert(paths, { id = "Weg_" .. name, points = points })
	end
	local gx, gz = polar(GATE, GATE_RADIUS + 20)
	local dx, dz = polar(GATE, centre.inner + 6)
	path("Allee", { { gx, gz }, { dx, dz } })
	local circle = {}
	for index = 0, 24 do
		local x, z = polar(index * 15, ROAD_RADIUS)
		table.insert(circle, { x, z })
	end
	path("Ring", circle)
	for _, tree in trees do
		if tree.kind ~= "great" and stairAt(tree, 0, "from") then
			local ax, az, bx, bz = stairFoot(tree, tree.yaw)
			local sx, sz, spoke = pathStart(tree, ax, az)
			local points = { { sx, sz }, { ax, az }, { bx, bz } }
			if spoke then
				local px, pz = polar(spoke, ROAD_RADIUS)
				table.insert(points, 1, { px, pz })
			end
			path(string.sub(tree.id, 12), points)
		end
	end
	local ax, az, bx, bz = stairFoot(centre, centre.yaw)
	path("Mitte", { { dx, dz }, { ax, az }, { bx, bz } })

	-- Absolute positions.
	for _, list in { trees, bridges } do
		for _, entry in list do
			entry.x += CENTRE.x
			entry.z += CENTRE.z
		end
	end
	for _, entry in paths do
		for _, point in entry.points do
			point[1] += CENTRE.x
			point[2] += CENTRE.z
		end
	end
	local x, z = polar(GATE, GATE_RADIUS)
	return {
		centre = CENTRE,
		radius = CITY_RADIUS,
		levels = LEVELS,
		trees = trees,
		bridges = bridges,
		paths = paths,
		gate = { x = CENTRE.x + x, z = CENTRE.z + z, angle = GATE },
	}
end

-- ---------------------------------------------------------------------------------------------- output

local triangleCache = {}
local function trianglesOf(id)
	if triangleCache[id] == nil then
		local list = {}
		for name, count in
			string.gmatch(TRIANGLES[id] or error("no triangle count for " .. id, 0), "([%w_]+)=(%d+)")
		do
			list[name] = tonumber(count)
		end
		triangleCache[id] = list
	end
	return triangleCache[id]
end

-- root = nil: a dry run that only counts and records. Both runs use the same code.
local function newSink(root)
	local lib = root and ServerStorage:FindFirstChild(LIB)
	local sink = {
		parts = 0,
		meshes = 0,
		lights = 0,
		triangles = 0,
		byGroup = {}, -- triangles
		solids = {}, -- dry run: { cf, size, shape, owner, what }
		camps = {},
		chests = {},
		houses = {},
		struts = {}, -- { owner, level, a, b }: they have no collision, the test checks what they cross
		folder = nil,
		owner = "",
	}
	function sink.group(name)
		sink.owner = name
		if root then
			local model = Instance.new("Model")
			model.Name = name
			model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			model.Parent = root
			sink.folder = model
		end
	end
	local function count(what, amount)
		sink.triangles += amount
		sink.byGroup[what] = (sink.byGroup[what] or 0) + amount
	end
	-- shape: nil | "Cylinder" (axis = X) | "Ball"
	function sink.add(shape, size, frame, look, what)
		breathe()
		sink.parts += 1
		if look.transparency ~= 1 then
			count("own parts", if shape == "Ball" then 200 elseif shape == "Cylinder" then 96 else 12)
		end
		if root == nil then
			if not look.ghost then
				table.insert(
					sink.solids,
					{ cf = frame, size = size, shape = shape, owner = sink.owner, what = what or "" }
				)
			end
			return nil
		end
		local part = Instance.new("Part")
		if what then
			part.Name = what
		end
		if shape then
			part.Shape = Enum.PartType[shape]
		end
		part.Anchored = true
		part.CanTouch = false
		part.Size = size
		part.CFrame = frame
		part.Material = look.material
		part.Color = look.color
		if look.ghost then
			part.CanCollide = false
			part.CanQuery = false
		end
		if look.noShadow then
			part.CastShadow = false
		end
		part.Transparency = look.transparency or 0
		part.Parent = sink.folder
		return part
	end
	-- One kit module. keep(name) -> false leaves a mesh out. warp(name) -> scale, height offset replaces the scale.
	function sink.put(id, frame, scale, keep, warp)
		breathe()
		for name, amount in trianglesOf(id) do
			if keep == nil or keep(name) then
				count(string.match(id, "^%a+"), amount)
				sink.meshes += 1
			end
		end
		if root == nil then
			return
		end
		local model = lib and lib:FindFirstChild("env-elfkit-" .. id)
		if model == nil then
			error(
				"module env-elfkit-" .. id .. " is not in ServerStorage." .. LIB .. ": run KitPlace.prepare()",
				0
			)
		end
		for _, source in model:GetChildren() do
			local name = string.match(source.Name, "__([%w_]+)$") or source.Name
			if keep == nil or keep(name) then
				local by, lift = scale or Vector3.one, 0
				if warp then
					by, lift = warp(name)
				end
				local part = source:Clone()
				local cf = source.CFrame
				local turn = cf - cf.Position
				local size = turn:VectorToObjectSpace(by)
				part.Size = source.Size * Vector3.new(math.abs(size.X), math.abs(size.Y), math.abs(size.Z))
				part.CFrame = frame * CFrame.new(cf.Position * by + Vector3.new(0, lift, 0)) * turn
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				if
					string.find(name, "leaves")
					or string.find(name, "foliage")
					or string.find(name, "strands")
				then
					part.CastShadow = false
				end
				part.Parent = sink.folder
			end
		end
	end
	function sink.light(at, range, brightness)
		sink.lights += 1
		local bulb = sink.add("Ball", Vector3.one * 1.2, CFrame.new(at), S.amber)
		if bulb then
			local light = Instance.new("PointLight")
			light.Range = range
			light.Brightness = brightness
			light.Color = WARM
			light.Shadows = false
			light.Parent = bulb
		end
	end
	local function marker(tag, name, at, parent, attributes)
		if root == nil then
			return nil
		end
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(2, 1, 2)
		part.CFrame = CFrame.new(at + Vector3.yAxis)
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CastShadow = false
		part.Transparency = 1
		for key, value in attributes do
			part:SetAttribute(key, value)
		end
		part.Parent = parent
		if tag then
			game:GetService("CollectionService"):AddTag(part, tag)
		end
		return part
	end
	-- Positions are floor level; the marker parts float one stud above, as in vr_strongholds.
	function sink.camp(site, points, attributes)
		assert(#points >= 1 and #points <= 5, "a camp has 1 to 5 SpawnPoints")
		local middle = Vector3.zero
		for _, point in points do
			middle += point / #points
		end
		attributes.GuardSite = site
		attributes.GuardKind = "bandit"
		table.insert(sink.camps, { site = site, points = points, boss = attributes.Boss == true })
		local camp = marker("EnemyCamp", "EnemyCamp_" .. site, middle, sink.folder, attributes)
		for _, point in points do
			marker(nil, "SpawnPoint", point, camp, {})
		end
	end
	function sink.chest(site, at, covered, tier)
		table.insert(sink.chests, { site = site, at = at, tier = tier })
		marker("LootContainer", "LootContainer_" .. site, at, sink.folder, {
			GuardSite = site,
			Authored = if covered then true else nil,
			LootTier = tier,
		})
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- building

local function buildHouse(sink, tree, deck, frame, kind, full)
	local function piece(x, y, out, sx, sy, sz, look, what)
		return sink.add(nil, Vector3.new(sx, sy, sz), frame * CFrame.new(x, y, -out), look, what)
	end
	-- Scaled like the kit mesh, for the shell.
	local function shell(x, y, out, sx, sy, sz, what)
		piece(x * WIDE, y * TALL, out * WIDE, sx * WIDE, sy * TALL, sz * WIDE, S.pale, what)
	end
	-- Same walls as in vr_strongholds, visible inside the kit shell: they stop the camera. Door 12.6 x 14.5.
	shell(0, 6.75, 6, 14, 13.5, 0.8, "Hauswand")
	for _, side in { -1, 1 } do
		shell(side * 6.6, 6.75, 0, 0.8, 13.5, 11.2, "Hauswand")
		shell(side * 5.6, 6.75, -6, 2.8, 13.5, 0.8, "Hauswand")
	end
	shell(0, 12.8, -6, 8.4, 1.4, 0.8, "Hauswand")
	shell(0, 13.25, 0, 12.4, 0.5, 11.2, "Hausdecke")
	-- Furniture keeps its size and moves outwards with the walls (inner faces at 9.3 and 8.4).
	piece(7.3, 1.2, 6.4, 3.4, 2.4, 3, S.plank, "Schrank")
	piece(7.8, 0.7, 0.6, 2.6, 1.4, 4.4, S.furniture, "Bett")
	piece(7.8, 1.6, 0.6, 2.4, 0.4, 4, S.cloth, "Bett")
	piece(-8.7, 7, 1.5, 1.1, 0.4, 6, S.furniture, "Regal")
	sink.light((frame * CFrame.new(0, 11 * TALL, 0)).Position, 30, 1)
	local scale = Vector3.new(WIDE, TALL, WIDE)
	sink.put(kind, frame, nil, function(name)
		return full
			or (name ~= "lattice" and name ~= "roof_trim" and (name ~= "windows" or tree.kind ~= "middle"))
	end, function(name)
		-- The spire is lower above the eaves, as a whole; of the gable house only the trim, by less than two percent.
		local spire = kind == "house-spire"
		if name == "roof_trim" or (spire and (name == "roof" or name == "gablets")) then
			local tip = EAVES + (if spire then 27.37 else 26.38)
			local rise = (ROOF_TOP - EAVES * TALL) / (tip - EAVES)
			return Vector3.new(WIDE, rise, WIDE), EAVES * (TALL - rise)
		end
		return scale, 0
	end)
	sink.chest(deck.id, (frame * CFrame.new(-2.6 * WIDE, 0, -2.2 * WIDE)).Position, true, deck.level)
	table.insert(sink.houses, {
		tree = tree.id,
		site = deck.id,
		level = deck.level,
		frame = frame,
		door = { width = 2 * DOOR_HALF, height = 12.1 * TALL },
	})
end

-- Is the way from p to q below a deck free of the houses, doors and bridges one level lower and of the stair between?
-- p and q are { angle offset across, radius, height above the deck } on the ray of `angle`.
local function strutFree(tree, deck, angle, p, q)
	local below = tree.decks[deck.level - 1]
	local drop = deck.y - (if below then below.y else 0)
	local stair = stairAt(tree, deck.level, "to")
	local ux, uz = polar(angle, 1)
	for step = 0, 24 do
		local t = step / 24
		local across, radius, y = p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t, p[3] + (q[3] - p[3]) * t
		local x, z = ux * radius - uz * across, uz * radius + ux * across
		local spot = { x = x, z = z, ux = ux, uz = uz, along = 1, across = 1 }
		if below then
			for _, house in below.houses do
				local base, roof, door = houseRects(tree, house)
				local high = y + drop - 1.5
				if
					(high < ROOF_TOP and overlap(spot, roof))
					or (high < 15 * TALL and (overlap(spot, base) or overlap(spot, door)))
				then
					return false
				end
			end
			for _, bridge in below.bridges do
				if y + drop < 12 and overlap(spot, rect(bridge, LANE, tree.R, tree.outer + SPAN)) then
					return false
				end
			end
		end
		local reach = math.sqrt(x * x + z * z)
		if stair and reach > tree.R + 1 and reach < tree.inner + 1 then
			local turn = (math.deg(math.atan2(z, x)) - tree.yaw - FIRST) % 360
			if turn < SWEEP + 5 then
				local rise = deck.y - (if stair.from == 0 then 0 else LEVELS[stair.from])
				local above = y + rise - rise * math.min(turn / SWEEP, 1)
				if above > -3 and above < 12 then
					return false
				end
			end
		end
	end
	return true
end

-- Floor and supports below a house that reaches over the edge of its deck. The walls close the edge, so the strip
-- outside of them cannot be entered and needs no railing.
local function buildPorch(sink, tree, deck, angle, outward)
	local reach = tree.house + BASE_OUT
	if reach <= tree.outer then
		return
	end
	local from = math.sqrt(tree.outer ^ 2 - BASE_HALF ^ 2) - 1.5
	sink.add(
		nil,
		Vector3.new(2 * BASE_HALF, 1.4, reach - from),
		outward(angle, (from + reach) / 2, deck.y - 0.8),
		S.plank,
		"Deck"
	)
	-- Long struts from the trunk where the space below is free, otherwise joists right under the floor.
	local function strut(p, q, thick)
		local frame = outward(angle, 0, deck.y)
		local a, b = frame * Vector3.new(p[1], p[3], -p[2]), frame * Vector3.new(q[1], q[3], -q[2])
		table.insert(sink.struts, { owner = tree.id, level = deck.level, a = a, b = b })
		sink.add(
			nil,
			Vector3.new(thick, thick, (b - a).Magnitude),
			CFrame.lookAt((a + b) / 2, b),
			S.root,
			"Strebe"
		)
	end
	for _, side in { -1, 1 } do
		local p = { side * tree.R * 0.4, tree.R * 0.85, -16 }
		local q = { side * WALL_HALF, reach - 2, -2.3 }
		if strutFree(tree, deck, angle, p, q) then
			strut(p, q, 1.6)
		else
			strut({ side * WALL_HALF, tree.inner + 2, -2 }, { side * WALL_HALF, reach - 0.5, -2 }, 1)
		end
	end
end

local function buildTree(sink, plan, tree)
	local y0 = plan.centre.y
	local R, inner, outer, k = tree.R, tree.inner, tree.outer, tree.k
	local big = tree.kind == "great" or tree.kind == "inner"
	local key = if tree.kind == "great" then "l" else "s"
	local flat = Vector3.new(k, 1, k)
	local foot = Vector3.new(tree.x, y0, tree.z)
	local function put(angle, radius, y)
		local x, z = polar(angle, radius)
		return foot + Vector3.new(x, y, z)
	end
	-- Frame whose -Z points away from the trunk and +X along the rising angle.
	local function outward(angle, radius, y)
		local x, z = polar(angle, 1)
		local p = put(angle, radius, y)
		return CFrame.lookAt(p, p + Vector3.new(x, 0, z))
	end
	local function drum(y, height, diameter, look, what)
		sink.add(
			"Cylinder",
			Vector3.new(height, diameter, diameter),
			CFrame.new(foot + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			look,
			what
		)
	end
	local a = math.rad(tree.yaw)
	local stand = CFrame.fromMatrix(
		foot,
		Vector3.new(math.sin(a), 0, -math.cos(a)),
		Vector3.yAxis,
		Vector3.new(math.cos(a), 0, math.sin(a))
	)
	local top = 0
	for level in tree.decks do
		top = math.max(top, LEVELS[level])
	end

	sink.group(tree.id)
	-- Canopies: only snap points whose leaves stay above the roofs of the highest deck.
	local function canopies(id, count, grow, at, single)
		local usable = {}
		for _, text in CANOPIES[id] do
			local n = string.split(text, ",")
			local spot = at(tonumber(n[1]) :: number, tonumber(n[3]) :: number, -(tonumber(n[2]) :: number))
			local size = (tonumber(n[4]) :: number) * grow
			if spot.Y - 9.6 * size > top + 39 * TALL then
				table.insert(usable, { spot = spot, size = size, gold = n[5] == "g" })
			end
		end
		for index = 1, count do
			local entry = usable[math.floor((index - 0.5) * #usable / count) + 1]
			local kind = if index % 2 == 0 then "canopy-silver-a" else "canopy-silver-b"
			sink.put(
				if entry.gold then "canopy-gold-a" else kind,
				stand * CFrame.new(entry.spot) * CFrame.Angles(0, math.rad(index * 137.5), 0),
				Vector3.one * entry.size,
				if single
					then function(name)
						return name == "leaves_up"
					end
					else nil
			)
		end
	end

	if big then
		-- The kit trunk keeps its foot, the lower shaft is stretched by `grow`, the crown moves up.
		local joint = if key == "l" then 68 else 62
		local stretch = (joint - 25 + tree.grow) / (joint - 25)
		sink.put("trunk-" .. key, stand, nil, function(name)
			return key == "l" or not table.find({ "limb_2", "limb_5", "limb_8", "limb_11" }, name)
		end, function(name)
			if name == "shaft_lower" then
				return Vector3.new(k, stretch, k), 25 - 25 * stretch
			elseif name == "shaft_upper" or string.find(name, "limb") then
				return Vector3.one * k, joint + tree.grow - joint * k
			end
			return flat, 0
		end)
		canopies(
			"trunk-" .. key,
			if key == "l" then 12 else 6,
			if key == "l" then k * 1.25 else 1.55,
			function(x, y, z)
				return Vector3.new(x * k, joint + tree.grow + (y - joint) * k, z * k)
			end,
			false
		)
		-- Hollow root room: nine staves, the door (rel. angle 0) and the solid trunk above.
		local wide = 2 * (R - 1.25) * math.tan(math.rad(18))
		for index = 1, 9 do
			sink.add(
				nil,
				Vector3.new(wide + 0.3, 22, 2.5),
				outward(tree.yaw + index * 36, R - 1.25, 11),
				S.bark,
				"Hauswand"
			)
		end
		sink.add(nil, Vector3.new(wide + 0.3, 9, 2.5), outward(tree.yaw, R - 1.25, 17.5), S.bark, "Hauswand")
		drum(-0.9, 2, 2 * R, S.stone, "Boden")
		drum(22.5, 1, 2 * R - 2, S.bark, "Hausdecke")
		drum((22 + top + 42) / 2, top + 20, 2 * R, S.hidden, "Stamm")
		sink.put("root-door-" .. key, outward(tree.yaw, R, 0), flat)
		sink.add(nil, Vector3.new(6, 3, 3), outward(tree.yaw + 180, R - 6, 1.5), S.furniture, "Tisch")
		sink.add(nil, Vector3.new(5, 6, 1.4), outward(tree.yaw + 110, R - 4, 3), S.furniture, "Regal")
		sink.light(foot + Vector3.new(0, 16.3, 0), 30, 1.1)
		if key == "l" then
			for index = 0, 3 do
				sink.put("mound-l", stand * CFrame.Angles(0, math.rad(-90 * index), 0), flat)
			end
		end
		local site = tree.id .. "_Wurzel"
		local guards = {}
		for index = 1, if key == "l" then 4 else 1 do
			local side = if index % 2 == 0 then -1 else 1
			table.insert(
				guards,
				put(tree.yaw + side * (10 + 6 * (index // 3)), inner + 6 + 6 * (index // 3), 0)
			)
		end
		sink.camp(site, guards, { WanderRadius = 6, LeashRange = 50 })
		sink.chest(site, put(tree.yaw + 250, R - 7.5, 0.1), true, 1)
		table.insert(sink.houses, {
			tree = tree.id,
			site = site,
			level = 0,
			root = true,
			frame = CFrame.new(foot) * CFrame.Angles(0, 0, 0),
			door = { width = wide - 0.3, height = 13 },
		})
	else
		local s = R / 9
		local deckY = Vector3.new(0, LEVELS[1], 0)
		sink.put("slimtree", stand + deckY, Vector3.one * s)
		canopies("slimtree", if tree.kind == "middle" then 4 else 3, s * 1.5, function(x, y, z)
			return Vector3.new(x * s, LEVELS[1] + y * s, z * s)
		end, true)
		drum((LEVELS[1] + 40 - 6) / 2, LEVELS[1] + 46, 2 * R, S.hidden, "Stamm")
		if #tree.stairs > 0 then
			for index = 0, 3 do
				sink.put("mound-s", stand * CFrame.Angles(0, math.rad(-90 * index), 0), flat)
			end
		else
			sink.put("slimtree-foot", stand + Vector3.new(0, -0.5, 0), Vector3.new(s, 1, s))
		end
	end

	-- Spiral ramps.
	for _, stair in tree.stairs do
		local from = if stair.from == 0 then 0 else LEVELS[stair.from]
		local rise = LEVELS[stair.to] - from
		local count, mid = 29, (R + inner) / 2
		local turn = SWEEP / count
		local slope = math.atan(rise / (mid * math.rad(SWEEP)))
		for index = 1, count do
			local angle = tree.yaw + FIRST + (index - 0.5) * turn
			sink.add(
				nil,
				Vector3.new(
					(2 * inner * math.tan(math.rad(turn / 2)) + 0.3) / math.cos(slope),
					1.2,
					inner - R + 1
				),
				outward(angle, mid - 0.5, from + (index - 0.5) * rise / count)
					* CFrame.Angles(0, 0, slope)
					* CFrame.new(0, -0.6, 0),
				if stair.kit then S.hidden else S.step,
				"Rampe"
			)
		end
		for index = 0, 14 do
			local share, after = index / 15, (index + 1) / 15
			local p = put(tree.yaw + FIRST + SWEEP * share, inner - 0.3, from + rise * share)
			local q = put(tree.yaw + FIRST + SWEEP * after, inner - 0.3, from + rise * after)
			local size = (q - p).Magnitude
			local frame = CFrame.lookAt((p + q) / 2, q)
			sink.add(nil, Vector3.new(0.4, 4, size), frame * CFrame.new(0, 2, 0), S.hidden, "Gelaender")
			if not stair.kit then
				sink.add(nil, Vector3.new(0.5, 0.5, size), frame * CFrame.new(0, 3.4, 0), S.rail)
				sink.add(nil, Vector3.new(0.6, 3.6, 0.6), CFrame.new(p + Vector3.new(0, 1.8, 0)), S.rail)
			end
		end
		if stair.kit then
			local steps = if key == "l" then 35 else 29
			local tall = rise / (steps + 1)
			local scale = Vector3.new(k, tall, k)
			for index = 0, steps // 3 - 1 do
				sink.put(
					"stair-" .. key,
					outward(tree.yaw + FIRST + 3 * index * SWEEP / steps, R, from + 3 * index * tall),
					scale
				)
			end
			local last = steps // 3 * 3
			sink.put(
				"stair-end-" .. key,
				outward(tree.yaw + FIRST + last * SWEEP / steps, R, from + last * tall),
				scale
			)
		end
	end

	for level, deck in tree.decks do
		local y = deck.y
		local hole = stairAt(tree, level, "to") ~= nil
		local kitDeck = tree.kind == "great" or (tree.kind == "inner" and level < 3)
		local sides = if tree.kind == "great" then 18 else 12
		local step = 360 / sides
		local start = if tree.kind == "outer" then R - 1 else inner
		for index = 0, sides - 1 do
			local angle = tree.yaw + (index + 0.5) * step
			local low = index % 2 * 0.05
			sink.add(
				nil,
				Vector3.new(2 * outer * math.tan(math.rad(step / 2)), 1.5, outer - start),
				outward(angle, (start + outer) / 2, y - 0.75 - low),
				if kitDeck then S.hidden else S.plank,
				"Deck"
			)
			if kitDeck then
				local factor = math.tan(math.rad(step / 2)) / math.tan(math.rad(10))
				local middle = if key == "l" then 43.5 else 38.5
				sink.put("platform-" .. key, outward(angle, middle * k, y), Vector3.new(k * factor, 1, k))
			end
		end
		if tree.kind ~= "outer" then
			local reach = inner * 1.04 -- below the corners of the outer sections
			for index = 0, 17 do
				if not hole or index < 12 then
					local angle = tree.yaw + FIRST + SWEEP + index * 20 + 10
					sink.add(
						nil,
						Vector3.new((2 * reach + 0.6) * math.tan(math.rad(10)), 1.5, reach - R + 1),
						outward(angle, (R - 1 + reach) / 2, y - 0.8 - index % 2 * 0.05),
						S.plank,
						"Deck"
					)
				end
			end
		end
		-- Railings as chords between two angles.
		local kitRail = tree.kind == "great"
		local function chord(p, q)
			local size = (q - p).Magnitude
			local frame = CFrame.lookAt((p + q) / 2, q)
			sink.add(nil, Vector3.new(0.5, 4, size), frame * CFrame.new(0, 2, 0), S.hidden, "Gelaender")
			if kitRail and size > 9 then
				sink.put(
					"railing-l",
					frame * CFrame.Angles(0, math.pi / 2, 0),
					Vector3.new(size / 19.1, 1, 1)
				)
			else
				sink.add(nil, Vector3.new(0.5, 0.5, size), frame * CFrame.new(0, 3.3, 0), S.rail)
				sink.add(nil, Vector3.new(0.4, 0.4, size), frame * CFrame.new(0, 1.7, 0), S.rail)
				sink.add(nil, Vector3.new(0.7, 3.8, 0.7), CFrame.new(p + Vector3.new(0, 1.9, 0)), S.rail)
			end
		end
		local gaps = {}
		for _, bridge in deck.bridges do
			table.insert(gaps, { bridge % 360, math.deg(math.asin(5 / (outer - 1))) })
		end
		if tree.house + WALL_BACK > outer - 1.5 then -- the back wall closes the edge
			for _, house in deck.houses do
				table.insert(gaps, { house % 360, math.deg(math.asin((WALL_HALF + 0.45) / (outer - 1))) })
			end
		end
		table.sort(gaps, function(p, q)
			return p[1] < q[1]
		end)
		for index, gap in gaps do
			local after = gaps[index % #gaps + 1]
			local from = gap[1] + gap[2]
			local to = after[1] - after[2] + (if index == #gaps then 360 else 0)
			local count = math.ceil((to - from) / 20)
			for part = 0, count - 1 do
				chord(
					put(from + (to - from) * part / count, outer - 1, y),
					put(from + (to - from) * (part + 1) / count, outer - 1, y)
				)
			end
		end
		if hole then
			kitRail = false
			for index = 0, 5 do
				local from = tree.yaw + HOLE + index * 125 / 6
				chord(put(from, inner + 0.6, y), put(from + 125 / 6, inner + 0.6, y))
			end
			chord(put(tree.yaw + HOLE, R, y), put(tree.yaw + HOLE, inner + 0.6, y))
		end
		-- Struts below the deck, away from the high part of a stair.
		for _, angle in { -20, 10, 45, 72 } do
			local p, q = put(tree.yaw + angle, R - 1, y - 16), put(tree.yaw + angle, outer - 5, y - 2.5)
			if tree.kind ~= "outer" or angle > 0 then
				local a, b = { 0, R - 1, -16 }, { 0, outer - 5, -2.5 }
				if strutFree(tree, deck, tree.yaw + angle, a, b) then
					table.insert(sink.struts, { owner = tree.id, level = level, a = p, b = q })
					sink.add(nil, Vector3.new(2, 2, (q - p).Magnitude), CFrame.lookAt((p + q) / 2, q), S.root)
				end
			end
		end

		-- Houses, guards and additional chests. The first house of the centre and of the upper decks has the spire.
		for index, angle in deck.houses do
			local rich = tree.kind == "great" or (tree.kind == "inner" and level > 1 and index == 1)
			local kind = if rich and index == 1 then "house-spire" else "house-gable"
			buildHouse(sink, tree, deck, outward(angle, tree.house, y), kind, rich)
			buildPorch(sink, tree, deck, angle, outward)
		end
		local guards = {}
		for index, angle in deck.spots do
			local at = put(angle, deck.spotRadius, y)
			if index <= deck.guards then
				table.insert(guards, at)
			else
				sink.chest(deck.id, at, true, level)
			end
		end
		if #guards > 0 then
			sink.camp(deck.id, guards, {
				Boss = if tree.kind == "great" and level == 3 then true else nil,
				WanderRadius = 3,
				LeashRange = 14,
			})
		end
		if tree.kind == "outer" or tree.kind == "middle" then
			sink.light(put(tree.angle + 40, outer - 1, y + 4.6), 30, 1)
		else
			for index = 0, 2 do
				sink.put("lantern-hanging", outward(tree.yaw + 120 * index + 30, outer - 0.8, y - 1.4))
			end
		end
		breathe()
	end
end

local function buildBridge(sink, plan, bridge)
	sink.group(bridge.id)
	local y = plan.centre.y + bridge.y
	local dx, dz = polar(bridge.direction, 1)
	local along, side = Vector3.new(dx, 0, dz), Vector3.new(-dz, 0, dx)
	local head = Vector3.new(bridge.x, y, bridge.z)
	local function point(span, t)
		return head + along * (SPAN * (span + t)) + Vector3.new(0, -10 * t * (1 - t), 0)
	end
	local function keep(name)
		return name == "deck" or (name == "rails" and bridge.look ~= "deck") or bridge.look == "full"
	end
	for span = 0, bridge.spans - 1 do
		local a, b = point(span, 0), point(span, 1)
		sink.put("bridge-half", CFrame.lookAt(a, a + along), nil, keep)
		sink.put("bridge-half", CFrame.lookAt(b, b - along), nil, keep)
		for index = 0, 9 do
			local p, q = point(span, index / 10), point(span, (index + 1) / 10)
			sink.add(
				nil,
				Vector3.new(9, 0.7, (q - p).Magnitude + 0.25),
				CFrame.lookAt((p + q) / 2, q) * CFrame.new(0, -0.35, 0),
				S.hidden,
				"Bruecke"
			)
		end
		for index = 0, 4 do
			local p, q = point(span, index / 5), point(span, (index + 1) / 5)
			for _, hand in { -1, 1 } do
				local frame = CFrame.lookAt((p + q) / 2, q) + side * (hand * 4.75)
				local size = (q - p).Magnitude
				sink.add(nil, Vector3.new(0.5, 4, size), frame * CFrame.new(0, 2, 0), S.hidden, "Gelaender")
				if bridge.look == "deck" then
					sink.add(nil, Vector3.new(0.45, 0.45, size), frame * CFrame.new(0, 3.4, 0), S.rail)
					sink.add(
						nil,
						Vector3.new(0.6, 3.6, 0.6),
						CFrame.new(p + side * (hand * 4.75) + Vector3.new(0, 1.8, 0)),
						S.rail
					)
				end
			end
		end
		if span > 0 then
			-- The pier below a joint, and a short level plate above it.
			sink.add(
				"Cylinder",
				Vector3.new(bridge.y - 1, 5, 5),
				CFrame.new(a - Vector3.new(0, bridge.y / 2 + 1.5, 0)) * CFrame.Angles(0, 0, math.pi / 2),
				S.bark,
				"Pfeiler"
			)
			sink.add(
				nil,
				Vector3.new(11, 1, 5),
				CFrame.lookAt(a, a + along) * CFrame.new(0, -0.52, 0),
				S.plank,
				"Bruecke"
			)
			sink.light(a + side * 5.4 + Vector3.new(0, 4.6, 0), 26, 1)
		end
	end
	if bridge.look == "full" then
		sink.put("bridge-portal", CFrame.lookAt(head, head + along))
	end
end

local function buildGround(sink, plan, groundAt)
	local function height(x, z)
		return groundAt(x, z) or plan.centre.y
	end
	local lamps = 0
	for _, path in plan.paths do
		sink.group(path.id)
		local walked = 0
		for index = 1, #path.points - 1 do
			local p, q = path.points[index], path.points[index + 1]
			local dx, dz = q[1] - p[1], q[2] - p[2]
			local length = math.sqrt(dx * dx + dz * dz)
			local wide = if path.id == "Weg_Allee" then 14 else 9
			local count = math.max(1, math.ceil(length / 22))
			local along = Vector3.new(dx / length, 0, dz / length)
			for piece = 0, count - 1 do
				local t = (piece + 0.5) / count
				local x, z = p[1] + dx * t, p[2] + dz * t
				local at = Vector3.new(x, height(x, z) - 0.1, z)
				local frame = CFrame.lookAt(at, at + along)
				sink.add(nil, Vector3.new(wide, 0.6, length / count + 0.8), frame, S.path)
				walked += length / count
				if walked >= 60 then
					walked = 0
					lamps += 1
					for hand = -1, if path.id == "Weg_Allee" then 1 else -1, 2 do
						local post = (frame * CFrame.new(hand * (wide / 2 + 2), 0, 0)).Position
						local free = true
						for _, tree in plan.trees do
							free = free
								and (tree.x - post.X) ^ 2 + (tree.z - post.Z) ^ 2 > (tree.inner + 5) ^ 2
						end
						if free then
							sink.put(
								"lantern-post",
								CFrame.lookAt(post, post + (frame.RightVector * hand))
									+ Vector3.new(0, 0.1, 0)
							)
							if lamps % 2 == 0 then
								sink.light(
									post - frame.RightVector * (hand * 3.1) + Vector3.new(0, 6, 0),
									30,
									1
								)
							end
						end
					end
				end
			end
		end
	end

	-- Entrance gate with short wall wings.
	sink.group("Tor")
	local gate = plan.gate
	local ox, oz = polar(gate.angle, 1)
	local at = Vector3.new(gate.x, height(gate.x, gate.z), gate.z)
	local frame = CFrame.lookAt(at, at + Vector3.new(ox, 0, oz))
	for _, side in { -1, 1 } do
		sink.add(nil, Vector3.new(5, 32, 6), frame * CFrame.new(side * 14, 13, 0), S.stone, "Tor")
		sink.add(nil, Vector3.new(6.4, 1.4, 7.4), frame * CFrame.new(side * 14, 29.6, 0), S.pale, "Tor")
		sink.add(nil, Vector3.new(44, 12, 4), frame * CFrame.new(side * 38.5, 3, 0), S.stone, "Tor")
		sink.add(nil, Vector3.new(44, 1, 5.4), frame * CFrame.new(side * 38.5, 9.5, 0), S.pale, "Tor")
		sink.light((frame * CFrame.new(side * 14, 31.4, 0)).Position, 36, 1.3)
	end
	sink.add(nil, Vector3.new(24, 2.4, 4), frame * CFrame.new(0, 23, 0), S.pale, "Tor")
	sink.put("bridge-portal", frame * CFrame.new(0, 0, 1), Vector3.new(1.35, 1.2, 1))
	local guards = {}
	for _, x in { -9, 0, 9 } do
		local p = (frame * CFrame.new(x, 0, 14)).Position
		table.insert(guards, Vector3.new(p.X, height(p.X, p.Z), p.Z))
	end
	sink.camp("Elfenstadt_Tor", guards, { WanderRadius = 8, LeashRange = 60 })
	local p = (frame * CFrame.new(30, 0, 12)).Position
	sink.chest("Elfenstadt_Tor", Vector3.new(p.X, height(p.X, p.Z), p.Z), false, 1)
end

local function construct(sink, plan, groundAt)
	for _, tree in plan.trees do
		buildTree(sink, plan, tree)
	end
	for _, bridge in plan.bridges do
		buildBridge(sink, plan, bridge)
	end
	buildGround(sink, plan, groundAt)
	local guards = 0
	for _, camp in sink.camps do
		guards += #camp.points
	end
	return {
		parts = sink.parts,
		meshes = sink.meshes,
		lights = sink.lights,
		triangles = sink.triangles,
		trianglesByGroup = sink.byGroup,
		houses = #sink.houses,
		camps = #sink.camps,
		guards = guards,
		chests = #sink.chests,
	}
end

-- ---------------------------------------------------------------------------------------------- the real place

local function halfOf(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return Vector3.new(
		(math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
	)
end

-- Height of dry ground or nil (no terrain, water, lava).
local terrainParams
local function groundY(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = false
	end
	local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
	if hit == nil or hit.Material == Enum.Material.Water or hit.Material == Enum.Material.CrackedLava then
		return nil
	end
	return hit.Position.Y
end

local function isOld(inst)
	local root = workspace:FindFirstChild(OLD_ROOT)
	while root and inst ~= nil and inst ~= workspace do
		if inst.Parent == root then
			return string.sub(inst.Name, 1, #OLD + 1) == OLD .. "_"
		end
		inst = inst.Parent
	end
	return false
end

-- Ground discs of the city: { x, z, r, name }. Roads, places, starts and exits are tested against the whole city.
local function footprint(plan)
	local discs = { { x = plan.gate.x, z = plan.gate.z, r = 62, name = "Tor" } }
	for _, tree in plan.trees do
		local reach = math.max(tree.outer + 6, if tree.house > 0 then tree.house + ROOF_DEEP else 0)
		table.insert(discs, { x = tree.x, z = tree.z, r = reach, name = tree.id })
	end
	for _, bridge in plan.bridges do
		local dx, dz = polar(bridge.direction, 1)
		for t = 10, bridge.length - 10, 10 do
			table.insert(discs, { x = bridge.x + dx * t, z = bridge.z + dz * t, r = 9, name = bridge.id })
		end
	end
	return discs
end

-- Same obstacles and clearances as readObstacles() in vr_strongholds.luau. Returns a list of texts, or nil and a reason.
local function conflicts(plan)
	local places = workspace:FindFirstChild("VierReiche")
	if places == nil then
		return nil, "workspace.VierReiche is missing: places and roads could not be avoided"
	end
	local ok, pois = pcall(function()
		return require(game:GetService("ReplicatedStorage").Eldoria.NavRealmData).realms.four.pois
	end)
	if not ok then
		return nil, "the place list (ReplicatedStorage.Eldoria.NavRealmData, realm four) could not be read"
	end
	local out, seen = {}, {}
	local function report(name, x, z)
		local text = string.format("%s at (%.0f, %.0f)", name, x, z)
		if not seen[text] and #out < 40 then
			seen[text] = true
			table.insert(out, text)
		end
	end
	local cx, cz = plan.centre.x, plan.centre.z
	local function inCity(x, z, r)
		return (x - cx) ^ 2 + (z - cz) ^ 2 < (plan.radius + r) ^ 2
	end
	for _, poi in pois do
		if inCity(poi.x, poi.z, poi.radius) then
			report("place " .. poi.id, poi.x, poi.z)
		end
	end
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local n = string.split(list, ",")
		for i = 1, #n - 3, 2 do
			local ax, az, bx, bz = tonumber(n[i]), tonumber(n[i + 1]), tonumber(n[i + 2]), tonumber(n[i + 3])
			if segmentDistance(ax, az, bx, bz, cx, cz) < plan.radius + tonumber(width) / 2 + 4 then
				report("road", ax, az)
			end
		end
	end
	local discs = footprint(plan)
	local clearances = {
		SpawnZone = START_CLEARANCE,
		RunStart = START_CLEARANCE,
		ExtractionPoint = EXIT_CLEARANCE,
		EnemyCamp = CAMP_CLEARANCE,
		LootContainer = LOOT_CLEARANCE,
	}
	local city = workspace:FindFirstChild(OUT)
	for tag, clearance in clearances do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			if
				inst:IsDescendantOf(workspace)
				and (inst:IsA("BasePart") or inst:IsA("Model"))
				and not (city and inst:IsDescendantOf(city))
				and not isOld(inst)
			then
				local at = inst:GetPivot().Position
				local hit = tag ~= "EnemyCamp" and tag ~= "LootContainer" and inCity(at.X, at.Z, clearance)
				for _, disc in discs do
					hit = hit or (at.X - disc.x) ^ 2 + (at.Z - disc.z) ^ 2 < (disc.r + clearance) ^ 2
				end
				if hit then
					report(tag, at.X, at.Z)
				end
			end
		end
	end
	for _, part in places:GetDescendants() do
		if part:IsA("BasePart") then
			local at, half = part.CFrame.Position, halfOf(part)
			if inCity(at.X, at.Z, math.max(half.X, half.Z) * 1.5) then
				for _, disc in discs do
					local dx = math.max(math.abs(disc.x - at.X) - half.X, 0)
					local dz = math.max(math.abs(disc.z - at.Z) - half.Z, 0)
					if dx * dx + dz * dz < disc.r * disc.r then
						report("building " .. part.Name, at.X, at.Z)
						break
					end
				end
			end
		end
		breathe()
	end
	return out, nil
end

-- Lowest and highest ground below the trunks, stairs, paths and the gate, or nil and a reason.
local function levelGround(plan)
	local low, high = math.huge, -math.huge
	local function sample(x, z)
		local y = groundY(x, z)
		if y == nil then
			return false
		end
		low, high = math.min(low, y), math.max(high, y)
		return true
	end
	for _, tree in plan.trees do
		for index = 0, 8 do
			local x, z = polar(index * 45, if index == 8 then 0 else tree.inner + 5)
			if not sample(tree.x + x, tree.z + z) then
				return nil, "no dry ground below " .. tree.id
			end
		end
		breathe()
	end
	for _, path in plan.paths do
		for _, point in path.points do
			if not sample(point[1], point[2]) then
				return nil, "no dry ground below " .. path.id
			end
		end
	end
	if not sample(plan.gate.x, plan.gate.z) then
		return nil, "no dry ground below the gate"
	elseif high - low > 6 then
		return nil, string.format("the ground is not flat enough: %.1f to %.1f", low, high)
	end
	return low, high
end

-- ---------------------------------------------------------------------------------------------- moving away and back

local function packFor(stash, parent, packs)
	local pack = packs[parent]
	if pack == nil then
		pack = Instance.new("Folder")
		pack.Name = "Paket_" .. parent.Name
		local names, inst = {}, parent
		while inst ~= nil and inst ~= workspace do
			table.insert(names, 1, inst.Name)
			inst = inst.Parent
		end
		pack:SetAttribute("Pfad", table.concat(names, "/"))
		local origin = Instance.new("ObjectValue")
		origin.Name = "Herkunft"
		origin.Value = parent
		origin.Parent = pack
		pack.Parent = stash
		packs[parent] = pack
	end
	return pack
end

-- Plants and rubble that have to go: { Instance }.
local function plantsInside(plan)
	local out = {}
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	local lines = {}
	for _, path in plan.paths do
		for index = 1, #path.points - 1 do
			local p, q = path.points[index], path.points[index + 1]
			table.insert(lines, { p[1], p[2], q[1], q[2] })
		end
	end
	local function onGround(x, z, pad)
		for _, tree in plan.trees do
			if (x - tree.x) ^ 2 + (z - tree.z) ^ 2 < (tree.inner + 6 + pad) ^ 2 then
				return true
			end
		end
		for _, line in lines do
			if segmentDistance(line[1], line[2], line[3], line[4], x, z) < 9 + pad then
				return true
			end
		end
		return (x - plan.gate.x) ^ 2 + (z - plan.gate.z) ^ 2 < (62 + pad) ^ 2
	end
	local function visit(inst)
		breathe()
		if inst:IsA("Model") or inst:IsA("BasePart") then
			local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
			for _, part in if inst:IsA("Model") then inst:GetDescendants() else { inst } do
				if part:IsA("BasePart") then
					local at, half = part.CFrame.Position, halfOf(part)
					low, high = low:Min(at - half), high:Max(at + half)
				end
			end
			if low.X <= high.X then
				local at = (low + high) / 2
				local pad = math.min(math.max(high.X - low.X, high.Z - low.Z) / 2, 16)
				local reach = (at.X - plan.centre.x) ^ 2 + (at.Z - plan.centre.z) ^ 2
				if
					reach < (plan.radius + pad) ^ 2
					and (high.Y - low.Y > LOW_PLANT or onGround(at.X, at.Z, pad))
				then
					table.insert(out, inst)
				end
			end
		else
			for _, child in inst:GetChildren() do
				visit(child)
			end
		end
	end
	for _, folder in if nature then nature:GetChildren() else {} do
		if string.sub(folder.Name, -6) ~= "_Pfade" then
			visit(folder)
		end
	end
	return out
end

local function moveAway(plan)
	local moving, plants = {}, plantsInside(plan)
	for _, inst in plants do
		table.insert(moving, inst)
	end
	local old = workspace:FindFirstChild(OLD_ROOT)
	for _, child in if old then old:GetChildren() else {} do
		if string.sub(child.Name, 1, #OLD + 1) == OLD .. "_" then
			table.insert(moving, child)
		end
	end
	local visuals = workspace:FindFirstChild(OLD_VISUALS)
	local group = visuals and visuals:FindFirstChild("Elfen")
	local dressed = group and group:FindFirstChild("Elfen_" .. OLD)
	if dressed then
		table.insert(moving, dressed)
	end
	local stash, packs = Instance.new("Folder"), {}
	stash.Name = STASH
	if old then
		stash:SetAttribute("Site_" .. OLD, old:GetAttribute("Site_" .. OLD))
		old:SetAttribute("Site_" .. OLD, nil)
	end
	stash.Parent = ServerStorage
	for _, inst in moving do
		inst.Parent = packFor(stash, inst.Parent, packs)
		breathe()
	end
	return { plants = #plants, settlement = #moving - #plants }
end

local function moveBack(stash)
	local count = 0
	for _, pack in stash:GetChildren() do
		local origin = pack:FindFirstChild("Herkunft")
		local parent = origin and origin.Value
		if parent == nil or not parent:IsDescendantOf(workspace) then
			-- The old parent was rebuilt meanwhile: take the folder with the same path, made anew if necessary.
			parent = workspace
			for _, name in string.split(pack:GetAttribute("Pfad"), "/") do
				local child = parent:FindFirstChild(name)
				if child == nil then
					child = Instance.new("Folder")
					child.Name = name
					child.Parent = parent
				end
				parent = child
			end
		end
		for _, inst in pack:GetChildren() do
			if inst ~= origin then
				inst.Parent = parent
				count += 1
				breathe()
			end
		end
	end
	local site = stash:GetAttribute("Site_" .. OLD)
	if site ~= nil then
		local old = workspace:FindFirstChild(OLD_ROOT)
		if old == nil then
			old = Instance.new("Folder")
			old.Name = OLD_ROOT
			old.Parent = workspace
		end
		old:SetAttribute("Site_" .. OLD, site)
	end
	stash:Destroy()
	return count
end

-- ---------------------------------------------------------------------------------------------- public functions

function M.plan()
	local plan: any = makePlan()
	local sink = newSink(nil)
	plan.counts = construct(sink, plan, function()
		return plan.centre.y
	end)
	plan.houses, plan.camps, plan.chests = sink.houses, sink.camps, sink.chests
	plan.solids, plan.struts = sink.solids, sink.struts
	plan.budget = TRIANGLE_BUDGET
	plan.ok = plan.counts.triangles <= TRIANGLE_BUDGET
	if not plan.ok then
		plan.error = "over the triangle budget: " .. plan.counts.triangles
	end
	return plan
end

function M.preview()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local plan = M.plan()
	if not plan.ok then
		return fail(plan.error)
	end
	local list, reason = conflicts(plan)
	if list == nil then
		return fail(reason)
	elseif #list > 0 then
		return { ok = false, error = "the city would touch: " .. table.concat(list, "; "), conflicts = list }
	end
	local low, high = levelGround(plan)
	if low == nil then
		return fail(high)
	end
	return {
		ok = true,
		counts = plan.counts,
		ground = { low = low, high = high },
		trees = #plan.trees,
		bridges = #plan.bridges,
	}
end

function M.build()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	if workspace:FindFirstChild(OUT) or ServerStorage:FindFirstChild(STASH) then
		return fail("workspace." .. OUT .. " or ServerStorage." .. STASH .. " exists: clear() first")
	elseif ServerStorage:FindFirstChild(LIB) == nil then
		return fail("ServerStorage." .. LIB .. " is missing: run KitPlace.prepare()")
	end
	local check = M.preview()
	if not check.ok then
		return check
	end
	local plan: any = makePlan()
	plan.centre = { x = CENTRE.x, y = check.ground.high + 0.2, z = CENTRE.z }
	local root = Instance.new("Folder")
	root.Name = OUT
	local ok, counts = pcall(construct, newSink(root), plan, groundY)
	if not ok then
		root:Destroy()
		return fail(tostring(counts))
	end
	local moved = moveAway(plan)
	root.Parent = workspace
	return { ok = true, counts = counts, moved = moved, groundY = plan.centre.y }
end

function M.clear()
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	local city = workspace:FindFirstChild(OUT)
	if city then
		city:Destroy()
	end
	local stash = ServerStorage:FindFirstChild(STASH)
	return { ok = true, removed = city ~= nil, restored = if stash then moveBack(stash) else 0 }
end

-- For vr_elfvillage.luau: the same trees, bridges and sink in smaller groups. Positions of a plan are absolute.
M.shared = {
	LIB = LIB,
	SPAN = SPAN,
	ROOF_DEEP = ROOF_DEEP,
	KIT_S = KIT_S,
	KIT_M = KIT_M,
	polar = polar,
	segmentDistance = segmentDistance,
	solveRings = solveRings,
	newTree = newTree,
	addDeck = addDeck,
	joinTrees = joinTrees,
	furnish = furnish,
	stairFoot = stairFoot,
	newSink = newSink,
	buildTree = buildTree,
	buildBridge = buildBridge,
}

return M
