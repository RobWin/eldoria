--[[
	Eldoria - swaps the stone and plaster houses of the existing human settlements of "Vier Reiche" for wooden houses,
	each on the spot of the old one (Studio tool, NOT shipped, not mapped in any project file). Streets, props and camps
	stay where they are; for a village that is rebuilt after a plan use vr_villages.luau instead.

	  local S = require(game.ServerStorage._VR_Tools.WoodSwap)
	  S.plan("village_muehlfurt")     dry pass and report; writes nothing
	  S.build("village_muehlfurt")    refused while a record of this tool or of vr_villages exists for the village
	  S.clear("village_muehlfurt")    puts everything back, also after an interrupted build
	  S.size()                        MB of the map, the records of both tools included

	MOUNT   in ServerStorage._VR_Tools:  WoodSwap = this file, Villages = vr_villages.luau, WoodHouses = vr_woodhouses.luau,
	        KitManifestWood = vr_kit_manifest_wood.luau, WoodHouseData = vr_woodhouse_data.luau.
	        In ServerStorage: KitWoodhouse1 (the imported bundle).
	OPTS    { keep = { ["env-hum-log-house"] = true } } leaves these kits alone.
	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only, deterministic, no random numbers.

	FIT     The front of the new house stands on the front of the old one, door on door where that fits, otherwise centred.
	What sticks out of the old footprint must be free of neighbours, roads, paving and other things; the ground may differ
	by 3 studs. Otherwise the old house stays (report.kept). About one house in eight stays stone, misfits counted.

	RECORD  ServerStorage.VR_WoodSwap.<name>, complete before the first change, same form as VR_Villages. New houses are in
	<village>.Buildings with the attribute WoodSwap. Loot markers are moved to the chest spot, never copied. The terrain
	keeps its shape: only Grass below a new house becomes LeafyGrass (its blades would stand in the room).
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")

local PLACES = {
	village_aehrenfeld = true,
	village_koenigsbruecke = true,
	village_muehlfurt = true,
	castle_crownkeep = true,
}

-- The pieces of vr_landscape.ROADS that pass these places, "width:x,z,x,z,...".
local ROADS = {
	"28:0,-2625,0,-1750",
	"28:0,-1750,0,-125",
	"28:-146,-1628,0,-1750",
	"28:-1437,2310,-1375,2125",
	"28:-1375,2125,-1296,1967",
	"28:-1032,2546,-1084,2510,-1095,2499,-1134,2459,-1171,2407,-1204,2343,-1227,2301,-1266,2241,-1296,2204,-1375,2125",
	"28:0,-125,85,13",
	"28:-236,338,-204,282,0,-125",
	"20:593,-125,250,-125",
	"20:250,-125,0,-125",
	"14:360,-272,250,-125",
	"28:545,4408,500,4250",
	"28:500,4250,375,4125",
	"20:1125,4250,500,4250",
}

local MARK = "WoodSwap" -- attribute of a new house: name of the house it replaces
local STONE_SHARE = 8 -- one house in so many stays
local STONE_KIT = "env-hum-stone-cottage"
local LOG_KIT = "env-hum-log-house"
local WALKABLE = "env-greenvale-house-walkable"
local GAP = 1 -- to a neighbour
local CAMP_GAP = 7 -- same as in vr_villages
local NEAR = 70 -- farther things cannot touch a house

-- Not houses, or landmarks that everybody knows the village by.
local LANDMARK_ROLES = {
	inn = true,
	tavern = true,
	church = true,
	shrine = true,
	forge = true,
	mill = true,
	hall = true,
	keep = true,
	gate = true,
	tower = true,
	stable = true,
	landmark = true,
}
local LANDMARK_WORDS = {
	"inn",
	"tavern",
	"church",
	"chapel",
	"smithy",
	"forge",
	"mill",
	"hall",
	"keep",
	"gate",
	"tower",
	"wall",
	"stable",
	"well",
	"market",
	"castle",
}
local PAVED = {
	[Enum.Material.Cobblestone] = true,
	[Enum.Material.Pavement] = true,
	[Enum.Material.Brick] = true,
	[Enum.Material.Concrete] = true,
}

local function fail(message)
	return { ok = false, error = message }
end

-- ---------------------------------------------------------------------------------------------- mounted modules

local function mounted(name, file)
	local tools = ServerStorage:FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild(name)
	if module == nil then
		error("mount tools/studio/" .. file .. " as ServerStorage._VR_Tools." .. name, 0)
	end
	return (require :: any)(module)
end

local function villagesTool()
	local villages = mounted("Villages", "vr_villages.luau")
	if villages.shared == nil or villages.shared.crownRefusal == nil then
		error("ServerStorage._VR_Tools.Villages is an old copy: mount the current vr_villages.luau", 0)
	end
	return villages, villages.shared
end

-- ---------------------------------------------------------------------------------------------- the village as it is

local function landmarkWord(kit)
	for _, word in string.split(kit, "-") do
		if table.find(LANDMARK_WORDS, word) then
			return word
		end
	end
	return nil
end

-- Is this a house to swap? Returns yes, and otherwise the reason or nil for a building that was never meant.
local function eligible(V, building, keep)
	local kit, role = building.kit, building.role
	if kit == nil or not V.isHumanKit(kit) then
		return false, nil
	elseif kit ~= WALKABLE and string.sub(kit, 1, 8) ~= "env-hum-" then
		return false, nil
	elseif role and LANDMARK_ROLES[role] then
		return false, "landmark: " .. role
	elseif kit ~= WALKABLE and landmarkWord(kit) then
		return false, "landmark: " .. (landmarkWord(kit) :: string)
	elseif keep[kit] then
		return false, "opts.keep"
	end
	for _, inst in building.model:GetDescendants() do
		for _, tag in V.MARKER_TAGS do
			if inst:HasTag(tag) then
				return false, "a marker is part of the model"
			end
		end
	end
	return true, nil
end

-- Flat rectangle of a part, along its own axes when it stands upright.
local function partRect(V, part)
	local cf = part.CFrame
	if math.abs(cf.UpVector.Y) > 0.99 then
		return V.newRect(cf.Position.X, cf.Position.Z, V.yawOf(cf), part.Size.X, part.Size.Z)
	end
	local hx, hz = V.horizontalHalf(part)
	return V.newRect(cf.Position.X, cf.Position.Z, 0, 2 * hx, 2 * hz)
end

-- The step in front of a door that has to stay free.
local function landing(V, rect, door, side, front)
	local x, z = V.toWorld(rect, door, side * (front + 1.5))
	return V.newRect(x, z, rect.yaw, 4, 3)
end

local function readRoads(V)
	local out = {}
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local points = {}
		for _, value in string.split(list, ",") do
			table.insert(points, tonumber(value))
		end
		local road = { half = tonumber(width) / 2, samples = {} }
		V.alongLine(points, 2, function(x, z)
			table.insert(road.samples, { x, z })
		end)
		table.insert(out, road)
	end
	return out
end

-- Everything the fit check needs. L has the fields that the shared functions of vr_villages read.
local function readVillage(V, wood, name, village, opts)
	local L: any =
		{ name = name, village = village, wood = wood, store = V.SWAP_STORE, only = Enum.Material.Grass }
	L.buildings, L.houses, L.things, L.plants, L.problems, L.kept = {}, {}, {}, {}, {}, {}
	local keep = opts and opts.keep or {}
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for _, model in V.sortedChildren(village:FindFirstChild("Buildings")) do
		local building = V.readBuilding(model)
		if building then
			local rect = building.rect
			building.name = model.Name
			building.landing = landing(V, rect, building.door, building.side, rect.d / 2)
			building.loot = {}
			table.insert(L.buildings, building)
			x0, x1 = math.min(x0, rect.x), math.max(x1, rect.x)
			z0, z1 = math.min(z0, rect.z), math.max(z1, rect.z)
			local yes, why = eligible(V, building, keep)
			if yes then
				table.insert(L.houses, building)
			elseif why then
				table.insert(L.kept, { model = building.name, kit = building.kit, why = why })
			end
		else
			table.insert(L.problems, model.Name .. " has no foundation and stays")
			V.eachPart(model, function(part)
				table.insert(L.things, { rect = partRect(V, part), name = model.Name })
			end)
		end
		V.breathe()
	end
	if #L.houses == 0 then
		return L
	end
	L.site = { x = (x0 + x1) / 2, z = (z0 + z1) / 2 }
	local radius = 0
	for _, house in L.houses do
		local away = math.sqrt((house.rect.x - L.site.x) ^ 2 + (house.rect.z - L.site.z) ^ 2)
		radius = math.max(radius, away + 45)
	end
	L.plan = { radius = radius }
	L.foreign = V.readForeign(L.site, name, radius)
	L.roads = readRoads(V)

	-- Props: what stands inside a house belongs to it, the rest is in the way.
	local function hostHouse(x, z)
		for _, house in L.houses do
			local rect = house.rect
			local floor = V.newRect(rect.x, rect.z, rect.yaw, rect.w - V.EAVES, rect.d - V.EAVES)
			if V.rectDistance(floor, x, z) == 0 then
				return house
			end
		end
		return nil
	end
	L.props = {}
	for _, prop in V.sortedChildren(village:FindFirstChild("Props")) do
		local a, b, c, d = V.bounds(prop)
		if a then
			local x, z = (a + b) / 2, (c + d) / 2
			local host = hostHouse(x, z)
			table.insert(
				L.props,
				{ inst = prop, x = x, z = z, host = host, rect = V.newRect(x, z, 0, b - a, d - c) }
			)
			V.eachPart(prop, function(part)
				table.insert(L.things, { rect = partRect(V, part), name = prop.Name, host = host })
			end)
		end
		V.breathe()
	end
	local own = { Buildings = true, Props = true, Markers = true, Fx = true }
	for _, child in village:GetChildren() do
		if not own[child.Name] then
			V.eachPart(child, function(part)
				table.insert(L.things, { rect = partRect(V, part), name = child.Name })
				V.breathe()
			end)
		end
	end
	V.eachPlant(name, function(inst, x, z, pad, whole)
		if (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 > (radius + pad) ^ 2 then
			return
		elseif whole then -- fields, fences and debris stay in one piece
			V.eachPart(inst, function(part)
				table.insert(L.things, { rect = partRect(V, part), name = inst.Name })
			end)
		else
			table.insert(L.plants, { inst = inst, x = x, z = z, pad = pad })
		end
	end)

	-- Loot inside a house moves with it; the other markers only must not end up closer to a wall.
	L.camps = {}
	for _, tag in V.MARKER_TAGS do
		for _, point in V.pointsOf(tag) do
			local home, distance = nil, 0.5
			if tag == "LootContainer" and point.inst:IsDescendantOf(village) then
				for _, house in L.houses do
					local away = V.rectDistance(house.rect, point.x, point.z)
					if away < distance then
						home, distance = house, away
					end
				end
			end
			if home then
				table.insert(home.loot, point.inst)
			else
				table.insert(L.camps, point)
			end
		end
	end
	-- A prop that is itself a loot container inside a swapped house moves with the loot, it is never stored away.
	for _, prop in L.props do
		if prop.host and prop.inst:HasTag("LootContainer") and not table.find(prop.host.loot, prop.inst) then
			table.insert(prop.host.loot, prop.inst)
			for index, point in L.camps do
				if point.inst == prop.inst then
					table.remove(L.camps, index)
					break
				end
			end
		end
	end
	for _, house in L.houses do
		table.sort(house.loot, function(a, b)
			return a.Name < b.Name
		end)
		house.near = {}
		for _, list in { L.things, L.foreign } do
			for _, thing in list do
				if thing.host ~= house and V.rectDistance(thing.rect, house.rect.x, house.rect.z) < NEAR then
					table.insert(house.near, thing)
				end
			end
		end
		V.breathe()
	end
	return L
end

-- ---------------------------------------------------------------------------------------------- fit

-- Why this rectangle cannot replace the house, or nil. step: the landing in front of the new door.
local function objection(V, L, house, rect, step)
	local old = house.rect
	local low, high = V.groundRange(rect)
	if low == nil then
		return "wet or without ground"
	elseif high - low > V.MAX_SPREAD then
		return string.format("ground differs by %.1f studs", high - low)
	elseif V.groundY(step.x, step.z) == nil then
		return "water in front of the door"
	end
	local inside = true
	for _, p in V.corners(rect) do
		inside = inside and V.rectDistance(old, p[1], p[2]) < 0.05
	end
	if not inside then
		for _, road in L.roads do
			for _, p in road.samples do
				if V.rectDistance(rect, p[1], p[2]) < road.half then
					return "on the road"
				end
			end
		end
		for i = 0, 12 do
			for k = 0, 12 do
				local x, z = V.toWorld(rect, (i / 12 - 0.5) * rect.w, (k / 12 - 0.5) * rect.d)
				if V.rectDistance(old, x, z) > 0 then
					local _, material = V.groundY(x, z)
					if material and PAVED[material] then
						return "on paving"
					end
				end
			end
		end
	end
	for _, other in L.buildings do
		if other ~= house then
			local swap = other.swap
			local taken = if swap then swap.rect else other.rect
			if not inside and V.rectsOverlap(rect, taken, GAP) then
				return "too close to " .. other.name
			elseif V.rectsOverlap(step, taken, 0) then
				return "door in front of " .. other.name
			elseif not inside and V.rectsOverlap(rect, if swap then swap.step else other.landing, 0) then
				return "in front of the door of " .. other.name
			end
		end
	end
	for _, thing in house.near do
		if V.rectsOverlap(rect, thing.rect, 0) or V.rectsOverlap(step, thing.rect, 0) then
			return "occupied by " .. thing.name
		end
	end
	for _, camp in L.camps do
		local away = V.rectDistance(rect, camp.x, camp.z)
		if away < CAMP_GAP and away < V.rectDistance(old, camp.x, camp.z) then
			return "too close to the marker " .. camp.inst.Name
		end
	end
	return nil
end

-- A place for one kind of wooden house on the spot of the old one, or nil and the reason.
local function tryKind(V, L, house, kind)
	local old = house.rect
	local w, d = kind.rect.w, kind.rect.d
	local yaw = (old.yaw + (if house.side < 0 then 180 else 0)) % 360
	local facing = { rect = V.newRect(old.x, old.z, yaw, old.w, old.d) }
	local reason = nil
	for option = 1, 3 do
		local rect
		if option == 3 then
			rect = V.newRect(old.x, old.z, yaw, w, d) -- middle on middle
		else
			local from = if option == 1 then house.door else 0
			facing.doorX, facing.doorZ = V.toWorld(old, from, house.side * old.d / 2)
			rect = V.seat(facing, kind, w, d, option == 2)
		end
		local step = landing(V, rect, kind.door, 1, kind.front)
		local why = objection(V, L, house, rect, step)
		if why == nil then
			local points = {}
			for _ = 1, #house.loot do
				local point = L.wood.chestPoint(kind.wood, rect.yaw, points)
				if point == nil then
					why = "no room for the loot"
					break
				end
				table.insert(points, point)
			end
			if why == nil then
				return { kind = kind, rect = rect, step = step, points = points, doorOnDoor = option == 1 },
					nil
			end
		end
		reason = reason or why
	end
	return nil, reason
end

-- The least used kind that fits, among equals the one farthest from its own kind.
local function findSwap(V, L, house)
	local best, far, reason = nil, 0, nil
	for _, kind in L.kinds do
		if kind.wood ~= V.FISHER_HUT or (house.kit == LOG_KIT and #kind.used < V.MAX_FISHER_HUTS) then
			local swap, why = tryKind(V, L, house, kind)
			reason = reason or why
			if swap then
				local distance = math.huge
				for _, other in kind.used do
					distance = math.min(distance, (other.x - swap.rect.x) ^ 2 + (other.z - swap.rect.z) ^ 2)
				end
				local used = if best then #best.kind.used else math.huge
				if #kind.used < used or (#kind.used == used and distance > far) then
					best, far = swap, distance
				end
			end
		end
		V.breathe()
	end
	return best, reason
end

-- lootStays: houses with loot are not touched.
local function chooseSwaps(V, L, lootStays)
	L.kinds, L.swaps, L.misfits, L.stone = {}, {}, {}, {}
	for _, row in L.wood.houses() do
		table.insert(L.kinds, {
			kit = row.asset,
			wood = row.id,
			rect = V.newRect(0, 0, 0, row.w, row.d),
			door = row.doorX,
			front = row.doorZ,
			side = 1,
			used = {},
		})
	end
	local function misfit(house, why)
		table.insert(L.misfits, { model = house.name, kit = house.kit, why = why or "no kind fits" })
	end
	local fitting = {}
	for _, house in L.houses do
		house.swap = nil
	end
	for _, house in L.houses do
		if lootStays and #house.loot > 0 then
			misfit(house, "its loot would come too close to a start or another site")
		else
			local swap, why = findSwap(V, L, house)
			if swap then
				table.insert(fitting, house)
			else
				misfit(house, why)
			end
		end
	end
	-- Stone houses that stay on purpose: stone cottages first, without loot, far from each other. Chosen before the first
	-- swap, so that the others are checked against their old footprint.
	local wanted = math.round(#L.houses / STONE_SHARE) - #L.misfits
	local stays = {}
	for _ = 1, wanted do
		local best, score = nil, -math.huge
		for _, house in fitting do
			if not stays[house] then
				local away = 1000
				for other in stays do
					local dx, dz = other.rect.x - house.rect.x, other.rect.z - house.rect.z
					away = math.min(away, math.sqrt(dx * dx + dz * dz))
				end
				local value = away
					+ (if house.kit == STONE_KIT then 10000 else 0)
					- (if house.kit == LOG_KIT then 10000 else 0)
					- (if #house.loot > 0 then 100000 else 0)
				if value > score then
					best, score = house, value
				end
			end
		end
		if best then
			stays[best] = true
			table.insert(L.stone, { model = best.name, kit = best.kit, why = "one stone house in eight" })
		end
	end
	for _, house in fitting do
		if not stays[house] then
			local swap, why = findSwap(V, L, house)
			if swap then
				house.swap = swap
				table.insert(swap.kind.used, swap.rect)
				table.insert(L.swaps, house)
			else
				misfit(house, why)
			end
		end
	end
end

-- True for a loot container and for anything that holds one.
local function holdsLoot(inst)
	if inst:HasTag("LootContainer") then
		return true
	end
	for _, child in inst:GetDescendants() do
		if child:HasTag("LootContainer") then
			return true
		end
	end
	return false
end

-- What moves, what is stored and which grass is covered.
local function deriveChanges(V, L)
	L.movers, L.moved, L.stored, L.storedPlants, L.cells = {}, {}, {}, {}, {}
	for _, house in L.swaps do
		local swap = house.swap
		local rect = swap.rect
		local _, high = V.groundRange(rect)
		swap.frame = CFrame.new(rect.x, high, rect.z) * CFrame.Angles(0, math.rad(rect.yaw), 0)
		table.insert(L.stored, house.model)
		for index, inst in house.loot do
			local to = swap.frame * (swap.points[index] + Vector3.new(0, V.MARKER_HEIGHT, 0))
			local from = if inst:IsA("Model") then inst:GetPivot() else inst.CFrame
			table.insert(L.movers, { inst = inst, shift = CFrame.new(to - from.Position) })
			L.moved[inst] = { to.X, to.Z }
		end
		local reach = (rect.w + rect.d) / 2 + V.CELL
		for ix = math.floor((rect.x - reach) / V.CELL), math.floor((rect.x + reach) / V.CELL) do
			for iz = math.floor((rect.z - reach) / V.CELL), math.floor((rect.z + reach) / V.CELL) do
				if V.rectDistance(rect, (ix + 0.5) * V.CELL, (iz + 0.5) * V.CELL) <= 3 then
					L.cells[V.cellKey(ix, iz)] = { 2, Enum.Material.LeafyGrass }
				end
			end
		end
	end
	local gone = {}
	for _, prop in L.props do
		if prop.host and prop.host.swap and not holdsLoot(prop.inst) then
			gone[prop.inst] = true
			table.insert(L.stored, prop.inst)
		end
	end
	-- Effects belong to a prop within 3 studs, otherwise to the nearest building within 6 (as in vr_villages).
	for _, inst in V.sortedChildren(L.village:FindFirstChild("Fx")) do
		local a, b, c, d = V.bounds(inst)
		if a then
			local x, z = (a + b) / 2, (c + d) / 2
			local host, distance = nil, 3
			for _, prop in L.props do
				local away = V.rectDistance(prop.rect, x, z)
				if away < distance then
					host, distance = prop.inst, away
				end
			end
			local home = nil
			distance = 6
			for _, building in if host then {} else L.buildings do
				local away = V.rectDistance(building.rect, x, z)
				if away < distance then
					home, distance = building, away
				end
			end
			if (host and gone[host]) or (home and home.swap) then
				table.insert(L.stored, inst)
			end
		end
	end
	for _, plant in L.plants do
		for _, house in L.swaps do
			local reach = math.min(plant.pad, 3)
			if
				V.rectDistance(house.swap.rect, plant.x, plant.z) < reach
				or V.rectDistance(house.swap.step, plant.x, plant.z) < reach
			then
				table.insert(L.storedPlants, plant.inst)
				break
			end
		end
	end
	L.runs, L.voxels = V.terrainRuns(L)
end

-- ---------------------------------------------------------------------------------------------- report

local function prepare(V, name, opts)
	if not PLACES[name] then
		return nil, fail("unknown settlement " .. tostring(name))
	elseif V.crownRefusal(name) then
		return nil, fail(V.crownRefusal(name))
	elseif V.recordOf(name) then
		return nil,
			fail(
				name .. " was rebuilt with vr_villages.luau (record VR_Villages): its houses are not swapped"
			)
	elseif V.recordOf(name, V.SWAP_STORE) then
		return nil, fail(name .. ' is swapped or half swapped: clear("' .. name .. '") first')
	end
	local root = workspace:FindFirstChild(V.ROOT)
	local village = root and root:FindFirstChild(name)
	if village == nil then
		return nil, fail("workspace." .. V.ROOT .. "." .. name .. " is missing")
	elseif village:FindFirstChild(V.OUT) then
		return nil, fail(V.OUT .. " of vr_villages.luau stands in " .. name)
	end
	local wood = mounted("WoodHouses", "vr_woodhouses.luau")
	local checked = wood.check()
	if not checked.ok then
		return nil, fail("wooden houses: " .. checked.error)
	end
	local L = readVillage(V, wood, name, village, opts)
	if #L.houses == 0 then
		return nil, fail(name .. " has no house to swap")
	end
	chooseSwaps(V, L, false)
	deriveChanges(V, L)
	local before, after = V.ruleReport(village, {}), V.ruleReport(village, L.moved)
	if after.startsTooClose > before.startsTooClose or after.sitesTooClose > before.sitesTooClose then
		chooseSwaps(V, L, true)
		deriveChanges(V, L)
		after = V.ruleReport(village, L.moved)
	end
	local report: any = {
		ok = true,
		houses = #L.houses,
		swapped = #L.swaps,
		stone = L.stone,
		misfits = L.misfits,
		kept = L.kept,
		problems = L.problems,
		buildings = {},
		kinds = {},
		lootMoved = #L.movers,
		plantsStored = #L.storedPlants,
		thingsStored = #L.stored - #L.swaps,
		voxels = L.voxels,
		rulesBefore = before,
		rulesAfter = after,
		newInstances = 0,
	}
	for _, house in L.swaps do
		local swap = house.swap
		local id = swap.kind.wood
		report.kinds[id] = (report.kinds[id] or 0) + 1
		report.newInstances += wood.count(id)
		table.insert(report.buildings, {
			model = house.name,
			kit = house.kit,
			role = house.role,
			wood = id,
			doorFrom = house.doorFrom,
			doorOnDoor = swap.doorOnDoor,
			loot = #house.loot,
			x = swap.rect.x,
			z = swap.rect.z,
			yaw = swap.rect.yaw,
		})
	end
	report.undoMB = (#L.movers * 5 + #L.stored + #L.storedPlants) * V.BYTES_PER_INSTANCE / 1000000
		+ #L.runs * 4e-5
	report.estimatedMB = report.newInstances * V.BYTES_PER_INSTANCE / 1000000 + report.undoMB
	if #L.swaps == 0 then
		report.ok, report.error = false, "no house can be swapped, see misfits"
	end
	return L, report
end

-- ---------------------------------------------------------------------------------------------- build and clear

local function newHouses(village)
	local out, buildings = {}, village:FindFirstChild("Buildings")
	for _, model in if buildings then buildings:GetChildren() else {} do
		if model:GetAttribute(MARK) ~= nil then
			table.insert(out, model)
		end
	end
	return out
end

local function removeNew(village)
	local count = 0
	for _, model in newHouses(village) do
		count += 1 + #model:GetDescendants()
		model:Destroy()
	end
	return count
end

local function construct(L)
	local out = Instance.new("Folder")
	out.Name = "WoodSwap"
	for _, house in L.swaps do
		local model = L.wood.assemble(house.swap.kind.wood, house.swap.frame)
		model.Name = (string.match(house.name, "^(%w+)_") or "b") .. "_" .. house.swap.kind.kit
		model:SetAttribute("Role", house.role)
		model:SetAttribute(MARK, house.name)
		model.Parent = out
	end
	return out
end

local function buildLocked(name, opts)
	local villages, V = villagesTool()
	local L, report = prepare(V, name, opts)
	if L == nil or not report.ok then
		return report
	end
	local before = villages.size()
	report.sizeBefore = before
	if before.ok and before.total + report.estimatedMB >= V.HARD_STOP_MB then
		return fail(
			string.format(
				"refused: %.1f MB and about %.1f MB more, the hard stop is %d MB",
				before.total,
				report.estimatedMB,
				V.HARD_STOP_MB
			)
		)
	end
	if not before.ok then
		table.insert(report.problems, "the size limit was not checked: " .. before.error)
	end
	-- The library is needed for the assembly only. One that was there before belongs to vr_villages and stays.
	local hadLibrary = ServerStorage:FindFirstChild(V.WOOD_LIB) ~= nil
	if not hadLibrary then
		local prepared = L.wood.prepare()
		if not prepared.ok then
			return fail("wooden houses: " .. prepared.error)
		end
	end
	local made, out = pcall(construct, L)
	if not hadLibrary then
		L.wood.clear()
	end
	if not made then
		return fail(tostring(out))
	end
	-- Now the real size of the new things is known, still before the first change.
	local measured, newMB = V.megabytes(out)
	if not measured or not before.ok then
		out:Destroy()
		return fail("refused: the size cannot be measured, so the hard stop cannot be checked")
	end
	do
		report.newMB = newMB
		local total = before.total + newMB + report.undoMB
		if total >= V.HARD_STOP_MB then
			out:Destroy()
			return fail(
				string.format(
					"refused: the map would measure %.1f MB, the hard stop is %d MB",
					total,
					V.HARD_STOP_MB
				)
			)
		end
	end
	local record = V.writeRecord(L, L.runs)
	if record == nil then
		out:Destroy()
		return fail(name .. ' got a record in the meantime: clear("' .. name .. '") first')
	end
	local function containers()
		local set, count = {}, 0
		for _, point in V.pointsOf("LootContainer") do
			set[point.inst] = true
			count += 1
		end
		return set, count
	end
	local containersBefore, countBefore = containers()
	local ok, message = pcall(function()
		V.store(record, L.storedPlants, "plant")
		V.store(record, L.stored, "other")
		local buildings = L.village:FindFirstChild("Buildings")
		for _, model in out:GetChildren() do
			model.Parent = buildings
			V.breathe()
		end
		for _, mover in L.movers do
			if mover.inst:IsA("Model") then
				mover.inst:PivotTo(mover.shift * mover.inst:GetPivot())
			else
				mover.inst.CFrame = mover.shift * mover.inst.CFrame
			end
		end
		for _, run in L.runs do
			V.swapRun(run, run[5], run[6])
		end
		-- The same loot containers must be in the world afterwards: none stored away, none new.
		local containersAfter, countAfter = containers()
		local same = countAfter == countBefore
		for inst in containersBefore do
			same = same and containersAfter[inst] == true
		end
		if not same then
			error("the loot containers differ after the swap")
		end
	end)
	out:Destroy()
	if not ok then
		local restored, undone = pcall(V.restore, name, { store = V.SWAP_STORE, remove = removeNew })
		if not restored then
			return fail("NOT rolled back (" .. tostring(undone) .. "): " .. tostring(message))
		elseif not undone.ok then
			return fail("NOT rolled back (" .. tostring(undone.error) .. "): " .. tostring(message))
		end
		return fail("rolled back: " .. tostring(message))
	end
	record:SetAttribute("State", "done")
	report.sizeAfter = villages.size()
	if report.sizeAfter.ok and report.sizeAfter.total >= V.HARD_STOP_MB then
		table.insert(report.problems, string.format("the map now measures %.1f MB", report.sizeAfter.total))
	end
	return report
end

local function clearLocked(name)
	local _, V = villagesTool()
	if V.crownRefusal(name) then
		return fail(V.crownRefusal(name))
	elseif V.recordOf(name) then
		return fail(
			name
				.. " was rebuilt with vr_villages.luau after the swap: clear it there first, then clear the swap"
		)
	end
	if V.recordOf(name, V.SWAP_STORE) == nil then
		local root = workspace:FindFirstChild(V.ROOT)
		local village = root and root:FindFirstChild(name)
		if village and #newHouses(village) > 0 then
			return fail(name .. " has swapped houses but no record: nothing was changed")
		end
	end
	return V.restore(name, { store = V.SWAP_STORE, remove = removeNew })
end

-- ---------------------------------------------------------------------------------------------- public functions

-- work(villages, shared) with every error as a result.
local function guarded(work)
	local ok, result = pcall(function()
		local villages, V = villagesTool()
		local problem = V.guardRun()
		return if problem then fail(problem) else work(villages, V)
	end)
	return if ok then result else fail(tostring(result))
end

function M.plan(name, opts)
	return guarded(function(_, V)
		local _, report = prepare(V, name, opts)
		return report
	end)
end

function M.build(name, opts)
	return guarded(function(_, V)
		return V.withLock(buildLocked, name, opts)
	end)
end

function M.clear(name)
	return guarded(function(_, V)
		if not PLACES[name] then
			return fail("unknown settlement " .. tostring(name))
		end
		return V.withLock(clearLocked, name)
	end)
end

function M.size()
	return guarded(function(villages)
		return villages.size()
	end)
end

return M
