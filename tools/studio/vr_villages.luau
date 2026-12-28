--[[
	Eldoria - rebuilds a village of the combined place "Vier Reiche" after its approved settlement plan (Studio tool, NOT
	shipped, not mapped in any project file). First village: Aehrenfeld as the church village of settlement_plans.py.

	  local V = require(game.ServerStorage._VR_Tools.Villages)
	  V.plan("village_aehrenfeld")     dry pass and report; writes nothing
	  V.build("village_aehrenfeld")    refused while a record of an earlier build exists
	  V.clear("village_aehrenfeld")    puts everything back, also after an interrupted build

	DATA    opts.data or ServerStorage._VR_Tools.SettlementData = tools/studio/vr_settlement_data.luau (generated).
	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only, deterministic, no random numbers.

	FRAME   The plan is turned (never mirrored) around the centre so that its entry lies where the real road crosses the
	entry radius. Buildings of the place builder have their front at local +Z; "Foundation" gives their frame and size.

	BUILDINGS  Originals of the village are moved first, the rest are clones of human buildings of workspace.VierReiche.
	A slot takes its own kit; without one (church, parsonage, tithe barn, huts) the largest kit that fits stands in. The
	door goes to the door point of the plan. Where the door is off centre and the shift would hit a neighbour, the
	building stays centred and gets a footpath to its real door. Originals without a slot are stored until clear().
	Loot markers, props and effects within reach move with their building; camps too, then to the next free spot.

	WOOD    ServerStorage._VR_Tools.WoodHouses = tools/studio/vr_woodhouses.luau (its header lists what else to mount), or
	opts.wood = false for a village without wooden houses. Log, cottage and hut slots and most stone slots get wooden houses
	where they fit; every third stone slot stays stone; house-f stands in log slots only. An original whose slot went to a
	wooden house is stored; its loot markers go to the chest spot inside that house, its camps in front of it. The hay of
	the plan comes from the same kit. The library ServerStorage.VR_WoodLib is made by build() and removed by clear().

	OUTPUT  workspace.VierReiche.<name>.Kirchdorf (clones, fences, churchyard wall): no markers and no tags but EldoriaOpenable on
	the doors and shutters of the wooden houses, which are assembled and never go through stripClone. Everything needed for
	clear() is in ServerStorage.VR_Villages.<name> and is complete before the first change. The terrain keeps its shape:
	only materials of recorded voxels change.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")

local ROOT, STORE, OUT = "VierReiche", "VR_Villages", "Kirchdorf"
local AMBIENCE = "Ambiente_VierReiche"
local SURROUND = "Umgebung_"
local LOCK = "VR_VillagesLock"
local SWAP_STORE = "VR_WoodSwap" -- records of vr_woodswap.luau, which uses M.shared
local CROWN_STORE, CROWN_LIB = "VR_CrownSwap", "VR_CrownLib" -- the same for vr_crownswap.luau
local WOOD_LIB, WOOD_SOURCE = "VR_WoodLib", "KitWoodhouse1" -- names of vr_woodhouses.luau

-- road: the last pieces of the real road in vr_landscape.ROADS, from the village outwards.
local PLACES = {
	village_aehrenfeld = {
		x = 595,
		z = 4629,
		road = { width = 28, points = { 545, 4408, 500, 4250, 375, 4125 } },
	},
}

local MIN_SHARE = 0.9 -- of the planned buildings
local MANDATORY = { church = "church", inn = "inn" } -- roles
local HARD_STOP_MB = 99 -- the place limit is 100 MB; the map already measures 96
local BYTES_PER_INSTANCE = 55 -- measured in vr_landscape
local SITE_SPACING, SAFE_RADIUS = 180, 220 -- same as in src/server/RealmPlan.luau
local EAVES = 2.2 -- the foundation is this much smaller than the footprint
local FIT = 0.5 -- tolerance when a kit is compared with a slot
local MAX_SPREAD = 3 -- largest height difference of the ground under a building
local CELL = 4
local STORE_TEXT = 100000 -- characters per StringValue (the engine allows 200,000)

local MAT = Enum.Material
local LANE_MATERIAL = {
	strasse = MAT.Cobblestone,
	bridge = MAT.Cobblestone, -- no stream is dug: the street simply goes on
	gasse = MAT.Ground,
	weg = MAT.Ground,
	fuss = MAT.Mud,
}
local LANE_RANK = { fuss = 3, weg = 4, gasse = 5, bridge = 6, strasse = 6 }
local OLD_GROUND = { [MAT.Ground] = true, [MAT.Mud] = true, [MAT.Cobblestone] = true }
local NOT_SOLID = { [MAT.Air] = true, [MAT.Water] = true, [MAT.CrackedLava] = true }

local PROP_KITS = {
	well = "env-hum-village-well",
	stall = "env-mod-hum-stall-base",
	cart = "env-hum-village-handcart",
	woodpile = "env-hum-village-woodpile",
	barrel = "env-mod-hum-barrel",
	trough = "env-hum-village-trough",
	haystack = "env-hum-village-haystack",
	haybale = "env-hum-village-hay-bale",
	block = "env-hum-village-chopping-block",
	sacks = "env-hum-village-sack-pile",
	crate = "env-mod-hum-crate-stack",
	rock = "env-greenvale-rock-a",
}

-- Slots for wooden houses; the plan has its own kits for the rest (long house, farm, landmarks).
local WOOD_SLOTS = { h_log = true, h_cottage = true, h_stone = true, h_hut = true }
local KEEP_STONE = 3 -- every third stone slot keeps its stone house
local FISHER_HUT, MAX_FISHER_HUTS = "house-f", 3 -- on stilts and deep: log slots only
local MARKER_HEIGHT = 1 -- of a loot marker above its floor

local MARKER_TAGS = { "LootContainer", "EnemyCamp", "RunStart", "SpawnZone", "ExtractionPoint" }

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

local function byName(a, b)
	return a.Name < b.Name
end

local function sortedChildren(inst)
	local list = if inst then inst:GetChildren() else {}
	table.sort(list, byName)
	return list
end

local function numbers(text)
	local out = {}
	for _, item in string.split(text, ",") do
		table.insert(out, tonumber(item))
	end
	return out
end

local function kitOf(inst)
	return string.match(inst.Name, "^%w+_(.+)$") -- "b01_env-hum-log-house", "p003_env-mod-hum-barrel"
end

local function horizontalHalf(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

local function eachPart(inst, visit)
	if inst:IsA("BasePart") then
		visit(inst)
	end
	for _, child in inst:GetDescendants() do
		if child:IsA("BasePart") then
			visit(child)
		end
	end
end

-- Axis-parallel box x0, x1, z0, z1 of all parts, or nil.
local function bounds(inst)
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	eachPart(inst, function(part)
		local p, hx, hz = part.CFrame.Position, horizontalHalf(part)
		x0, x1 = math.min(x0, p.X - hx), math.max(x1, p.X + hx)
		z0, z1 = math.min(z0, p.Z - hz), math.max(z1, p.Z + hz)
	end)
	if x1 < x0 then
		return nil
	end
	return x0, x1, z0, z1
end

local function yawOf(cf)
	local axis = cf.ZVector
	return math.deg(math.atan2(axis.X, axis.Z))
end

local function newRect(x, z, yaw, w, d)
	local a = math.rad(yaw)
	return { x = x, z = z, yaw = yaw, w = w, d = d, c = math.cos(a), s = math.sin(a) }
end

local function toLocal(rect, x, z)
	local dx, dz = x - rect.x, z - rect.z
	return dx * rect.c - dz * rect.s, dx * rect.s + dz * rect.c
end

local function toWorld(rect, lx, lz)
	return rect.x + lx * rect.c + lz * rect.s, rect.z - lx * rect.s + lz * rect.c
end

local function rectDistance(rect, x, z)
	local lx, lz = toLocal(rect, x, z)
	local dx, dz = math.max(math.abs(lx) - rect.w / 2, 0), math.max(math.abs(lz) - rect.d / 2, 0)
	return math.sqrt(dx * dx + dz * dz)
end

local function rectsOverlap(a, b, gap)
	for _, axis in { { a.c, -a.s }, { a.s, a.c }, { b.c, -b.s }, { b.s, b.c } } do
		local function reach(r)
			return r.w / 2 * math.abs(axis[1] * r.c - axis[2] * r.s)
				+ r.d / 2 * math.abs(axis[1] * r.s + axis[2] * r.c)
		end
		if math.abs((b.x - a.x) * axis[1] + (b.z - a.z) * axis[2]) >= reach(a) + reach(b) + gap then
			return false
		end
	end
	return true
end

local function segmentDistance(ax, az, bx, bz, x, z)
	local dx, dz = bx - ax, bz - az
	local len2 = dx * dx + dz * dz
	local t = if len2 > 0 then math.clamp(((x - ax) * dx + (z - az) * dz) / len2, 0, 1) else 0
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

-- visit(x, z) every step studs along a flat list of points
local function alongLine(points, step, visit)
	for i = 1, #points - 3, 2 do
		local ax, az, bx, bz = points[i], points[i + 1], points[i + 2], points[i + 3]
		local n = math.max(1, math.ceil(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) / step))
		for k = 0, n do
			visit(ax + (bx - ax) * k / n, az + (bz - az) * k / n)
		end
	end
end

local function inPolygon(points, x, z)
	local inside, n = false, #points
	local jx, jz = points[n - 1], points[n]
	for i = 1, n - 1, 2 do
		local ix, iz = points[i], points[i + 1]
		if (iz > z) ~= (jz > z) and x < (jx - ix) * (z - iz) / (jz - iz) + ix then
			inside = not inside
		end
		jx, jz = ix, iz
	end
	return inside
end

local terrainParams
-- Height and material of dry ground, or nil (no terrain, water, lava).
local function groundY(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = false
	end
	local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
	if hit == nil or hit.Material == MAT.Water or hit.Material == MAT.CrackedLava then
		return nil
	end
	return hit.Position.Y, hit.Material
end

-- Lowest and highest dry ground below a rectangle, or nil when a point is wet or missing.
local function groundRange(rect)
	local low, high = math.huge, -math.huge
	for i = -2, 2 do
		for k = -2, 2 do
			local y = groundY(toWorld(rect, i / 4 * rect.w, k / 4 * rect.d))
			if y == nil then
				return nil
			end
			low, high = math.min(low, y), math.max(high, y)
		end
	end
	return low, high
end

-- ---------------------------------------------------------------------------------------------- plan data

local function parse(site, data)
	local ex, ey = data.entry[1], data.entry[2]
	local reach = math.sqrt(ex * ex + ey * ey)
	-- Where the real road comes in: its innermost crossing of the entry radius.
	local px, pz
	local p = site.road.points
	for i = 1, #p - 3, 2 do
		local ax, az, bx, bz = p[i] - site.x, p[i + 1] - site.z, p[i + 2] - site.x, p[i + 3] - site.z
		local dx, dz = bx - ax, bz - az
		local a, b, c = dx * dx + dz * dz, 2 * (ax * dx + az * dz), ax * ax + az * az - reach * reach
		local root = b * b - 4 * a * c
		local t = if root >= 0 then (-b + math.sqrt(root)) / (2 * a) else -1
		if t >= 0 and t <= 1 then
			px, pz = ax + dx * t, az + dz * t
			break
		end
	end
	if px == nil then
		return nil, "the road does not cross the entry radius"
	end
	-- Plan x east, y north = world +X, -Z; then one turn that brings the entry onto the road.
	local turn = math.deg(math.atan2(-pz, px) - math.atan2(ey, ex)) % 360
	local c, s = math.cos(math.rad(turn)), math.sin(math.rad(turn))
	local function world(x, y)
		return site.x + x * c - y * s, site.z - (x * s + y * c)
	end
	local function points(text)
		local list = numbers(text)
		for i = 1, #list - 1, 2 do
			list[i], list[i + 1] = world(list[i], list[i + 1])
		end
		return list
	end
	local function rect(x, y, w, d, rot)
		local wx, wz = world(tonumber(x), tonumber(y))
		return newRect(wx, wz, (tonumber(rot) + turn) % 360, tonumber(w), tonumber(d))
	end
	local out = { turn = turn, entry = { site.x + px, site.z + pz }, radius = data.radius }
	out.slots, out.lanes, out.plazas, out.walls, out.areas, out.props = {}, {}, {}, {}, {}, {}
	for _, row in data.buildings do
		local f = string.split(row, "|")
		local slot =
			{ id = f[1], key = f[2], kit = f[3], role = f[4], rect = rect(f[7], f[8], f[5], f[6], f[9]) }
		slot.doorX, slot.doorZ = world(tonumber(f[10]), tonumber(f[11]))
		table.insert(out.slots, slot)
	end
	for _, row in data.lanes do
		local f = string.split(row, "|")
		local lane = { id = f[1], kind = f[2], width = tonumber(f[3]), points = points(f[4]), samples = {} }
		alongLine(lane.points, 2, function(x, z)
			table.insert(lane.samples, { x, z })
		end)
		table.insert(out.lanes, lane)
	end
	for _, row in data.plazas do
		table.insert(out.plazas, points(string.split(row, "|")[2]))
	end
	for _, row in data.walls do
		local f = string.split(row, "|")
		table.insert(out.walls, { thickness = tonumber(f[2]), points = points(f[3]) })
	end
	for _, row in data.areas do
		local f = string.split(row, "|")
		table.insert(
			out.areas,
			{ kind = f[1], fence = f[2] == "1", rect = rect(f[3], f[4], f[5], f[6], f[7]) }
		)
	end
	for _, row in data.props do
		local f = string.split(row, "|")
		table.insert(out.props, { key = f[1], rect = rect(f[2], f[3], f[4], f[5], f[6]) })
	end
	return out, nil
end

-- ---------------------------------------------------------------------------------------------- the place as it is

-- Centre of the doorway on the face dir (1: +Z, -1: -Z), from rays against the collision model, or nil. Same test as in
-- the place builder.
local function doorway(collision, frame, w, d, floor, dir)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { collision }
	local best, first, count = nil, nil, 0
	local function close(last)
		if first and count >= 3 and (best == nil or count > best.count) then
			best = { x = (first + last) / 2, count = count }
		end
		first, count = nil, 0
	end
	local inward = frame:VectorToWorldSpace(Vector3.new(0, 0, -dir * 10))
	for x = -w / 2 + 2, w / 2 - 2 do
		local open = true
		for _, y in { 1, 2.5, 4.5, 6 } do
			if workspace:Raycast(frame * Vector3.new(x, floor + y, dir * (d / 2 + 3)), inward, params) then
				open = false
				break
			end
		end
		if open then
			first = first or x
			count += 1
		else
			close(x - 1)
		end
	end
	close(w / 2 - 2)
	return if best and best.count < w * 0.5 then best.x else nil
end

-- Frame, size and door of a building of the place builder, or nil when it has no foundation.
local function readBuilding(model)
	local foundation = model:FindFirstChild("Foundation")
	if foundation == nil or not foundation:IsA("BasePart") then
		return nil
	end
	local cf, size = foundation.CFrame, foundation.Size
	local position = cf.Position
	local w, d = size.X + EAVES, size.Z + EAVES
	local out = { model = model, kit = kitOf(model), role = model:GetAttribute("Role"), side = 1, door = 0 }
	out.rect = newRect(position.X, position.Z, yawOf(cf), w, d)
	out.block = foundation
	local sign = nil
	for _, name in { "DoorBeam", "Step", "Ramp" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			sign = cf:PointToObjectSpace(part.CFrame.Position)
			break
		end
	end
	if sign then
		out.door, out.side, out.doorFrom = sign.X, if sign.Z < 0 then -1 else 1, "part"
		return out
	end
	local collision = model:FindFirstChild("Collision")
	if collision then
		local frame = CFrame.new(position) * CFrame.Angles(0, math.rad(out.rect.yaw), 0)
		local floor = size.Y / 2 + 1.95 -- the walkable house: its foundation ends 1.95 below the floor
		for _, dir in { 1, -1 } do
			local x = doorway(collision, frame, w, d, floor, dir)
			if x then
				out.door, out.side, out.doorFrom = x, dir, "rays"
				return out
			end
		end
	end
	out.doorFrom = "assumed"
	return out
end

local function isHumanKit(kit)
	if kit == nil or string.find(kit, "burnt") or string.find(kit, "ruin") then
		return false
	end
	return string.sub(kit, 1, 8) == "env-hum-"
		or string.sub(kit, 1, 16) == "placeholder-hum-"
		or kit == "env-greenvale-house-walkable"
		or kit == "env-greenvale-willowmill"
end

-- The first building of every human kit, the first model of every prop kit and one fence; own village first.
local function readDonors(root, own)
	local donors = { buildings = {}, kits = {}, props = {}, fence = nil }
	local places = sortedChildren(root)
	table.insert(places, 1, own)
	for _, place in places do
		for _, model in sortedChildren(place:FindFirstChild("Buildings")) do
			local kit = kitOf(model)
			if isHumanKit(kit) and donors.buildings[kit] == nil then
				local building = readBuilding(model)
				if building then
					donors.buildings[kit] = building
					table.insert(donors.kits, kit)
				end
			end
		end
		for _, folder in { "Props", "Debris" } do
			for _, model in sortedChildren(place:FindFirstChild(folder)) do
				local kit = kitOf(model)
				if kit and donors.props[kit] == nil then
					donors.props[kit] = model
				end
			end
		end
		local yard = place:FindFirstChild("Yard")
		donors.fence = donors.fence or (yard and yard:FindFirstChild("Fence"))
		breathe()
	end
	table.sort(donors.kits)
	return donors
end

-- Parts of other places and landmarks inside the circle: { x0, x1, z0, z1, name }.
local function readForeign(site, name, radius)
	local out = {}
	local function read(top, inst)
		eachPart(inst, function(part)
			breathe()
			local p, hx, hz = part.CFrame.Position, horizontalHalf(part)
			if
				math.max(hx, hz) < 256
				and (p.X - site.x) ^ 2 + (p.Z - site.z) ^ 2 < (radius + math.max(hx, hz)) ^ 2
			then
				table.insert(out, { rect = newRect(p.X, p.Z, 0, 2 * hx, 2 * hz), name = top })
			end
		end)
	end
	for _, root in workspace:GetChildren() do
		if root.Name == ROOT then
			for _, child in root:GetChildren() do
				if
					child.Name ~= name
					and child.Name ~= SURROUND .. name
					and string.sub(child.Name, 1, 7) ~= "forest_"
				then
					read(child.Name, child)
				end
			end
		elseif
			string.sub(root.Name, 1, 10) == ROOT
			and root.Name ~= "VierReiche_Natur"
			and root.Name ~= "VierReiche_Kulisse"
		then
			read(root.Name, root)
		end
	end
	return out
end

-- visit(inst, x, z, pad, whole): whole = nothing may cross it (fields, fences, debris). Everything loose that may stand in the way - woods, ambience plants, yards around the village.
local function eachPlant(name, visit)
	local function walk(inst, top, whole)
		breathe()
		if not top and (inst:IsA("Model") or inst:IsA("BasePart")) then
			local x0, x1, z0, z1 = bounds(inst)
			if x0 then
				visit(inst, (x0 + x1) / 2, (z0 + z1) / 2, math.max(x1 - x0, z1 - z0) / 2, whole)
			end
		else
			for _, child in inst:GetChildren() do
				walk(child, false, whole)
			end
		end
	end
	local nature = workspace:FindFirstChild("VierReiche_Natur")
	for _, folder in if nature then nature:GetChildren() else {} do
		if string.sub(folder.Name, -6) ~= "_Pfade" then
			walk(folder, true, false)
		end
	end
	local root = workspace:FindFirstChild(ROOT)
	for _, child in root:GetChildren() do
		if string.sub(child.Name, 1, 7) == "forest_" then
			walk(child, true, false)
		end
	end
	local around = root:FindFirstChild(SURROUND .. name)
	for _, folder in { "Yard", "Debris", "Plants" } do
		local found = around and around:FindFirstChild(folder)
		if found then
			walk(found, true, folder ~= "Plants")
		end
	end
	local ambience = workspace:FindFirstChild(AMBIENCE)
	for _, area in if ambience then ambience:GetChildren() else {} do
		for _, inst in area:GetChildren() do
			if inst:FindFirstChildWhichIsA("ParticleEmitter") == nil then -- the effect boxes stay
				walk(inst, false, false)
			end
		end
	end
end

-- ---------------------------------------------------------------------------------------------- camps and starts

local function pointsOf(tag)
	local out = {}
	for _, inst in CollectionService:GetTagged(tag) do
		if inst:IsDescendantOf(workspace) and (inst:IsA("BasePart") or inst:IsA("Model")) then
			local p = if inst:IsA("BasePart") then inst.CFrame.Position else inst:GetPivot().Position
			table.insert(out, { inst = inst, x = p.X, z = p.Z })
		end
	end
	return out
end

-- Counts broken rules of RealmPlan around the village. moved: marker -> { x, z }.
local function ruleReport(village, moved)
	local starts, sites, order = {}, {}, {}
	for _, tag in { "RunStart", "SpawnZone" } do
		for _, point in pointsOf(tag) do
			table.insert(starts, point)
		end
	end
	for _, tag in { "EnemyCamp", "LootContainer" } do
		for index, point in pointsOf(tag) do
			local to = moved[point.inst]
			local id = point.inst:GetAttribute("GuardSite") or tag .. index
			if sites[id] == nil then
				sites[id] = { own = false }
				table.insert(order, id)
			end
			sites[id].own = sites[id].own or point.inst:IsDescendantOf(village)
			table.insert(sites[id], if to then { x = to[1], z = to[2] } else point)
		end
	end
	local out = { startsTooClose = 0, sitesTooClose = 0, nearestStart = math.huge, nearestSite = math.huge }
	local function nearest(a, b)
		local best = math.huge
		for _, p in a do
			if type(p) == "table" then
				for _, q in b do
					if type(q) == "table" then
						best = math.min(best, math.sqrt((p.x - q.x) ^ 2 + (p.z - q.z) ^ 2))
					end
				end
			end
		end
		return best
	end
	for index, id in order do
		if sites[id].own then
			for _, start in starts do
				local distance = nearest(sites[id], { start })
				out.nearestStart = math.min(out.nearestStart, distance)
				out.startsTooClose += if distance < SAFE_RADIUS then 1 else 0
			end
			for other, otherId in order do
				if other > index or (other ~= index and not sites[otherId].own) then
					local distance = nearest(sites[id], sites[otherId])
					out.nearestSite = math.min(out.nearestSite, distance)
					out.sitesTooClose += if distance < SITE_SPACING then 1 else 0
				end
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------------------------------------- layout

-- The place of a building of size w x d in a slot; centred: the middle of the front, not the door, is on the door point.
local function seat(slot, building, w, d, centred)
	local side = building.side
	local yaw = (slot.rect.yaw + (if side < 0 then 180 else 0)) % 360
	local rect = newRect(slot.doorX, slot.doorZ, yaw, w, d)
	local offset = if centred then 0 else building.door
	rect.x, rect.z = toWorld(rect, -offset, -side * d / 2)
	return rect
end

local function overlapsLane(rect, lanes, gap, own)
	for _, lane in lanes do
		if lane.id ~= own then
			local reach = lane.width / 2 + gap
			for _, p in lane.samples do
				if rectDistance(rect, p[1], p[2]) < reach then
					return lane.id
				end
			end
		end
	end
	return nil
end

local function overlapsRoad(site, rect, gap)
	local hit = false
	alongLine(site.road.points, 2, function(x, z)
		hit = hit or rectDistance(rect, x, z) < site.road.width / 2 + gap
	end)
	return hit
end

local function corners(rect)
	local out = {}
	for _, corner in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 }, { 0, 0 } } do
		local x, z = toWorld(rect, corner[1] * rect.w / 2, corner[2] * rect.d / 2)
		table.insert(out, { x, z })
	end
	return out
end

local function makeLayout(name, opts)
	local site = PLACES[name]
	if site == nil then
		return nil, "unknown village " .. tostring(name)
	end
	local root = workspace:FindFirstChild(ROOT)
	local village = root and root:FindFirstChild(name)
	if village == nil then
		return nil, "workspace." .. ROOT .. "." .. name .. " is missing"
	end
	local tools = ServerStorage:FindFirstChild("_VR_Tools")
	local module = tools and tools:FindFirstChild("SettlementData")
	local data = opts and opts.data or (module and (require :: any)(module))
	if data == nil or data[name] == nil then
		return nil,
			"pass opts.data or mount vr_settlement_data.luau as ServerStorage._VR_Tools.SettlementData"
	end
	local plan, reason = parse(site, data[name])
	if plan == nil then
		return nil, reason
	end
	local wood = opts and opts.wood
	if wood == nil then
		local mounted = tools and tools:FindFirstChild("WoodHouses")
		if mounted == nil then
			return nil,
				"mount vr_woodhouses.luau as ServerStorage._VR_Tools.WoodHouses or pass opts.wood = false"
		end
		wood = (require :: any)(mounted)
	end
	if wood then
		local checked = wood.check()
		if not checked.ok then
			return nil, "wooden houses: " .. checked.error
		end
	end
	local L: any = { name = name, site = site, plan = plan, village = village, problems = {}, unplaced = {} }
	L.placed, L.extraLanes, L.moved, L.replaced = {}, {}, {}, {}
	L.wood = wood or nil
	local donors = readDonors(root, village)
	L.donors = donors
	local foreign = readForeign(site, name, plan.radius + 10)

	-- Originals
	local originals, pool = {}, {}
	for _, model in sortedChildren(village:FindFirstChild("Buildings")) do
		local building = readBuilding(model)
		if building and building.kit then
			building.original = true
			table.insert(originals, building)
			pool[building.kit] = pool[building.kit] or {}
			table.insert(pool[building.kit], building)
		else
			table.insert(L.problems, model.Name .. " has no foundation and is stored, not moved")
		end
	end

	-- Slots that cannot be used at all
	local slots = {}
	for _, slot in plan.slots do
		local why = nil
		if overlapsRoad(site, slot.rect, 0) then
			why = "on the road"
		else
			local low, high = groundRange(slot.rect)
			if low == nil then
				why = "wet or without ground"
			elseif high - low > MAX_SPREAD then
				why = string.format("ground differs by %.1f studs", high - low)
			end
		end
		for _, box in foreign do
			if why == nil and rectsOverlap(slot.rect, box.rect, 0) then
				why = "occupied by " .. box.name
			end
		end
		if why then
			L.unplaced[slot.id] = slot.key .. ": " .. why
		else
			table.insert(slots, slot)
		end
	end

	local churchyard = {}
	for _, wall in plan.walls do
		for i = 1, #wall.points - 3, 2 do
			local ax, az, bx, bz = table.unpack(wall.points, i, i + 3)
			local length = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2)
			local yaw = math.deg(math.atan2(bx - ax, bz - az))
			table.insert(churchyard, newRect((ax + bx) / 2, (az + bz) / 2, yaw, wall.thickness, length))
		end
	end
	L.churchyard = churchyard

	-- May this rectangle stand in the slot although it is not the planned one?
	local function clear(rect, slot)
		for _, p in corners(rect) do
			if (p[1] - site.x) ^ 2 + (p[2] - site.z) ^ 2 > plan.radius ^ 2 then
				return false
			end
			for _, plaza in plan.plazas do
				if inPolygon(plaza, p[1], p[2]) then
					return false
				end
			end
		end
		for _, other in slots do
			local taken = if L.placed[other.id] then L.placed[other.id].rect else other.rect
			if other ~= slot and rectsOverlap(rect, taken, 1) then
				return false
			end
		end
		for _, wall in churchyard do
			if rectsOverlap(rect, wall, 1) then
				return false
			end
		end
		for _, box in foreign do
			if rectsOverlap(rect, box.rect, 0) then
				return false
			end
		end
		return not overlapsRoad(site, rect, 0)
			and overlapsLane(rect, plan.lanes, 0, "spur_" .. slot.id) == nil
	end

	-- The planned kit is at least as wide as its slot (the wheel of the mill stands beside the foundation). The depth is
	-- always the real one, so that the door and not the planned edge is on the door point.
	local function sizeIn(building, slot)
		if building.kit == slot.kit then
			return math.max(building.rect.w, slot.rect.w), building.rect.d
		end
		return building.rect.w, building.rect.d
	end
	local function fitsSlot(building, slot)
		local w, d = sizeIn(building, slot)
		return w <= slot.rect.w + FIT and d <= slot.rect.d + FIT
	end
	-- Rectangle in the slot or nil; the door on the door point when there is room for the shift.
	local function tryPlace(building, slot)
		local w, d = sizeIn(building, slot)
		if math.abs(building.door) > 0.25 then
			local shifted = seat(slot, building, w, d, false)
			if clear(shifted, slot) then
				return shifted, false
			end
		end
		local centred = seat(slot, building, w, d, true)
		if fitsSlot(building, slot) or clear(centred, slot) then
			return centred, math.abs(building.door) > 0.25
		end
		return nil, false
	end
	local function commit(slot, building, original)
		local rect, offset = tryPlace(building, slot)
		if rect == nil then
			return false
		end
		local front = building.front or rect.d / 2
		local doorX, doorZ = toWorld(rect, building.door, building.side * front)
		L.placed[slot.id] = {
			slot = slot,
			building = building,
			original = original,
			rect = rect,
			standin = building.kit ~= slot.kit,
			doorError = math.sqrt((doorX - slot.doorX) ^ 2 + (doorZ - slot.doorZ) ^ 2),
		}
		if original then
			local list = pool[building.kit]
			table.remove(list, table.find(list, building))
			building.slot = slot
		end
		if offset then
			local outX, outZ = toWorld(rect, building.door, building.side * (rect.d / 2 + 5))
			local toX, toZ = toWorld(rect, 0, building.side * (rect.d / 2 + 5))
			local lane = { id = "door_" .. slot.id, kind = "fuss", width = 3.2, samples = {} }
			lane.points = { doorX, doorZ, outX, outZ, toX, toZ }
			alongLine(lane.points, 2, function(x, z)
				table.insert(lane.samples, { x, z })
			end)
			table.insert(L.extraLanes, lane)
		end
		return true
	end

	-- The kit for a slot: its own, otherwise the largest that fits.
	local function kitFor(slot)
		if donors.buildings[slot.kit] then
			return slot.kit
		end
		local best, area = nil, 0
		for _, kit in donors.kits do
			local building = donors.buildings[kit]
			local size = building.rect.w * building.rect.d
			if kit ~= "env-greenvale-willowmill" and size > area + 0.01 and fitsSlot(building, slot) then
				best, area = kit, size
			end
		end
		return best
	end

	-- Wooden houses: the least used kind that fits, among equals the one that is farthest from its own kind.
	local woodKinds, woodSlot, stones = {}, {}, 0
	for _, house in if L.wood then L.wood.houses() else {} do
		table.insert(woodKinds, {
			kit = house.asset,
			wood = house.id,
			rect = newRect(0, 0, 0, house.w, house.d),
			door = house.doorX,
			front = house.doorZ,
			side = 1,
			doorFrom = "data",
			used = {},
		})
	end
	for _, slot in slots do
		local keep = false
		if slot.key == "h_stone" then
			keep = stones % KEEP_STONE == 0
			stones += 1
		end
		woodSlot[slot] = #woodKinds > 0 and WOOD_SLOTS[slot.key] == true and not keep
	end
	local function woodFor(slot)
		local best, far = nil, 0
		for _, kind in woodKinds do
			local allowed = kind.wood ~= FISHER_HUT or (slot.key == "h_log" and #kind.used < MAX_FISHER_HUTS)
			local rect = if allowed then tryPlace(kind, slot) else nil
			local low, high = nil, nil
			if rect then
				low, high = groundRange(rect)
			end
			if low and high - low <= MAX_SPREAD then
				local distance = math.huge
				for _, other in kind.used do
					distance = math.min(distance, (other.x - rect.x) ^ 2 + (other.z - rect.z) ^ 2)
				end
				if
					best == nil
					or #kind.used < #best.used
					or (#kind.used == #best.used and distance > far)
				then
					best, far = kind, distance
				end
			end
		end
		return best
	end
	local function commitWood(slot)
		local kind = woodFor(slot)
		if kind and commit(slot, kind, false) then
			table.insert(kind.used, L.placed[slot.id].rect)
			return true
		end
		return false
	end
	-- The original gives its place in the village (markers) to a wooden house.
	local function replace(building, slot)
		building.heir = slot
		L.placed[slot.id].replaces = building
		table.insert(
			L.replaced,
			{ model = building.model.Name, slot = slot.id, kit = L.placed[slot.id].building.kit }
		)
	end

	-- 1. The inn, then the other buildings with loot: as far from each other as the plan allows.
	local lootOf, siteOf = {}, {}
	for _, point in pointsOf("LootContainer") do
		if point.inst:IsDescendantOf(village) then
			for _, building in originals do
				if rectDistance(building.rect, point.x, point.z) < 0.5 then
					lootOf[building] = true
					local guard = point.inst:GetAttribute("GuardSite")
					siteOf[guard or point.inst] = siteOf[guard or point.inst] or building
				end
			end
		end
	end
	local special = { church = true, inn = true, forge = true, mill = true }
	for _, slot in slots do
		if slot.role == "inn" and pool[slot.kit] and pool[slot.kit][1] then
			commit(slot, pool[slot.kit][1], true)
		end
	end
	for _, building in originals do
		if lootOf[building] and building.slot == nil then
			local best, far = nil, -1
			for _, slot in slots do
				if
					L.placed[slot.id] == nil
					and not special[slot.role]
					and slot.key ~= "k_pfarr"
					and (slot.key ~= "k_tithe" or kitFor(slot) == building.kit)
					and (if woodSlot[slot] then woodFor(slot) else tryPlace(building, slot))
				then
					local distance = SITE_SPACING
					for other in lootOf do
						local home = other.slot or other.heir
						if home then
							local rect = L.placed[home.id].rect
							distance = math.min(
								distance,
								math.sqrt((rect.x - slot.rect.x) ^ 2 + (rect.z - slot.rect.z) ^ 2) - 40 -- camps stand outside
							)
						end
					end
					distance += if building.kit == slot.kit then 0.5 else 0
					if distance > far then
						best, far = slot, distance
					end
				end
			end
			if best and woodSlot[best] then
				commitWood(best)
				replace(building, best)
			elseif best then
				commit(best, building, true)
			else
				table.insert(L.problems, building.model.Name .. " holds loot and found no slot")
			end
		end
	end
	-- 2. The landmarks, then every slot whose kit is still there as an original.
	for pass = 1, 2 do
		for _, slot in if pass == 2 then slots else {} do
			if L.placed[slot.id] == nil and woodSlot[slot] then
				commitWood(slot)
				breathe()
			end
		end
		for _, slot in slots do
			local landmark = special[slot.role] or string.sub(slot.key, 1, 2) == "k_"
			-- Between wooden houses the other slots get their planned kit; originals without one are stored.
			local own = landmark or (#woodKinds > 0 and not woodSlot[slot])
			if L.placed[slot.id] == nil and (landmark or pass == 2) then
				local kit = kitFor(slot)
				local list = kit and pool[kit]
				if list and list[1] then
					commit(slot, list[1], true)
				elseif own and kit then
					commit(slot, donors.buildings[kit], false)
				end
			end
		end
		breathe()
	end
	-- 3. Originals that are left take any house slot with enough room around it.
	for _, building in originals do
		if building.slot == nil and building.heir == nil then
			for _, slot in slots do
				if L.placed[slot.id] == nil and commit(slot, building, true) then
					break
				end
			end
		end
		breathe()
	end
	-- 4. Clones for the rest; a slot smaller than every kit takes the smallest one that has room.
	for _, slot in slots do
		if L.placed[slot.id] == nil then
			local kit = kitFor(slot)
			if not (kit and commit(slot, donors.buildings[kit], false)) then
				local list = table.clone(donors.kits)
				table.sort(list, function(a, b)
					local ra, rb = donors.buildings[a].rect, donors.buildings[b].rect
					local sa, sb = ra.w * ra.d, rb.w * rb.d
					return if sa ~= sb then sa < sb else a < b
				end)
				local first = list[1]
				if not (first and commit(slot, donors.buildings[first], false)) then
					L.unplaced[slot.id] = slot.key .. ": no building fits"
				end
			end
		end
		breathe()
	end

	-- Movers: instance, old and new frame on the ground.
	L.movers, L.stored = {}, {}
	local function heightShift(from, to)
		local _, old = groundRange(from)
		local _, new = groundRange(to)
		return if old and new then new - old else 0
	end
	-- The foundation of the building tells where its frame is; other kits than the planned one are centred on it too.
	local function transform(from, to)
		return CFrame.new(to.x, heightShift(from, to), to.z)
			* CFrame.Angles(0, math.rad(to.yaw - from.yaw), 0)
			* CFrame.new(-from.x, 0, -from.z)
	end
	L.transform = transform
	L.rects = {}
	for _, slot in plan.slots do
		local entry = L.placed[slot.id]
		if entry then
			if entry.building.wood then
				local _, high = groundRange(entry.rect)
				entry.frame = CFrame.new(entry.rect.x, high, entry.rect.z)
					* CFrame.Angles(0, math.rad(entry.rect.yaw), 0)
			else
				entry.shift = transform(entry.building.rect, entry.rect)
			end
			table.insert(L.rects, entry.rect)
			if entry.original then
				entry.building.shift = entry.shift
				table.insert(L.movers, { inst = entry.building.model, shift = entry.shift })
			end
		end
	end
	local lanes = table.clone(plan.lanes)
	for _, lane in L.extraLanes do
		table.insert(lanes, lane)
	end
	L.lanes = lanes
	local kept = {}
	for _, building in originals do
		if building.slot then
			kept[building.model] = true
		end
	end
	for _, model in sortedChildren(village:FindFirstChild("Buildings")) do
		if not kept[model] then
			table.insert(L.stored, model)
		end
	end

	local function freeSpot(rect, busy)
		for _, other in L.rects do
			if rectsOverlap(rect, other, 0.5) then
				return false
			end
		end
		for _, other in busy do
			if rectsOverlap(rect, other, 0.2) then
				return false
			end
		end
		for _, wall in churchyard do
			if rectsOverlap(rect, wall, 0.5) then
				return false
			end
		end
		return not overlapsRoad(site, rect, 0)
	end
	local function nearestOriginal(x, z, reach)
		local best, distance = nil, reach
		for _, building in originals do
			local d = rectDistance(building.rect, x, z)
			if d < distance then
				best, distance = building, d
			end
		end
		return best
	end

	-- Props: next to a building they go with it, the others fill the plan, the rest is stored when it is in the way.
	local spare, busy, carried = {}, {}, {}
	L.props = { moved = 0, reused = 0, cloned = 0, kept = 0, stored = 0, skipped = {} }
	local function propRect(model)
		local widest, yaw = 0, 0
		eachPart(model, function(part)
			local size = part.Size
			if size.X * size.Z > widest and part.CFrame.UpVector.Y > 0.99 then
				widest, yaw = size.X * size.Z, yawOf(part.CFrame)
			end
		end)
		local x0, x1, z0, z1 = bounds(model)
		if x0 == nil then
			return nil
		end
		-- Size along its own axes, from the axis-parallel boxes of the turned parts.
		local frame = newRect((x0 + x1) / 2, (z0 + z1) / 2, yaw, 0, 0)
		local lx0, lx1, lz0, lz1 = math.huge, -math.huge, math.huge, -math.huge
		local turn = CFrame.Angles(0, -math.rad(yaw), 0)
		eachPart(model, function(part)
			local lx, lz = toLocal(frame, part.CFrame.Position.X, part.CFrame.Position.Z)
			local hx, hz =
				horizontalHalf({ CFrame = turn * (part.CFrame - part.CFrame.Position), Size = part.Size })
			lx0, lx1, lz0, lz1 =
				math.min(lx0, lx - hx), math.max(lx1, lx + hx), math.min(lz0, lz - hz), math.max(lz1, lz + hz)
		end)
		local x, z = toWorld(frame, (lx0 + lx1) / 2, (lz0 + lz1) / 2)
		return newRect(x, z, yaw, lx1 - lx0, lz1 - lz0)
	end
	local function moveRect(rect, shift, yaw)
		local p = shift * Vector3.new(rect.x, 0, rect.z)
		return newRect(p.X, p.Z, rect.yaw + yaw, rect.w, rect.d)
	end
	local propModels = sortedChildren(village:FindFirstChild("Props"))
	local rectOf = {}
	for _, model in propModels do
		local rect = propRect(model)
		rectOf[model] = rect
		local building = rect and nearestOriginal(rect.x, rect.z, 8)
		local target = building
			and building.slot
			and moveRect(rect, building.shift, L.placed[building.slot.id].rect.yaw - building.rect.yaw)
		if target and freeSpot(target, busy) and not overlapsLane(target, lanes, 0, nil) then
			table.insert(L.movers, { inst = model, shift = building.shift })
			table.insert(busy, target)
			carried[model] = building.shift
			L.props.moved += 1
		elseif rect then
			local kit = kitOf(model) or ""
			spare[kit] = spare[kit] or {}
			table.insert(spare[kit], model)
		end
		breathe()
	end
	-- Hay of the wooden kit with its own footprint, or nil when there is no room for it.
	local hayCarts = 0
	local function hayFor(prop)
		local names, turn = nil, 0
		if prop.key == "haystack" then
			names = { "haystack" }
		elseif prop.key == "haybale" then
			names = { "hay-bales", "hay-bale" }
		elseif prop.key == "cart" then
			hayCarts += 1
			names, turn = if hayCarts % 2 == 1 then { "hay-cart" } else {}, 90 -- the plan has carts lying along x
		end
		for _, id in names or {} do
			local w, d = L.wood.propSize(id)
			local rect = newRect(prop.rect.x, prop.rect.z, (prop.rect.yaw + turn) % 360, w, d)
			local _, high = groundRange(rect)
			if high and freeSpot(rect, busy) and not overlapsLane(rect, lanes, 0, nil) then
				local frame = CFrame.new(rect.x, high, rect.z) * CFrame.Angles(0, math.rad(rect.yaw), 0)
				return { wood = id, frame = frame, rect = rect }
			end
		end
		return nil
	end
	L.propClones = {}
	for _, prop in plan.props do
		local kit = PROP_KITS[prop.key]
		local hay = if L.wood and not (spare[kit] and spare[kit][1]) then hayFor(prop) else nil
		if hay then
			table.insert(L.propClones, hay)
			table.insert(busy, hay.rect)
			L.props.cloned += 1
			continue
		end
		local donor = kit and donors.props[kit]
		if
			donor == nil
			or propRect(donor) == nil
			or not freeSpot(prop.rect, busy)
			or groundRange(prop.rect) == nil
		then
			L.props.skipped[prop.key] = (L.props.skipped[prop.key] or 0) + 1
		else
			local own = spare[kit] and table.remove(spare[kit], 1)
			local from = if own then rectOf[own] else rectOf[donor] or propRect(donor)
			local shift = transform(from, prop.rect)
			if own then
				table.insert(L.movers, { inst = own, shift = shift })
				carried[own] = shift
				L.props.reused += 1
			else
				table.insert(L.propClones, { model = donor, shift = shift })
				L.props.cloned += 1
			end
			table.insert(busy, prop.rect)
		end
		breathe()
	end
	local storedProp = {}
	for _, model in propModels do
		local rect = rectOf[model]
		if rect and carried[model] == nil then
			local inPlaza = false
			for _, plaza in plan.plazas do
				inPlaza = inPlaza or inPolygon(plaza, rect.x, rect.z)
			end
			if inPlaza or not freeSpot(rect, busy) or overlapsLane(rect, lanes, 0, nil) then
				table.insert(L.stored, model)
				storedProp[model] = true
				L.props.stored += 1
			else
				table.insert(busy, rect)
				L.props.kept += 1
			end
		end
	end
	L.busy = busy

	-- Effects follow the prop or the building they belong to.
	for _, inst in sortedChildren(village:FindFirstChild("Fx")) do
		local x0, x1, z0, z1 = bounds(inst)
		if x0 then
			local x, z = (x0 + x1) / 2, (z0 + z1) / 2
			local host, distance = nil, 3
			for _, model in propModels do
				local d = if rectOf[model] then rectDistance(rectOf[model], x, z) else math.huge
				if d < distance then
					host, distance = model, d
				end
			end
			local building = if host then nil else nearestOriginal(x, z, 6)
			local shift = if host then carried[host] else building and building.shift
			if shift then
				table.insert(L.movers, { inst = inst, shift = shift })
			elseif (host and storedProp[host]) or (building and building.slot == nil) then
				table.insert(L.stored, inst)
			end
		end
	end

	-- Markers: loot stays in its room, everything else ends on free ground.
	L.markers = { moved = 0, nudged = {}, lost = {} }
	-- The wooden house that takes over the markers of a stored original: chosen in step 1 or now the nearest one.
	local function heirOf(building)
		if building.heir == nil then
			local best, distance = nil, math.huge
			for _, slot in plan.slots do
				local entry = L.placed[slot.id]
				if entry and entry.building.wood and entry.replaces == nil then
					local away = (entry.rect.x - building.rect.x) ^ 2 + (entry.rect.z - building.rect.z) ^ 2
					if away < distance then
						best, distance = slot, away
					end
				end
			end
			if best then
				replace(building, best)
			end
		end
		return building.heir and L.placed[building.heir.id]
	end
	local function openGround(x, z)
		if (x - site.x) ^ 2 + (z - site.z) ^ 2 > plan.radius ^ 2 or groundY(x, z) == nil then
			return false
		end
		for _, list in { L.rects, busy, churchyard } do
			for _, rect in list do
				if rectDistance(rect, x, z) < (if list == L.rects then 7 else 4) then
					return false
				end
			end
		end
		return true
	end
	for _, inst in sortedChildren(village:FindFirstChild("Markers")) do
		if inst:IsA("BasePart") then
			local p = inst.CFrame.Position
			local loot = inst:HasTag("LootContainer")
			local building = siteOf[inst:GetAttribute("GuardSite") or inst] or nearestOriginal(p.X, p.Z, 8)
			if loot then
				building = nearestOriginal(p.X, p.Z, 0.5) or building
			end
			local shift = if building then building.shift else CFrame.identity
			local heir = if building and building.slot == nil then heirOf(building) else nil
			if heir and loot then
				heir.chests = heir.chests or {}
				local point = L.wood.chestPoint(heir.building.wood, heir.rect.yaw, heir.chests)
				if point then
					table.insert(heir.chests, point)
					shift = heir.frame
						* CFrame.new(point + Vector3.new(0, MARKER_HEIGHT, 0))
						* inst.CFrame:Inverse()
				end
			elseif heir then
				local old = building.rect
				local facing = old.yaw + (if building.side < 0 then 180 else 0) -- front to front
				shift = transform(newRect(old.x, old.z, facing, old.w, old.d), heir.rect)
			end
			if shift == nil then
				table.insert(
					L.markers.lost,
					inst.Name .. ": its building has no slot and no wooden house takes it"
				)
			else
				local to = shift * p
				if not loot and not openGround(to.X, to.Z) then
					local found = nil
					for ring = 1, 30 do
						for step = 0, 15 do
							local a = step * math.pi / 8
							local x, z = to.X + math.cos(a) * ring * 3, to.Z + math.sin(a) * ring * 3
							if found == nil and openGround(x, z) then
								found = { x, z }
							end
						end
						if found then
							break
						end
					end
					if found then
						local y = to.Y + (groundY(found[1], found[2]) or 0) - (groundY(to.X, to.Z) or 0)
						shift = CFrame.new(found[1] - to.X, y - to.Y, found[2] - to.Z) * shift
						table.insert(L.markers.nudged, inst.Name)
						to = shift * p
					else
						table.insert(L.markers.lost, inst.Name .. ": no free ground")
					end
				end
				if shift ~= CFrame.identity then
					table.insert(L.movers, { inst = inst, shift = shift })
					L.markers.moved += 1
				end
				L.moved[inst] = { to.X, to.Z }
			end
		end
	end
	return L, nil
end

-- ---------------------------------------------------------------------------------------------- fences and walls

-- One span of an existing fence: a post and the rails to the next post.
local function fenceSpan(L)
	local list = if L.donors.fence then L.donors.fence:GetChildren() else {}
	local posts = {}
	for index, part in list do
		if part.Name == "Post" then
			table.insert(posts, index)
		end
	end
	if #posts < 2 then
		return nil
	end
	local a, b = list[posts[1]].CFrame.Position, list[posts[2]].CFrame.Position
	local span = { parts = {}, length = math.sqrt((b.X - a.X) ^ 2 + (b.Z - a.Z) ^ 2) }
	span.from = newRect(a.X, a.Z, math.deg(math.atan2(b.X - a.X, b.Z - a.Z)), 1, 1)
	for index = posts[1], posts[2] - 1 do
		table.insert(span.parts, list[index])
	end
	return if span.length > 1 then span else nil
end

local function planFences(L)
	L.fences = {}
	local span = fenceSpan(L)
	if span == nil then
		table.insert(L.problems, "no fence model found: gardens stay open")
		return
	end
	for index, area in L.plan.areas do
		if area.fence then
			local r = area.rect
			local hx, hz = r.w / 2, r.d / 2
			-- Gardens are open towards their house (front), pastures get a fourth side with a gap.
			local path = { { hx, hz }, { hx, -hz }, { -hx, -hz }, { -hx, hz } }
			if area.kind ~= "garten" then
				table.insert(path, { hx, hz })
			end
			local list = {}
			for i = 1, #path - 1 do
				local a, b = path[i], path[i + 1]
				local length = math.abs(b[1] - a[1]) + math.abs(b[2] - a[2])
				local n = math.ceil(length / span.length)
				local ax, az = toWorld(r, a[1], a[2])
				local bx, bz = toWorld(r, b[1], b[2])
				local yaw = math.deg(math.atan2(bx - ax, bz - az))
				for k = 0, n - 1 do
					local s = if n > 1 then k * (length - span.length) / (n - 1) / length else 0
					local x, z = ax + (bx - ax) * s, az + (bz - az) * s
					local spanRect = newRect(x, z, yaw, 1, span.length)
					spanRect.x, spanRect.z = toWorld(spanRect, 0, span.length / 2)
					local blocked = i == 4 and k == math.floor(n / 2)
					for _, other in { L.rects, L.busy, L.churchyard } do
						for _, rect in other do
							blocked = blocked or rectsOverlap(spanRect, rect, 0.3)
						end
					end
					local spot = newRect(x, z, yaw, 1, 1)
					if
						not blocked
						and not overlapsLane(spanRect, L.lanes, 0, nil)
						and not overlapsRoad(L.site, spanRect, 0)
						and groundRange(spot)
					then
						table.insert(list, L.transform(span.from, spot))
					end
				end
			end
			table.insert(L.fences, { name = "Zaun_" .. index, shifts = list, parts = span.parts })
		end
		breathe()
	end
end

-- ---------------------------------------------------------------------------------------------- terrain

local function cellKey(ix, iz)
	return ix * 65536 + iz
end

-- Which material every column gets: L.cells[key] = { rank, material }; false = leave the real road alone.
local function rasterise(L)
	local cells, site, plan = {}, L.site, L.plan
	local function mark(ix, iz, rank, material)
		local key = cellKey(ix, iz)
		local old = cells[key]
		if old == nil or old[1] < rank then
			cells[key] = { rank, material }
		end
	end
	local function around(x, z, reach, visit)
		for ix = math.floor((x - reach) / CELL), math.floor((x + reach) / CELL) do
			for iz = math.floor((z - reach) / CELL), math.floor((z + reach) / CELL) do
				visit(ix, iz, (ix + 0.5) * CELL, (iz + 0.5) * CELL)
			end
		end
	end
	local function stripe(points, reach, rank, material, worn)
		for i = 1, #points - 3, 2 do
			local ax, az, bx, bz = table.unpack(points, i, i + 3)
			local wide = reach + (if worn then 5 else 0)
			local half = math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2) / 2
			around((ax + bx) / 2, (az + bz) / 2, half + wide, function(ix, iz, x, z)
				local distance = segmentDistance(ax, az, bx, bz, x, z)
				if distance <= reach then
					mark(ix, iz, rank, material)
				elseif worn and distance <= wide and (ix * 7 + iz * 13 + ix * iz) % 5 < 2 then
					mark(ix, iz, 1, worn) -- trodden patches beside the way
				end
			end)
			breathe()
		end
	end
	local function area(rect, margin, rank, material)
		around(rect.x, rect.z, (rect.w + rect.d) / 2 + margin, function(ix, iz, x, z)
			if rectDistance(rect, x, z) <= margin then
				mark(ix, iz, rank, material)
			end
		end)
	end
	stripe(site.road.points, site.road.width / 2 + 2, 5.5, nil, nil) -- only streets of the same paving go over it
	for _, lane in L.lanes do
		stripe(
			lane.points,
			math.max(lane.width / 2, 2.9), -- 2.9: a narrow path stays connected on the 4 stud grid
			LANE_RANK[lane.kind] or 3,
			LANE_MATERIAL[lane.kind] or MAT.Mud,
			if lane.kind == "strasse" or lane.kind == "bridge"
				then MAT.Ground
				elseif lane.kind == "gasse" then MAT.Mud
				else nil
		)
	end
	for _, plaza in plan.plazas do
		local x0, z0 = plaza[1], plaza[2]
		around(x0, z0, 130, function(ix, iz, x, z)
			if inPolygon(plaza, x, z) then
				mark(ix, iz, 6, MAT.Cobblestone)
			end
		end)
	end
	for _, rect in L.rects do
		area(rect, 3, 2, MAT.LeafyGrass) -- the blades of Grass would stand in the rooms
	end
	L.cells = cells
end

-- Runs of voxels along z: { ix, iy, iz, count, from, to }. Surface voxel and the two below it. Only reads.
-- L.only: change nothing but this material, and only in L.cells.
local function terrainRuns(L)
	local site, reach = L.site, L.plan.radius + 6
	local ix0, ix1 = math.floor((site.x - reach) / CELL), math.floor((site.x + reach) / CELL)
	local iz0, iz1 = math.floor((site.z - reach) / CELL), math.floor((site.z + reach) / CELL)
	local low, high = math.huge, -math.huge
	for x = -1, 1, 0.1 do
		for z = -1, 1, 0.1 do
			local y = groundY(site.x + x * reach, site.z + z * reach)
			if y and x * x + z * z <= 1 then
				low, high = math.min(low, y), math.max(high, y)
			end
		end
	end
	local runs, count = {}, 0
	if high < low then
		return runs, 0
	end
	local iy0, iy1 = math.floor((low - 14) / CELL), math.ceil((high + 10) / CELL)
	for from = ix0, ix1, 16 do
		local to = math.min(from + 16, ix1 + 1)
		local materials, occupancy = workspace.Terrain:ReadVoxels(
			Region3.new(Vector3.new(from, iy0, iz0) * CELL, Vector3.new(to, iy1, iz1 + 1) * CELL),
			CELL
		)
		for ix = from, to - 1 do
			local open = {}
			local columns, amounts = materials[ix - from + 1], occupancy[ix - from + 1]
			for iz = iz0, iz1 do
				local cell = L.cells[cellKey(ix, iz)]
				local x, z = (ix + 0.5) * CELL, (iz + 0.5) * CELL
				local depth, last = 0, {}
				if (x - site.x) ^ 2 + (z - site.z) ^ 2 <= reach * reach and not (cell and cell[2] == nil) then
					for iy = iy1 - 1, iy0, -1 do
						local material = columns[iy - iy0 + 1][iz - iz0 + 1]
						local solid = not NOT_SOLID[material] and amounts[iy - iy0 + 1][iz - iz0 + 1] > 0
						if solid then
							depth += 1
							local want = if cell and (L.only == nil or material == L.only)
								then cell[2]
								elseif OLD_GROUND[material] and L.only == nil then MAT.Grass
								else material
							if want ~= material then
								local run = open[iy]
								if
									run == nil
									or run[3] + run[4] ~= iz
									or run[5] ~= material
									or run[6] ~= want
								then
									run = { ix, iy, iz, 0, material, want }
									table.insert(runs, run)
								end
								run[4] += 1
								count += 1
								last[iy] = run
							end
						end
						if depth == 3 or material == MAT.Water or (depth > 0 and not solid) then
							break
						end
					end
				end
				open = last
			end
		end
		breathe()
	end
	return runs, count
end

-- ReplaceMaterial leaves shape, water and other materials alone.
local function swapRun(run, from, to)
	local low = Vector3.new(run[1], run[2], run[3]) * CELL
	workspace.Terrain:ReplaceMaterial(
		Region3.new(low, low + Vector3.new(1, 1, run[4]) * CELL),
		CELL,
		from,
		to
	)
	breathe()
end

-- ---------------------------------------------------------------------------------------------- record

local function frameText(cf)
	local list = { cf:GetComponents() }
	for index, value in list do
		list[index] = string.format("%.9g", value) -- nine digits give back the same single
	end
	return table.concat(list, ",")
end

local function frameFrom(text)
	return CFrame.new(table.unpack(numbers(text)))
end

local function newValue(class, name, value, parent)
	local out = Instance.new(class)
	out.Name = name
	out.Value = value
	out.Parent = parent
	return out
end

-- Long lists as several StringValues.
local function writeTexts(folder, items, separator)
	local list, length = {}, 0
	local function flush()
		if #list > 0 then
			newValue(
				"StringValue",
				string.format("%04d", #folder:GetChildren() + 1),
				table.concat(list, separator),
				folder
			)
			list, length = {}, 0
		end
	end
	for _, item in items do
		if length + #item + 1 > STORE_TEXT then
			flush()
		end
		table.insert(list, item)
		length += #item + 1
	end
	flush()
end

local function readTexts(folder, separator)
	local out = {}
	for _, value in sortedChildren(folder) do
		for _, item in string.split(value.Value, separator) do
			table.insert(out, item)
		end
	end
	return out
end

local function recordOf(name, storeName)
	local records = ServerStorage:FindFirstChild(storeName or STORE)
	return records and records:FindFirstChild(name)
end

local function newFolder(name, parent)
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

-- Old houses wait in the record of vr_crownswap.luau: nobody else may build or clear until it is restored.
local function crownRefusal(name)
	if recordOf(name, CROWN_STORE) then
		return name
			.. " has crown houses (record "
			.. CROWN_STORE
			.. '): restore("'
			.. name
			.. '") with vr_crownswap.luau first'
	end
	return nil
end

-- Every old position and material. Complete before anything changes. L.store: another root than VR_Villages.
local function writeRecord(L, runs)
	local record = Instance.new("Folder")
	record.Name = L.name
	record:SetAttribute("State", "building")
	local moved = newFolder("Bewegt", record)
	for index, mover in L.movers do
		local entry = newFolder(string.format("%04d", index), moved)
		newValue("ObjectValue", "Ziel", mover.inst, entry)
		newValue("StringValue", "Eltern", mover.inst.Parent and mover.inst.Parent.Name or "", entry)
		if mover.inst:IsA("Model") then
			newValue("StringValue", "Pivot", frameText(mover.inst:GetPivot()), entry)
		end
		local frames = {}
		eachPart(mover.inst, function(part)
			table.insert(frames, frameText(part.CFrame))
		end)
		writeTexts(newFolder("Teile", entry), frames, ";")
		breathe()
	end
	local lines = {}
	for _, run in runs do
		table.insert(
			lines,
			string.format("%d,%d,%d,%d,%s,%s", run[1], run[2], run[3], run[4], run[5].Name, run[6].Name)
		)
	end
	writeTexts(newFolder("Gelaende", record), lines, ";")
	newFolder("Lager", record)
	-- The writing above yields: someone else may have made a record in the meantime.
	local storeName = L.store or STORE
	if recordOf(L.name, storeName) then
		record:Destroy()
		return nil
	end
	local root = ServerStorage:FindFirstChild(storeName) or newFolder(storeName, ServerStorage)
	record.Parent = root
	return record
end

-- Stores instances with a link to their old parent. kind: "plant" or "other" (decides the fallback folder).
local function store(record, list, kind)
	local lager, homes = record:FindFirstChild("Lager"), {}
	for _, inst in list do
		local home = inst.Parent
		local box = homes[home]
		if box == nil then
			box = newFolder(home.Name, nil)
			newValue("ObjectValue", "Heimat", home, box)
			newValue("StringValue", "Art", kind, box)
			newFolder("Dinge", box)
			box.Parent = lager
			homes[home] = box
		end
		inst.Parent = box:FindFirstChild("Dinge")
		breathe()
	end
end

-- A folder for things whose old parent is gone. Plants: Umgebung_<village>/<box name>, the rest: <village>/<box name>.
-- Never inside VierReiche_Natur (its children count as folders). Returns the folder and the names it already held.
local function fallbackHome(village, name, boxName, plant)
	if village == nil or not village:IsDescendantOf(workspace) then
		return nil, nil
	end
	local parent = village
	if plant then
		local root = village.Parent
		parent = root:FindFirstChild(SURROUND .. name) or newFolder(SURROUND .. name, root)
	end
	local found = parent:FindFirstChild(boxName)
	if found == nil then
		return newFolder(boxName, parent), nil
	end
	local names = {}
	for _, child in found:GetChildren() do
		names[child.Name] = true
	end
	return found, names
end

-- A folder of this name anywhere in the village, not counting the build output (it holds same-named folders).
local function hasFolder(village, folderName)
	for _, child in village:GetChildren() do
		if
			child.Name ~= OUT and (child.Name == folderName or child:FindFirstChild(folderName, true) ~= nil)
		then
			return true
		end
	end
	return false
end

-- The library of the wooden houses goes with the last village that is built.
local function dropWoodLibrary(name)
	local records = ServerStorage:FindFirstChild(STORE)
	for _, record in if records then records:GetChildren() else {} do
		if record.Name ~= name then
			return false
		end
	end
	local lib = ServerStorage:FindFirstChild(WOOD_LIB)
	if lib then
		lib:Destroy()
	end
	return lib ~= nil
end

-- swap (vr_woodswap.luau and vr_crownswap.luau): { store = root of its records, remove = function(village) -> number }.
local function restore(name, swap)
	local storeName = if swap then swap.store else STORE
	local crowned = if storeName ~= CROWN_STORE then crownRefusal(name) else nil
	if crowned then
		return fail(crowned)
	end
	local result = { ok = true, removed = 0, restored = 0, returned = 0, lost = 0, voxels = 0 }
	local root = workspace:FindFirstChild(ROOT)
	local village = root and root:FindFirstChild(name)
	local records = ServerStorage:FindFirstChild(storeName)
	local record = records and records:FindFirstChild(name)
	if record ~= nil then
		-- Refuse before any change: without the village or a mover's folder the old positions would be lost.
		if village == nil or not village:IsDescendantOf(workspace) then
			return fail(
				"cannot restore " .. name .. ": village folder " .. ROOT .. "." .. name .. " is missing"
			)
		end
		for _, entry in sortedChildren(record:FindFirstChild("Bewegt")) do
			local target, parentName = entry:FindFirstChild("Ziel"), entry:FindFirstChild("Eltern")
			local inst = target and target.Value
			if
				(inst == nil or not inst:IsDescendantOf(game))
				and parentName ~= nil
				and parentName.Value ~= ""
				and parentName.Value ~= name
				and not hasFolder(village, parentName.Value)
			then
				return fail("cannot restore " .. name .. ": folder " .. parentName.Value .. " is missing")
			end
		end
	end
	if swap == nil then
		local out = village and village:FindFirstChild(OUT)
		if out then
			result.removed = 1 + #out:GetDescendants()
			out:Destroy()
		end
		result.libraryRemoved = dropWoodLibrary(name)
	end
	if record == nil then
		return result
	end
	if swap then
		result.removed = swap.remove(village)
	end
	for _, entry in sortedChildren(record:FindFirstChild("Bewegt")) do
		local inst = entry:FindFirstChild("Ziel").Value
		if inst == nil or not inst:IsDescendantOf(game) then
			result.lost += 1
		else
			local pivot = entry:FindFirstChild("Pivot")
			if pivot then
				inst:PivotTo(frameFrom(pivot.Value)) -- takes the pivots of nested models along
			end
			local frames, parts = readTexts(entry:FindFirstChild("Teile"), ";"), {}
			eachPart(inst, function(part)
				table.insert(parts, part)
			end)
			if #parts == #frames then
				for index, part in parts do
					part.CFrame = frameFrom(frames[index])
				end
			end
			result.restored += 1
		end
		breathe()
	end
	result.duplicates, result.kept = {}, 0
	for _, box in record:FindFirstChild("Lager"):GetChildren() do
		local heimat, things = box:FindFirstChild("Heimat"), box:FindFirstChild("Dinge")
		local home, taken = heimat and heimat.Value, nil
		if home == nil or not home:IsDescendantOf(workspace) then
			-- The old folder is gone: same-named folder, plants beside the village in Umgebung_.
			local art = box:FindFirstChild("Art")
			home, taken = fallbackHome(village, name, box.Name, art ~= nil and art.Value == "plant")
		end
		if home == nil then
			result.kept += #things:GetChildren() -- no village: they wait in the record
		else
			for _, inst in things:GetChildren() do
				if taken and taken[inst.Name] then
					table.insert(result.duplicates, home:GetFullName() .. "/" .. inst.Name)
					result.kept += 1
				else
					inst.Parent = home
					result.returned += 1
				end
				breathe()
			end
			if #things:GetChildren() == 0 then
				box:Destroy()
			end
		end
	end
	for _, text in readTexts(record:FindFirstChild("Gelaende"), ";") do
		local f = string.split(text, ",")
		if #f == 6 then
			local run = { tonumber(f[1]), tonumber(f[2]), tonumber(f[3]), tonumber(f[4]) }
			swapRun(run, MAT[f[6]], MAT[f[5]])
			result.voxels += run[4]
		end
	end
	if #record:FindFirstChild("Lager"):GetChildren() > 0 then
		-- No village, or same-named things already stand there: they stay in the record, nothing is thrown away.
		result.note = "things that could not go back stay in ServerStorage."
			.. storeName
			.. "."
			.. name
			.. " (Lager); clear again once the village is back"
		record:FindFirstChild("Bewegt"):Destroy()
		record:FindFirstChild("Gelaende"):Destroy()
		newFolder("Bewegt", record)
		newFolder("Gelaende", record)
		return result
	end
	record:Destroy()
	if #records:GetChildren() == 0 then
		records:Destroy()
	end
	return result
end

-- ---------------------------------------------------------------------------------------------- construction

local function stripClone(clone)
	local list = clone:GetDescendants()
	table.insert(list, clone)
	for _, inst in list do
		local marker = inst.Name == "SpawnPoint"
		for _, tag in inst:GetTags() do
			marker = marker or table.find(MARKER_TAGS, tag) ~= nil
			inst:RemoveTag(tag)
		end
		inst:SetAttribute("GuardSite", nil)
		if inst ~= clone and (marker or inst:IsA("LuaSourceContainer")) then
			inst:Destroy()
		end
	end
	return clone
end

local function place(source, shift, parent)
	local clone = stripClone(source:Clone())
	clone.Parent = parent
	if clone:IsA("Model") then
		clone:PivotTo(shift * source:GetPivot())
	else
		clone.CFrame = shift * source.CFrame
	end
	breathe()
	return clone
end

local function construct(L)
	local out = Instance.new("Folder")
	out.Name = OUT
	local buildings, props, walls =
		newFolder("Buildings", out), newFolder("Props", out), newFolder("Walls", out)
	local block = nil
	for _, slot in L.plan.slots do
		local entry = L.placed[slot.id]
		if entry and entry.building.wood then
			local house = L.wood.assemble(entry.building.wood, entry.frame)
			house.Name = slot.id .. "_" .. entry.building.kit
			house:SetAttribute("Role", slot.role)
			house.Parent = buildings
		elseif entry and not entry.original then
			local clone = place(entry.building.model, entry.shift, buildings)
			clone.Name = slot.id .. "_" .. entry.building.kit
			clone:SetAttribute("Role", slot.role)
		end
		block = block or (entry and entry.building.block)
	end
	for index, prop in L.propClones do
		if prop.wood then
			local hay = L.wood.prop(prop.wood, prop.frame)
			hay.Name = string.format("k%03d_%s", index, hay.Name)
			hay.Parent = props
			continue
		end
		place(prop.model, prop.shift, props).Name =
			string.format("k%03d_%s", index, kitOf(prop.model) or "prop")
	end
	for _, fence in L.fences do
		local model = Instance.new("Model")
		model.Name = fence.name
		for _, shift in fence.shifts do
			for _, part in fence.parts do
				place(part, shift, model)
			end
		end
		model.Parent = walls
	end
	for index, rect in L.churchyard do
		local low, high = groundRange(rect)
		if low and block then
			local part = stripClone(block:Clone())
			part.Name = "Friedhofsmauer_" .. index
			part.Size = Vector3.new(rect.w, high - low + 5.5, rect.d + rect.w)
			part.CFrame = CFrame.new(rect.x, (high + low) / 2 + 1.25, rect.z)
				* CFrame.Angles(0, math.rad(rect.yaw), 0)
			part.Parent = walls
		end
	end
	return out
end

-- Plants and yard things in the way of the new village.
local function plantsInTheWay(L)
	local list, reach = {}, L.plan.radius + 30
	eachPlant(L.name, function(inst, x, z, pad, whole)
		if (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 > reach * reach then
			return
		end
		for _, rect in L.rects do
			if rectDistance(rect, x, z) < math.min(pad, 26) then
				table.insert(list, inst)
				return
			end
		end
		for _, group in { L.busy, L.churchyard } do
			for _, rect in group do
				if rectDistance(rect, x, z) < math.min(pad, 3) then
					table.insert(list, inst)
					return
				end
			end
		end
		local reachOut = if whole then math.min(pad, 40) else math.min(pad, 4)
		local n = math.max(1, math.ceil(reachOut / CELL))
		for dx = -n, n do
			for dz = -n, n do
				local px, pz = x + dx / n * reachOut, z + dz / n * reachOut
				local key = cellKey(math.floor(px / CELL), math.floor(pz / CELL))
				local cell = L.cells[key]
				if cell and cell[1] >= 3 and cell[2] ~= nil then
					table.insert(list, inst)
					return
				end
			end
		end
	end)
	return list
end

-- ---------------------------------------------------------------------------------------------- report

local function megabytes(inst)
	return pcall(function()
		local service = game:GetService("SerializationService")
		return buffer.len(service:SerializeInstancesAsync({ inst })) / 1000000
	end)
end

-- MB of everything that is saved with the map, the undo data, the wooden kit (bundle and library) and the crown library included.
function M.size()
	local out = { ok = true, total = 0, parts = 0, terrain = 0, undo = 0, wood = 0, crown = 0 }
	local list = { { "terrain", workspace.Terrain } }
	for _, root in workspace:GetChildren() do
		if string.sub(root.Name, 1, 10) == ROOT or root.Name == AMBIENCE then
			table.insert(list, { "parts", root })
		end
	end
	for _, storeName in { STORE, SWAP_STORE, CROWN_STORE } do
		local records = ServerStorage:FindFirstChild(storeName)
		if records then
			table.insert(list, { "undo", records })
		end
	end
	for _, name in { WOOD_SOURCE, WOOD_LIB } do
		local found = ServerStorage:FindFirstChild(name)
		if found then
			table.insert(list, { "wood", found })
		end
	end
	local crownLib = ServerStorage:FindFirstChild(CROWN_LIB)
	if crownLib then
		table.insert(list, { "crown", crownLib })
	end
	for _, entry in list do
		local ok, result = megabytes(entry[2])
		if not ok then
			return fail(
				string.format("size of %s could not be measured: %s", entry[2].Name, tostring(result))
			)
		end
		out[entry[1]] += result
		out.total += result
		task.wait()
	end
	return out
end

local function prepare(name, opts)
	local L, reason = makeLayout(name, opts)
	if L == nil then
		return nil, nil, reason
	end
	planFences(L)
	rasterise(L)
	local report: any = { ok = true, turn = L.plan.turn, entry = L.plan.entry, standins = {}, buildings = {} }
	local total, placed, reused, cloned, worst, roles = #L.plan.slots, 0, 0, 0, 0, {}
	report.wood = { used = L.wood ~= nil, houses = 0, kinds = {}, hay = 0, replaced = L.replaced }
	for _, slot in L.plan.slots do
		local entry = L.placed[slot.id]
		if entry then
			placed += 1
			reused += if entry.original then 1 else 0
			cloned += if entry.original then 0 else 1
			roles[slot.role] = true
			worst = math.max(worst, entry.doorError)
			local row = {
				id = slot.id,
				planned = slot.kit,
				kit = entry.building.kit,
				source = if entry.building.wood then WOOD_LIB else entry.building.model.Name,
				wood = entry.building.wood,
				original = entry.original,
				doorError = entry.doorError,
				doorFrom = entry.building.doorFrom,
				x = entry.rect.x,
				z = entry.rect.z,
				yaw = entry.rect.yaw,
			}
			table.insert(report.buildings, row)
			if entry.building.wood then
				local kinds = report.wood.kinds
				report.wood.houses += 1
				kinds[row.wood] = (kinds[row.wood] or 0) + 1
			elseif entry.standin then
				table.insert(report.standins, row)
			end
		end
	end
	report.planned, report.placed, report.reused, report.cloned = total, placed, reused, cloned
	report.share, report.unplaced, report.worstDoorError = placed / total, L.unplaced, worst
	report.props, report.markers, report.problems = L.props, L.markers, L.problems
	report.rulesBefore, report.rulesAfter = ruleReport(L.village, {}), ruleReport(L.village, L.moved)
	L.plants = plantsInTheWay(L)
	report.plantsStored, report.originalsStored = #L.plants, #L.stored
	L.runs, report.voxels = terrainRuns(L)
	local parts = 0
	for _, slot in L.plan.slots do
		local entry = L.placed[slot.id]
		if entry and entry.building.wood then
			parts += L.wood.count(entry.building.wood)
		elseif entry and not entry.original then
			parts += 1 + #entry.building.model:GetDescendants()
		end
	end
	for _, prop in L.propClones do
		if prop.wood then
			parts += L.wood.count(prop.wood)
			report.wood.hay += 1
		else
			parts += 1 + #prop.model:GetDescendants()
		end
	end
	for _, fence in L.fences do
		parts += 1 + #fence.shifts * #fence.parts
	end
	report.newInstances = parts + #L.churchyard + 4
	report.instancesBefore = #L.village:GetDescendants()
	report.undoMB = #L.movers * 5 * BYTES_PER_INSTANCE / 1000000 + #L.runs * 4e-5
	report.estimatedMB = report.newInstances * BYTES_PER_INSTANCE / 1000000 + report.undoMB
	local before, after = report.rulesBefore, report.rulesAfter
	local why = nil
	if placed < total * MIN_SHARE then
		why = string.format("only %d of %d buildings can be placed", placed, total)
	elseif #L.markers.lost > 0 then
		why = "markers without a place: " .. table.concat(L.markers.lost, "; ")
	elseif after.startsTooClose > before.startsTooClose then
		why = string.format("a camp would be closer than %d studs to a start", SAFE_RADIUS)
	elseif after.sitesTooClose > before.sitesTooClose then
		why = string.format("more guarded sites would be closer than %d studs to each other", SITE_SPACING)
	end
	for role, text in MANDATORY do
		if not roles[role] then
			why = "the " .. text .. " cannot be placed"
		end
	end
	if why then
		report.ok, report.error = false, why
	end
	return L, report, nil
end

-- ---------------------------------------------------------------------------------------------- public functions

function M.plan(name, opts)
	local problem = guardRun()
	if problem then
		return fail(problem)
	elseif crownRefusal(name) then
		return fail(crownRefusal(name))
	elseif recordOf(name) then
		return fail(name .. ' is built or half built: clear("' .. name .. '") first')
	end
	local _, report, reason = prepare(name, opts)
	return report or fail(reason)
end

local function buildLocked(name, opts)
	if crownRefusal(name) then
		return fail(crownRefusal(name))
	elseif recordOf(name) then
		return fail(name .. ' is built or half built: clear("' .. name .. '") first')
	end
	local L, report, reason = prepare(name, opts)
	if L == nil then
		return fail(reason)
	elseif not report.ok then
		return report
	elseif L.village:FindFirstChild(OUT) then
		return fail(OUT .. ' exists without a record: clear("' .. name .. '") first')
	end
	local before = M.size()
	report.sizeBefore = before
	if before.ok and before.total + report.estimatedMB >= HARD_STOP_MB then
		return fail(
			string.format(
				"refused: %.1f MB and about %.1f MB more, the hard stop is %d MB",
				before.total,
				report.estimatedMB,
				HARD_STOP_MB
			)
		)
	end
	if not before.ok then
		table.insert(report.problems, "the size limit was not checked: " .. before.error)
	end
	-- Every refusal from here on takes the library along, unless it was there before.
	local hadLibrary = ServerStorage:FindFirstChild(WOOD_LIB) ~= nil
	local function refuse(message)
		if not hadLibrary then
			dropWoodLibrary(name)
		end
		return fail(message)
	end
	if L.wood then
		local prepared = L.wood.prepare()
		if not prepared.ok then
			return refuse("wooden houses: " .. prepared.error)
		end
	end
	-- Clones are made from the untouched place, outside the workspace.
	local made, out = pcall(construct, L)
	if not made then
		return refuse(tostring(out))
	end
	-- The estimate is rough: now the real size of the new things is known, still before the first change.
	local measured, newMB = megabytes(out)
	if measured and before.ok then
		local library = ServerStorage:FindFirstChild(WOOD_LIB)
		local libraryOk, libraryMB = true, 0
		if library and not hadLibrary then
			libraryOk, libraryMB = megabytes(library)
		end
		report.newMB, report.libraryMB = newMB, if libraryOk then libraryMB else nil
		local total = before.total + newMB + report.undoMB + (if libraryOk then libraryMB else 0)
		if total >= HARD_STOP_MB then
			out:Destroy()
			return refuse(
				string.format(
					"refused: the map would measure %.1f MB, the hard stop is %d MB",
					total,
					HARD_STOP_MB
				)
			)
		end
	end
	if recordOf(name) then -- construct and the size check yielded
		out:Destroy()
		return refuse(name .. ' is built or half built: clear("' .. name .. '") first')
	end
	local record = writeRecord(L, L.runs)
	if record == nil then
		out:Destroy()
		return refuse(
			name .. ' got a record while this build was writing its own: clear("' .. name .. '") first'
		)
	end
	local ok, message = pcall(function()
		out.Parent = L.village
		store(record, L.plants, "plant")
		store(record, L.stored, "other")
		for _, mover in L.movers do
			if mover.inst:IsA("Model") then
				mover.inst:PivotTo(mover.shift * mover.inst:GetPivot())
			else
				mover.inst.CFrame = mover.shift * mover.inst.CFrame
			end
			breathe()
		end
		for _, run in L.runs do
			swapRun(run, run[5], run[6])
		end
	end)
	if not ok then
		local undone = restore(name)
		if not undone.ok then
			return fail("NOT rolled back (" .. tostring(undone.error) .. "): " .. tostring(message))
		end
		return fail("rolled back: " .. tostring(message))
	end
	record:SetAttribute("State", "done")
	report.instancesAfter = #L.village:GetDescendants()
	report.undoInstances = 1 + #record:GetDescendants()
	report.sizeAfter = M.size()
	if report.sizeAfter.ok and report.sizeAfter.total >= HARD_STOP_MB then
		table.insert(report.problems, string.format("the map now measures %.1f MB", report.sizeAfter.total))
	end
	return report
end

-- One build or clear at a time: both yield, so a second call would run in the middle of the first.
-- Not saved with the place (Archivable = false). A crashed run leaves it behind: remove it by hand.
local function withLock(work, name, opts)
	local held = ServerStorage:FindFirstChild(LOCK)
	if held then
		return fail(
			"another build or clear is running (lock ServerStorage."
				.. LOCK
				.. "). If none is, a run was interrupted: release it with game.ServerStorage."
				.. LOCK
				.. ":Destroy()"
		)
	end
	local lock = Instance.new("Folder")
	lock.Name = LOCK
	lock.Archivable = false
	lock.Parent = ServerStorage
	local ok, result = pcall(work, name, opts)
	pcall(function()
		lock:Destroy()
	end)
	if not ok then
		return fail(tostring(result))
	end
	return result
end

function M.build(name, opts)
	local problem = guardRun()
	if problem then
		return fail(problem)
	end
	return withLock(buildLocked, name, opts)
end

function M.clear(name)
	local problem = guardRun()
	if problem then
		return fail(problem)
	elseif PLACES[name] == nil then
		return fail("unknown village " .. tostring(name))
	end
	return withLock(restore, name)
end

-- For vr_woodswap.luau and vr_crownswap.luau: the same door side, fit checks, record, lock and size limit.
M.shared = {
	ROOT = ROOT,
	OUT = OUT,
	SWAP_STORE = SWAP_STORE,
	CROWN_STORE = CROWN_STORE,
	crownRefusal = crownRefusal,
	WOOD_LIB = WOOD_LIB,
	HARD_STOP_MB = HARD_STOP_MB,
	BYTES_PER_INSTANCE = BYTES_PER_INSTANCE,
	EAVES = EAVES,
	MAX_SPREAD = MAX_SPREAD,
	CELL = CELL,
	FISHER_HUT = FISHER_HUT,
	MAX_FISHER_HUTS = MAX_FISHER_HUTS,
	MARKER_HEIGHT = MARKER_HEIGHT,
	MARKER_TAGS = MARKER_TAGS,
	breathe = breathe,
	fail = fail,
	guardRun = guardRun,
	sortedChildren = sortedChildren,
	kitOf = kitOf,
	eachPart = eachPart,
	bounds = bounds,
	yawOf = yawOf,
	newRect = newRect,
	toWorld = toWorld,
	rectDistance = rectDistance,
	rectsOverlap = rectsOverlap,
	alongLine = alongLine,
	groundY = groundY,
	groundRange = groundRange,
	readBuilding = readBuilding,
	isHumanKit = isHumanKit,
	readForeign = readForeign,
	eachPlant = eachPlant,
	pointsOf = pointsOf,
	ruleReport = ruleReport,
	seat = seat,
	corners = corners,
	cellKey = cellKey,
	terrainRuns = terrainRuns,
	swapRun = swapRun,
	recordOf = recordOf,
	writeRecord = writeRecord,
	store = store,
	restore = restore,
	megabytes = megabytes,
	withLock = withLock,
	horizontalHalf = horizontalHalf,
}

return M
