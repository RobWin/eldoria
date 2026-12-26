--[[
	Eldoria - replaces the old tree houses (ball crowns) and the stone and plaster houses of the elven villages of "Vier
	Reiche" by groups of giant trees from the elf kit, connected by bridges like the elven city (Studio tool, NOT shipped,
	not mapped in any project file).

	  local E = require(game.ServerStorage._VR_Tools.ElfVillage)
	  E.plan("village_silberwurzel")   lists model, kit and count, then the new groups; writes nothing. E.plan() = all five
	  E.build("village_silberwurzel")  refused while a record of this tool exists for the village
	  E.clear("village_silberwurzel")  puts everything back and verifies it, also after an interrupted build
	  E.size()                         MB of the map, the stash of this tool included

	MOUNT   in ServerStorage._VR_Tools:  ElfVillage = this file, ElfCity = vr_elfcity.luau, Villages = vr_villages.luau.
	        In ServerStorage: VR_KitLib (KitPlace.prepare()).
	OPTS    { hardStopMB = 103, triangles = 1000000, groups = 3,
	          keep = { ["kit name"] = true }, swap = { ["kit name"] = true } }   keep and swap overrule the choice by name.
	RESULT  { ok = true, ... } or { ok = false, error = text }. plan() returns the lists models and kits in both cases.
	        Edit mode only, deterministic, no random numbers.

	WHAT GOES  Models of <village>.Buildings: env-elf-tree-*, env-elf-house*, placeholder-elf-* and human houses. Walls,
	keep, gates, towers, wells and markets stay, and so does every kit that is not known here (listed with the reason).
	GROUP   One main tree (root room, two decks, stairs from the ground, gable and spire houses) and up to three trees with
	one deck. The decks are 30 and 76 studs up, so only the trunks need free ground: never on a road, paving, wet or steep
	ground, a marker or a building. Under a deck everything lower than CLEAR may stay, streets included.
	MARKERS No marker is made or copied. Loot of a removed house moves into a new house (Authored is set, its floor is not
	the terrain), otherwise it stays where it was. Guards stay; one that stood up on a removed house comes to the ground.
	Afterwards the same marker instances must be in the world, otherwise everything is rolled back.
	RECORD  ServerStorage.VR_ElfVillage.<name>, complete before the first change, same form as VR_Villages. The terrain is
	only read.
	SIZE    Size of the map as in vr_villages plus the record of this tool. What is stored away still counts, because it is
	saved with the place. The limit of vr_villages.luau (99) is not used here.
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local STORE, OUT = "VR_ElfVillage", "Elfenbaeume"

local PLACES = {
	village_silberwurzel = { x = -4700, z = -2900, radius = 200 },
	village_mondquell = { x = -3600, z = 5700, radius = 200 },
	village_nebelwacht = { x = -4600, z = 3000, radius = 200 },
	village_laubruh = { x = -6800, z = -1900, radius = 200 },
	castle_lumenhold = { x = -6000, z = 400, radius = 220 },
}
local ORDER = {
	"village_silberwurzel",
	"village_mondquell",
	"village_nebelwacht",
	"village_laubruh",
	"castle_lumenhold",
}

-- The pieces of vr_landscape.ROADS that pass these places, "width:x,z,x,z,...".
local ROADS = {
	"28:-5796,318,-5625,250",
	"28:-6693,-1731,-6625,-1625",
	"28:-6625,-1625,-6000,-375",
	"28:-4582,-2738,-4500,-2625",
	"28:-4613,2800,-4625,2625",
	"28:-3684,5518,-3750,5375",
	"28:-4259,3005,-4283,2938,-4328,2844,-4365,2792,-4410,2746,-4468,2704,-4625,2625",
	"20:-6782,-1546,-6625,-1625",
	"14:-4334,-2884,-4384,-2834,-4421,-2782,-4500,-2625",
	"14:-2920,5374,-3750,5375",
}

-- 103 instead of the 99 of vr_villages: this measure reads high (draft versions 67, 70 and 71 saved at 100.4 MB).
-- Save after each village and clear() it if the save fails.
local HARD_STOP_MB, TRIANGLE_BUDGET, MAX_GROUPS = 103, 1000000, 3 -- defaults of opts
local GRID, TURN = 20, 30 -- steps of the search: studs and degrees
local CLEAR = 12 -- height that is free below the struts of the lowest deck
local CROWN = 60 -- above this height the crowns reach out by CROWN_REACH more
local CROWN_REACH = 20
local STEP = 2 -- highest step from the ground to the first stair
local LOW_PLANT = 12
local GROUP_GAP = 4
local MARKER_GAP = { LootContainer = 5, EnemyCamp = 7, RunStart = 15, SpawnZone = 15, ExtractionPoint = 15 }
local CELL = 32 -- of the index of things

-- Parts of a kit name or whole roles that are never a house.
local FIXED = {
	wall = true,
	walls = true,
	keep = true,
	gate = true,
	gatehouse = true,
	tower = true,
	castle = true,
	crownkeep = true,
	well = true,
	market = true,
	stall = true,
	shrine = true,
	statue = true,
	landmark = true,
}
local PAVED = {
	[Enum.Material.Cobblestone] = true,
	[Enum.Material.Pavement] = true,
	[Enum.Material.Brick] = true,
	[Enum.Material.Concrete] = true,
	[Enum.Material.Limestone] = true,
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
	local out = (require :: any)(module)
	if out.shared == nil then
		error("ServerStorage._VR_Tools." .. name .. " is an old copy: mount the current " .. file, 0)
	end
	return out
end

local function readOpts(opts)
	local out = {
		hardStopMB = HARD_STOP_MB,
		triangles = TRIANGLE_BUDGET,
		groups = MAX_GROUPS,
		keep = {},
		swap = {},
	}
	for key, value in opts or {} do
		if out[key] == nil then
			error("unknown option " .. tostring(key), 0)
		elseif type(value) ~= type(out[key]) then
			error("option " .. key .. " must be a " .. type(out[key]), 0)
		elseif type(value) == "number" and not (value > 0 and value < math.huge) then
			error("option " .. key .. " must be a positive number", 0)
		end
		out[key] = value
	end
	return out
end

-- ---------------------------------------------------------------------------------------------- groups of trees

-- Trees around (0, 0), already furnished: the main tree and `count` trees beside it, neighbours connected.
local function newTemplate(C, count)
	local _, _, ring = C.solveRings()
	local main = C.newTree("Elfenbaum__1", "inner", 0, { radius = 0, outer = C.KIT_S.outer }, C.KIT_S)
	main.grow = 38
	C.addDeck(main, 1, 2, 0, 0)
	C.addDeck(main, 2, 2, 0, 0)
	main.stairs = { { from = 0, to = 1, kit = true }, { from = 1, to = 2, kit = true } }
	local trees, bridges = { main }, {}
	local reach = main.outer + ring.outer - 2 + C.SPAN
	local apart = 2 * math.deg(math.asin((2 * ring.outer - 2 + C.SPAN) / 2 / reach))
	for index = 1, count do
		local place = { radius = reach, outer = ring.outer }
		local tree = C.newTree("Elfenbaum__" .. index + 1, "middle", (index - 1) * apart, place, C.KIT_M)
		C.addDeck(tree, 1, 2, 0, 0)
		table.insert(bridges, C.joinTrees(main, tree, 1, "rails"))
		if index > 1 then
			table.insert(bridges, C.joinTrees(trees[#trees], tree, 1, "deck"))
		end
		table.insert(trees, tree)
	end
	for _, tree in trees do
		C.furnish(tree)
		tree.ground = tree.inner + 9 -- the foot of the stair is 8 outside
		tree.over = math.max(tree.outer + 6, tree.house + C.ROOF_DEEP)
	end
	return { trees = trees, bridges = bridges }
end

-- The template turned by `turn` degrees around (x, z), as a plan for buildTree and buildBridge.
local function placeTemplate(C, template, x, z, turn, y, number)
	local c, s = C.polar(turn, 1)
	local function turned(list)
		local out = {}
		for index, angle in list do
			out[index] = angle + turn
		end
		return out
	end
	local plan = { centre = { x = x, y = y, z = z }, trees = {}, bridges = {}, turn = turn }
	for index, tree in template.trees do
		local copy = table.clone(tree)
		copy.id = "Elfenbaum_" .. number .. "_" .. index
		copy.x, copy.z = x + tree.x * c - tree.z * s, z + tree.x * s + tree.z * c
		copy.angle, copy.yaw = tree.angle + turn, tree.yaw + turn
		copy.decks = {}
		for level, deck in tree.decks do
			local new = table.clone(deck)
			new.id = copy.id .. "_E" .. level
			new.houses, new.bridges, new.spots = turned(deck.houses), turned(deck.bridges), turned(deck.spots)
			copy.decks[level] = new
		end
		plan.trees[index] = copy
	end
	for index, bridge in template.bridges do
		local copy = table.clone(bridge)
		copy.id = "Bruecke_" .. number .. "_" .. index
		copy.x, copy.z = x + bridge.x * c - bridge.z * s, z + bridge.x * s + bridge.z * c
		copy.direction = bridge.direction + turn
		plan.bridges[index] = copy
	end
	return plan
end

-- root = nil: only counts and records. The markers of the city are only recorded, never made.
local function construct(C, plans, root)
	local sink = C.newSink(root)
	function sink.camp() end
	function sink.chest(site, at, _, tier)
		table.insert(sink.chests, { site = site, at = at, tier = tier })
	end
	for _, plan in plans do
		for _, tree in plan.trees do
			local first = #sink.chests + 1
			C.buildTree(sink, plan, tree)
			for index = first, #sink.chests do
				if string.sub(sink.chests[index].site, -7) == "_Wurzel" then
					sink.chests[index].tier = 0 -- the root room, on the ground
				end
			end
		end
		for _, bridge in plan.bridges do
			C.buildBridge(sink, plan, bridge)
		end
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- the village as it is

-- Is this building replaced? Otherwise also the reason.
local function choose(V, kit, role, opts)
	if kit == nil then
		return false, "no kit in its name"
	elseif opts.keep[kit] then
		return false, "opts.keep"
	elseif opts.swap[kit] then
		return true, nil
	elseif role and FIXED[role] then
		return false, "role " .. tostring(role)
	end
	for _, word in string.split(kit, "-") do
		if FIXED[word] then
			return false, "part of the name: " .. word
		end
	end
	if
		string.sub(kit, 1, 13) == "env-elf-tree-"
		or string.sub(kit, 1, 13) == "env-elf-house"
		or string.sub(kit, 1, 16) == "placeholder-elf-"
		or V.isHumanKit(kit)
	then
		return true, nil
	end
	return false, "kit is not known as a house"
end

local function verticalHalf(part)
	local cf, size = part.CFrame, part.Size
	return (
		math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z
	) / 2
end

-- Lowest and highest point of all parts.
local function heights(V, inst)
	local low, high = math.huge, -math.huge
	V.eachPart(inst, function(part)
		local y, half = part.CFrame.Position.Y, verticalHalf(part)
		low, high = math.min(low, y - half), math.max(high, y + half)
	end)
	return low, high
end

local function partRect(V, part)
	local cf = part.CFrame
	if math.abs(cf.UpVector.Y) > 0.99 then
		return V.newRect(cf.Position.X, cf.Position.Z, V.yawOf(cf), part.Size.X, part.Size.Z)
	end
	local hx, hz = V.horizontalHalf(part)
	return V.newRect(cf.Position.X, cf.Position.Z, 0, 2 * hx, 2 * hz)
end

local function frameOf(inst)
	return if inst:IsA("Model") then inst:GetPivot() else inst.CFrame
end

local function isMarker(V, inst)
	for _, tag in V.MARKER_TAGS do
		if inst:HasTag(tag) then
			return true
		end
	end
	return false
end

-- A marker itself or anything that holds one.
local function holdsMarker(V, inst)
	if isMarker(V, inst) then
		return true
	end
	for _, child in inst:GetDescendants() do
		if isMarker(V, child) then
			return true
		end
	end
	return false
end

-- Everything that stands: L.index = cells of { rect, top, name }.
local function addThings(V, L, inst, name)
	V.eachPart(inst, function(part)
		V.breathe()
		local p, hx, hz = part.CFrame.Position, V.horizontalHalf(part)
		local reach = L.site.radius + 100 + math.max(hx, hz)
		if
			(part.Transparency >= 0.99 and not part.CanCollide)
			or (p.X - L.site.x) ^ 2 + (p.Z - L.site.z) ^ 2 > reach * reach
			or math.max(hx, hz) >= 256
		then
			return
		end
		local thing = { rect = partRect(V, part), top = p.Y + verticalHalf(part), name = name }
		for ix = math.floor((p.X - hx) / CELL), math.floor((p.X + hx) / CELL) do
			for iz = math.floor((p.Z - hz) / CELL), math.floor((p.Z + hz) / CELL) do
				local key = V.cellKey(ix, iz)
				L.index[key] = L.index[key] or {}
				table.insert(L.index[key], thing)
			end
		end
	end)
end

-- First thing within r of the point that is higher than `above`, or nil.
local function thingNear(V, L, x, z, r, above)
	for ix = math.floor((x - r) / CELL), math.floor((x + r) / CELL) do
		for iz = math.floor((z - r) / CELL), math.floor((z + r) / CELL) do
			for _, thing in L.index[V.cellKey(ix, iz)] or {} do
				if thing.top > above and V.rectDistance(thing.rect, x, z) < r then
					return thing
				end
			end
		end
	end
	return nil
end

local function readModels(V, L, opts)
	L.models, L.old, L.kits = {}, {}, {}
	local kits = {}
	for _, model in V.sortedChildren(L.village:FindFirstChild("Buildings")) do
		local kit, role = V.kitOf(model), model:GetAttribute("Role")
		local yes, why = choose(V, kit, role, opts)
		local building = V.readBuilding(model)
		local x0, x1, z0, z1 = V.bounds(model)
		if yes and isMarker(V, model) then
			yes, why = false, "is a marker itself"
		elseif yes and x0 == nil then
			yes, why = false, "has no parts"
		end
		local action = if yes then "stash" else "keep"
		table.insert(L.models, { model = model.Name, kit = kit, role = role, action = action, why = why })
		local key = (kit or model.Name) .. "|" .. action
		if kits[key] == nil then
			kits[key] = { kit = kit or model.Name, action = action, count = 0 }
			table.insert(L.kits, kits[key])
		end
		kits[key].count += 1
		if yes then
			local rect = if building
				then building.rect
				else V.newRect((x0 + x1) / 2, (z0 + z1) / 2, 0, x1 - x0, z1 - z0)
			table.insert(L.old, { model = model, rect = rect, name = model.Name })
		else
			addThings(V, L, model, model.Name)
		end
		V.breathe()
	end
	table.sort(L.kits, function(a, b)
		return if a.kit ~= b.kit then a.kit < b.kit else a.action < b.action
	end)
end

local function oldAt(V, L, x, z, reach)
	local best, distance = nil, reach
	for _, old in L.old do
		local away = V.rectDistance(old.rect, x, z)
		if away < distance then
			best, distance = old, away
		end
	end
	return best
end

local function readSurroundings(V, L)
	-- Props inside a removed house go with it. Loose ones may be stored too; wells, stalls and markers are in the way.
	L.props, L.stored = {}, {}
	for _, old in L.old do
		table.insert(L.stored, old.model)
	end
	for _, prop in V.sortedChildren(L.village:FindFirstChild("Props")) do
		local x0, x1, z0, z1 = V.bounds(prop)
		if x0 then
			local x, z = (x0 + x1) / 2, (z0 + z1) / 2
			local rect = V.newRect(x, z, 0, x1 - x0, z1 - z0)
			local fixed = false
			for _, word in string.split(V.kitOf(prop) or "", "-") do
				fixed = fixed or FIXED[word] == true
			end
			if not fixed and not isMarker(V, prop) and oldAt(V, L, x, z, 0.5) then
				table.insert(L.stored, prop)
				table.insert(L.props, { inst = prop, rect = rect, gone = true })
			elseif fixed or holdsMarker(V, prop) then
				if not (prop:HasTag("LootContainer") and oldAt(V, L, x, z, 0.5)) then
					addThings(V, L, prop, prop.Name)
				end
				table.insert(L.props, { inst = prop, rect = rect })
			else
				local _, top = heights(V, prop)
				table.insert(L.props, { inst = prop, rect = rect, loose = true, x = x, z = z, top = top })
			end
		end
		V.breathe()
	end
	local own = { Buildings = true, Props = true, Markers = true, Fx = true }
	for _, child in L.village:GetChildren() do
		if not own[child.Name] then
			addThings(V, L, child, child.Name)
		end
	end
	for _, root in workspace:GetChildren() do
		if root.Name == V.ROOT then
			for _, child in root:GetChildren() do
				if
					child ~= L.village
					and child.Name ~= "Umgebung_" .. L.name
					and string.sub(child.Name, 1, 7) ~= "forest_"
				then
					addThings(V, L, child, child.Name)
				end
			end
		elseif
			string.sub(root.Name, 1, #V.ROOT) == V.ROOT
			and root.Name ~= "VierReiche_Natur"
			and root.Name ~= "VierReiche_Kulisse"
		then
			addThings(V, L, root, root.Name)
		end
	end
	L.plants = {}
	V.eachPlant(L.name, function(inst, x, z, pad, whole)
		local reach = L.site.radius + 100 + pad
		if (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 > reach * reach then
			return
		elseif whole or holdsMarker(V, inst) then
			addThings(V, L, inst, inst.Name)
		else
			local low, high = heights(V, inst)
			table.insert(L.plants, { inst = inst, x = x, z = z, pad = pad, tall = high - low > LOW_PLANT })
		end
	end)
	L.roads = {}
	for _, text in ROADS do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local n = string.split(list, ",")
		for i = 1, #n - 3, 2 do
			table.insert(L.roads, {
				tonumber(n[i]),
				tonumber(n[i + 1]),
				tonumber(n[i + 2]),
				tonumber(n[i + 3]),
				tonumber(width) / 2,
			})
		end
	end
end

-- Same rule as guardOf() in src/server/RealmLayout.luau: the first ancestor that is the site of a camp.
local function inheritedGuard(inst, sites)
	local own = inst:GetAttribute("GuardSite")
	if type(own) == "string" and own ~= "" then
		return nil
	end
	local ancestor = inst.Parent
	while ancestor ~= nil and ancestor ~= workspace do
		if sites[ancestor.Name] then
			return ancestor.Name
		end
		ancestor = ancestor.Parent
	end
	return nil
end

-- L.loot = containers that lose their house, L.markers = everything that stays, L.outside = markers inside of stored things.
local function readMarkers(V, L)
	L.loot, L.markers, L.outside, L.grounded = {}, {}, {}, {}
	local storedOf = {}
	for _, inst in L.stored do
		storedOf[inst] = true
	end
	local function isInside(inst)
		local at = inst.Parent
		while at ~= nil and at ~= workspace do
			if storedOf[at] then
				return true
			end
			at = at.Parent
		end
		return false
	end
	local function height(x, z)
		return (V.groundY(x, z))
	end
	local function ground(inst, inside)
		local p = frameOf(inst).Position
		local y = height(p.X, p.Z)
		if y and p.Y > y + 4 and (inside or oldAt(V, L, p.X, p.Z, 0.5)) then
			table.insert(L.grounded, { inst = inst, shift = CFrame.new(0, y + V.MARKER_HEIGHT - p.Y, 0) })
		end
	end
	local sites = {}
	for _, point in V.pointsOf("EnemyCamp") do
		local site = point.inst:GetAttribute("GuardSite")
		if type(site) == "string" then
			sites[site] = true
		end
	end
	for _, tag in V.MARKER_TAGS do
		for _, point in V.pointsOf(tag) do
			local inst = point.inst
			local inside = isInside(inst)
			if inside and not (inst.Parent and isMarker(V, inst.Parent)) then
				table.insert(L.outside, { inst = inst, guard = inheritedGuard(inst, sites) })
			end
			local mine = inst:IsDescendantOf(L.village)
			if tag == "LootContainer" and mine and (inside or oldAt(V, L, point.x, point.z, 0.5)) then
				table.insert(L.loot, inst)
			else
				table.insert(L.markers, { x = point.x, z = point.z, gap = MARKER_GAP[tag] or 7 })
				if tag ~= "LootContainer" and mine then
					ground(inst, inside)
				end
				for _, child in if tag == "EnemyCamp" then inst:GetChildren() else {} do
					if child.Name == "SpawnPoint" and child:IsA("BasePart") then
						local p = child.CFrame.Position
						table.insert(L.markers, { x = p.X, z = p.Z, gap = MARKER_GAP.EnemyCamp })
						if mine and inst:IsA("BasePart") then -- a Model takes its children along
							ground(child, inside)
						end
					end
				end
			end
		end
	end
	table.sort(L.loot, function(a, b)
		if a.Name ~= b.Name then
			return a.Name < b.Name
		end
		local p, q = frameOf(a).Position, frameOf(b).Position
		return if p.X ~= q.X then p.X < q.X else p.Z < q.Z
	end)
end

-- ---------------------------------------------------------------------------------------------- search

-- Height and material of the ground, looked up once per 4 x 4 studs; false = wet or no ground.
local function groundAt(V, L, x, z)
	local ix, iz = math.floor(x / 4), math.floor(z / 4)
	local key = V.cellKey(ix, iz)
	local found = L.heights[key]
	if found == nil then
		local y, material = V.groundY(ix * 4 + 2, iz * 4 + 2)
		found = if y then { y, material } else false
		L.heights[key] = found
	end
	return found
end

-- Lowest and highest ground below the trunk, or nil when the tree cannot stand here.
local function treeFits(V, C, L, tree, x, z)
	local key = string.format("%s,%.1f,%.1f", tree.kind, x, z)
	local known = L.fits[key]
	if known ~= nil then
		return known or nil
	end
	V.breathe()
	local function no(reason)
		L.reasons[reason] = (L.reasons[reason] or 0) + 1
		L.fits[key] = false
		return nil
	end
	if (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 > L.site.radius ^ 2 then
		L.fits[key] = false
		return nil
	end
	for _, road in L.roads do
		if C.segmentDistance(road[1], road[2], road[3], road[4], x, z) < road[5] + tree.ground then
			return no("road")
		end
	end
	for _, marker in L.markers do
		if (marker.x - x) ^ 2 + (marker.z - z) ^ 2 < (tree.ground + marker.gap) ^ 2 then
			return no("marker")
		end
	end
	local low, high = math.huge, -math.huge
	for _, ring in { { 1, 0 }, { 8, 0.5 }, { 16, 1 } } do
		for index = 1, ring[1] do
			local dx, dz = C.polar(index * 360 / ring[1], ring[2] * tree.ground)
			local ground = groundAt(V, L, x + dx, z + dz)
			if not ground then
				return no("water")
			elseif PAVED[ground[2]] then
				return no("paving")
			end
			low, high = math.min(low, ground[1]), math.max(high, ground[1])
		end
	end
	if high - low > V.MAX_SPREAD then
		return no("slope")
	elseif
		thingNear(V, L, x, z, tree.ground, -math.huge)
		or thingNear(V, L, x, z, tree.over, low + CLEAR)
		or thingNear(V, L, x, z, tree.over + CROWN_REACH, high + CROWN)
	then
		return no("building")
	end
	L.fits[key] = { low, high }
	return L.fits[key]
end

-- Discs of a placed group that no other group may touch.
local function discsOf(C, plan)
	local out = {}
	for _, tree in plan.trees do
		table.insert(out, { x = tree.x, z = tree.z, r = tree.over, ground = tree.ground })
	end
	for _, bridge in plan.bridges do
		local dx, dz = C.polar(bridge.direction, 1)
		for t = 0, bridge.length, 10 do
			table.insert(out, { x = bridge.x + dx * t, z = bridge.z + dz * t, r = 9 })
		end
	end
	return out
end

local function tryGroup(V, C, L, template, x, z, turn)
	local c, s = C.polar(turn, 1)
	local low, high, score = math.huge, -math.huge, 0
	for _, tree in template.trees do
		local tx, tz = x + tree.x * c - tree.z * s, z + tree.x * s + tree.z * c
		local fit = treeFits(V, C, L, tree, tx, tz)
		if fit == nil then
			return nil
		end
		low, high = math.min(low, fit[1]), math.max(high, fit[2])
		local nearest = math.huge
		for _, old in L.old do
			nearest = math.min(nearest, (old.rect.x - tx) ^ 2 + (old.rect.z - tz) ^ 2)
		end
		score += math.sqrt(nearest) / #template.trees
	end
	if high - low > V.MAX_SPREAD then
		return nil
	end
	local plan = placeTemplate(C, template, x, z, turn, high + 0.2, #L.plans + 1)
	local fx, fz = C.stairFoot(plan.trees[1], plan.trees[1].yaw)
	local foot = groundAt(V, L, fx, fz)
	if not foot or plan.centre.y - foot[1] > STEP then
		return nil
	end
	local discs = discsOf(C, plan)
	for _, disc in discs do
		if disc.ground == nil and thingNear(V, L, disc.x, disc.z, disc.r, low + CLEAR) then
			return nil
		end
		for _, other in L.discs do
			if (disc.x - other.x) ^ 2 + (disc.z - other.z) ^ 2 < (disc.r + other.r + GROUP_GAP) ^ 2 then
				return nil
			end
		end
	end
	return { plan = plan, discs = discs, score = score }
end

local function findGroups(V, C, L, opts)
	L.plans, L.discs, L.fits, L.heights, L.reasons, L.triangles = {}, {}, {}, {}, {}, 0
	local templates = {}
	for count = 3, 0, -1 do
		local template: any = newTemplate(C, count)
		template.triangles = construct(C, { placeTemplate(C, template, 0, 0, 0, 0, 1) }, nil).triangles
		table.insert(templates, template)
	end
	local steps = math.floor(L.site.radius / GRID)
	for _, template in templates do
		while #L.plans < opts.groups and L.triangles + template.triangles <= opts.triangles do
			local best = nil
			for ix = -steps, steps do
				for iz = -steps, steps do
					for turn = 0, if #template.trees > 1 then 359 else 90, TURN do
						local found =
							tryGroup(V, C, L, template, L.site.x + ix * GRID, L.site.z + iz * GRID, turn)
						if found and (best == nil or found.score < best.score - 0.001) then
							best = found
						end
					end
				end
			end
			if best == nil then
				break
			end
			L.triangles += template.triangles
			table.insert(L.plans, best.plan)
			for _, disc in best.discs do
				table.insert(L.discs, disc)
			end
		end
	end
	return templates[#templates].triangles
end

-- ---------------------------------------------------------------------------------------------- changes

local function storeWhatIsInTheWay(V, L)
	L.storedPlants = {}
	local function hit(x, z, pad, tall)
		for _, disc in L.discs do
			local away = math.sqrt((disc.x - x) ^ 2 + (disc.z - z) ^ 2)
			if (disc.ground and away < disc.ground + pad) or (tall and away < disc.r + pad) then
				return true
			end
		end
		return false
	end
	for _, plant in L.plants do
		if hit(plant.x, plant.z, math.min(plant.pad, 16), plant.tall) then
			table.insert(L.storedPlants, plant.inst)
		end
		V.breathe()
	end
	for _, prop in L.props do
		if prop.loose then
			local ground = groundAt(V, L, prop.x, prop.z)
			local tall = ground and prop.top > ground[1] + CLEAR
			if hit(prop.x, prop.z, math.max(prop.rect.w, prop.rect.d) / 2, tall) then
				prop.gone = true
				table.insert(L.stored, prop.inst)
			end
		end
	end
	-- Effects belong to a prop within 3 studs, otherwise to a removed house within 6 (as in vr_villages).
	for _, inst in V.sortedChildren(L.village:FindFirstChild("Fx")) do
		local x0, x1, z0, z1 = V.bounds(inst)
		if x0 and not holdsMarker(V, inst) then
			local x, z = (x0 + x1) / 2, (z0 + z1) / 2
			local host, distance = nil, 3
			for _, prop in L.props do
				local away = V.rectDistance(prop.rect, x, z)
				if away < distance then
					host, distance = prop, away
				end
			end
			if (host and host.gone) or (host == nil and oldAt(V, L, x, z, 6)) then
				table.insert(L.stored, inst)
			end
		end
	end
end

-- A free place for every container: the root rooms first, then the nearest house, as long as no rule of RealmPlan gets
-- worse. Without one it stays where it was, on the ground. Returns the reason when that is impossible.
local function moveLoot(V, L, chests)
	L.movers, L.moved, L.lootReport, L.authored = table.clone(L.grounded), {}, {}, {}
	local before = V.ruleReport(L.village, {})
	local taken = {}
	for _, inst in L.loot do
		local from = frameOf(inst).Position
		local below = V.MARKER_HEIGHT
		if inst:IsA("Model") then
			below = from.Y - heights(V, inst)
		end
		local free = {}
		for _, chest in chests do
			if not taken[chest] then
				table.insert(free, chest)
			end
		end
		local function rank(chest)
			return (if chest.tier == 0 then 0 else 10000) + (chest.at - from).Magnitude
		end
		table.sort(free, function(a, b)
			return rank(a) < rank(b)
		end)
		local spot = nil
		for _, chest in free do
			L.moved[inst] = { chest.at.X, chest.at.Z }
			local after = V.ruleReport(L.village, L.moved)
			V.breathe()
			if
				after.startsTooClose <= before.startsTooClose
				and after.sitesTooClose <= before.sitesTooClose
			then
				spot = chest
				break
			end
			L.moved[inst] = nil
		end
		local to
		if spot then
			taken[spot] = true
			L.authored[inst] = true
			to = spot.at + Vector3.new(0, below, 0)
		else
			local y = V.groundY(from.X, from.Z)
			for _, disc in L.discs do
				if
					disc.ground
					and (disc.x - from.X) ^ 2 + (disc.z - from.Z) ^ 2 < (disc.ground + MARKER_GAP.LootContainer) ^ 2
				then
					y = nil
				end
			end
			if y == nil then
				return "no place for the loot " .. inst.Name
			end
			to = Vector3.new(from.X, y + below, from.Z)
		end
		table.insert(L.movers, { inst = inst, shift = CFrame.new(to - from) })
		table.insert(
			L.lootReport,
			{ name = inst.Name, house = if spot then spot.site else nil, x = to.X, z = to.Z }
		)
	end
	L.rulesBefore, L.rulesAfter = before, V.ruleReport(L.village, L.moved)
	return nil
end

local function prepare(V, C, name, opts)
	local root = workspace:FindFirstChild(V.ROOT)
	local village = root and root:FindFirstChild(name)
	if village == nil then
		return nil, fail("workspace." .. V.ROOT .. "." .. name .. " is missing")
	end
	local L: any = { name = name, village = village, site = PLACES[name], store = STORE, index = {} }
	readModels(V, L, opts)
	local report: any = { ok = true, village = name, models = L.models, kits = L.kits, stashed = #L.old }
	local function refuse(message)
		report.ok, report.error = false, message
		return nil, report
	end
	if V.recordOf(name, STORE) then
		return refuse(name .. ' is built or half built: clear("' .. name .. '") first')
	elseif village:FindFirstChild(OUT) then
		return refuse(OUT .. " stands in " .. name .. " without a record of this tool")
	elseif V.recordOf(name) or V.recordOf(name, V.SWAP_STORE) then
		return refuse(name .. " has a record of vr_villages or vr_woodswap: clear it there first")
	elseif #L.old == 0 then
		return refuse(name .. " has no house to replace, see models")
	end
	readSurroundings(V, L)
	readMarkers(V, L)
	local smallest = findGroups(V, C, L, opts)
	report.rejected = L.reasons
	if #L.plans == 0 then
		if smallest > opts.triangles then
			return refuse(string.format("one tree has %d triangles, more than the budget", smallest))
		end
		return refuse("no group of trees fits, see rejected")
	end
	storeWhatIsInTheWay(V, L)
	local sink = construct(C, L.plans, nil)
	local problem = moveLoot(V, L, sink.chests)
	if problem then
		return refuse(problem)
	end
	report.groups, report.trees = {}, 0
	for _, plan in L.plans do
		report.trees += #plan.trees
		table.insert(report.groups, {
			trees = #plan.trees,
			x = plan.centre.x,
			y = plan.centre.y,
			z = plan.centre.z,
			turn = plan.turn,
		})
	end
	report.houses, report.triangles, report.triangleBudget = #sink.houses, sink.triangles, opts.triangles
	report.loot, report.guardsGrounded = L.lootReport, #L.grounded
	report.plantsStored, report.thingsStored = #L.storedPlants, #L.stored - #L.old
	report.rulesBefore, report.rulesAfter = L.rulesBefore, L.rulesAfter
	-- The stored things stay in the file: they count in the size before and are not subtracted.
	local stashed = 0
	for _, list in { L.stored, L.storedPlants } do
		for _, inst in list do
			stashed += 1 + #inst:GetDescendants()
		end
	end
	report.stashedInstances = stashed
	-- Nearly every kit mesh carries a SurfaceAppearance.
	report.newInstances = sink.parts + 2 * sink.meshes + sink.lights + report.trees + 1
	for _, plan in L.plans do
		report.newInstances += #plan.bridges
	end
	report.undoMB = (#L.movers * 6 + #L.outside * 3 + #L.stored + #L.storedPlants)
		* V.BYTES_PER_INSTANCE
		/ 1000000
	report.estimatedMB = report.newInstances * V.BYTES_PER_INSTANCE / 1000000 + report.undoMB
	report.hardStopMB = opts.hardStopMB
	return L, report
end

-- ---------------------------------------------------------------------------------------------- record and restore

local function measure(villages, V)
	local out = villages.size()
	if not out.ok then
		return out
	end
	local stash = ServerStorage:FindFirstChild(STORE)
	out.elfStash = 0
	if stash then
		local ok, size = V.megabytes(stash)
		if not ok then
			return fail("size of ServerStorage." .. STORE .. " could not be measured: " .. tostring(size))
		end
		out.elfStash = size
		out.total += size
	end
	return out
end

-- Fingerprint of places, parents, tags and guards of a list of instances and everything in them; the order is not used.
local function checksum(V, list)
	local sum = 0
	local function add(inst)
		local text = { inst:GetFullName(), inst.ClassName }
		if inst:IsA("BasePart") then
			for _, value in { inst.CFrame:GetComponents() } do
				table.insert(text, tostring(math.round(value * 100) + 0))
			end
		end
		local tags = inst:GetTags()
		table.sort(tags)
		table.insert(text, table.concat(tags, " "))
		table.insert(text, tostring(inst:GetAttribute("GuardSite")))
		table.insert(text, tostring(inst:GetAttribute("Authored")))
		local hash = 7
		for _, byte in { string.byte(table.concat(text, "|"), 1, 1000) } do
			hash = (hash * 31 + byte) % 2147483647
		end
		sum = (sum + hash) % 9007199254740881
		V.breathe()
	end
	for _, inst in list do
		add(inst)
		for _, child in inst:GetDescendants() do
			add(child)
		end
	end
	return string.format("%d/%.0f", #list, sum)
end

local function newValue(name, value, parent)
	local out = Instance.new("ObjectValue")
	out.Name = name
	out.Value = value
	out.Parent = parent
end

-- Markers that leave their model and attributes that change; V.restore only knows places. Written before any change.
local function writeOutside(L, record)
	local folder = Instance.new("Folder")
	folder.Name = "Umgehaengt"
	local entries = {}
	local function entryOf(inst)
		if entries[inst] == nil then
			local entry = Instance.new("Folder")
			entry.Name = inst.Name
			newValue("Ziel", inst, entry)
			entry.Parent = folder
			entries[inst] = entry
		end
		return entries[inst]
	end
	for _, item in L.outside do
		newValue("Eltern", item.inst.Parent, entryOf(item.inst))
		if item.guard then
			entryOf(item.inst):SetAttribute("Wache", true) -- it had no GuardSite of its own
		end
	end
	for inst in L.authored do
		if inst:GetAttribute("Authored") ~= true then
			local entry = entryOf(inst)
			entry:SetAttribute("Boden", true)
			entry:SetAttribute("BodenAlt", inst:GetAttribute("Authored"))
		end
	end
	folder.Parent = record
end

-- Puts the markers back into their models. Returns a function that undoes it.
local function putInside(record)
	local undo = {}
	local folder = record:FindFirstChild("Umgehaengt")
	for _, entry in if folder then folder:GetChildren() else {} do
		local target, parent = entry:FindFirstChild("Ziel"), entry:FindFirstChild("Eltern")
		local inst = target and target.Value
		if inst and inst:IsDescendantOf(game) then
			local old = {
				inst = inst,
				parent = inst.Parent,
				guard = inst:GetAttribute("GuardSite"),
				authored = inst:GetAttribute("Authored"),
			}
			table.insert(undo, old)
			if entry:GetAttribute("Wache") then
				inst:SetAttribute("GuardSite", nil)
			end
			if entry:GetAttribute("Boden") then
				inst:SetAttribute("Authored", entry:GetAttribute("BodenAlt"))
			end
			if parent and parent.Value and parent.Value:IsDescendantOf(game) then
				inst.Parent = parent.Value
			end
		end
	end
	return function()
		for _, old in undo do
			old.inst.Parent = old.parent
			old.inst:SetAttribute("GuardSite", old.guard)
			old.inst:SetAttribute("Authored", old.authored)
		end
	end
end

local function removeNew(village)
	local out = village:FindFirstChild(OUT)
	if out == nil then
		return 0
	end
	local count = 1 + #out:GetDescendants()
	out:Destroy()
	return count
end

local function restore(V, name)
	local root = workspace:FindFirstChild(V.ROOT)
	local village = root and root:FindFirstChild(name)
	local record = V.recordOf(name, STORE)
	if record == nil then
		if village and village:FindFirstChild(OUT) then
			return fail(name .. " has new trees but no record: nothing was changed")
		end
		return { ok = true, removed = 0, restored = 0, returned = 0, lost = 0, verified = true }
	elseif village == nil then
		return fail("cannot restore " .. name .. ": workspace." .. V.ROOT .. "." .. name .. " is missing")
	end
	local expected = record:GetAttribute("Pruefsumme")
	local list = {}
	for _, box in record:FindFirstChild("Lager"):GetChildren() do
		for _, inst in box:FindFirstChild("Dinge"):GetChildren() do
			table.insert(list, inst)
		end
	end
	for _, entry in record:FindFirstChild("Bewegt"):GetChildren() do
		local inst = entry:FindFirstChild("Ziel").Value
		if inst then
			table.insert(list, inst)
		end
	end
	-- An interrupted build has not stored everything yet; the rest still stands at its old place.
	local undo = putInside(record)
	local waiting = record:FindFirstChild("Vorgemerkt")
	local known = {}
	for _, inst in list do
		known[inst] = true
	end
	for _, value in if waiting then waiting:GetChildren() else {} do
		if value.Value and not known[value.Value] then
			known[value.Value] = true
			table.insert(list, value.Value)
		end
	end
	local result = V.restore(name, { store = STORE, remove = removeNew })
	if not result.ok then
		undo()
		return result
	end
	result.verified = result.lost == 0
		and (result.kept or 0) == 0
		and village:FindFirstChild(OUT) == nil
		and checksum(V, list) == expected
	if not result.verified then
		result.ok = false
		result.error = name
			.. " was put back, but it differs from the state before the build (moved, changed or deleted meanwhile): "
			.. string.format("%d lost, %d not returned", result.lost, result.kept or 0)
	end
	return result
end

-- ---------------------------------------------------------------------------------------------- build

local function markerSet(V)
	local set, count = {}, 0
	for _, tag in V.MARKER_TAGS do
		for _, point in V.pointsOf(tag) do
			set[tag] = set[tag] or {}
			set[tag][point.inst] = true
			count += 1
		end
	end
	return set, count
end

local function buildLocked(villages, V, C, name, opts)
	local L, report = prepare(V, C, name, opts)
	if L == nil then
		return report
	elseif ServerStorage:FindFirstChild(C.LIB) == nil then
		return fail("ServerStorage." .. C.LIB .. " is missing: run KitPlace.prepare()")
	end
	local before = measure(villages, V)
	report.sizeBefore = before
	if not before.ok then
		return fail(
			"refused: the size cannot be measured, so the hard stop cannot be checked: " .. before.error
		)
	elseif before.total + report.estimatedMB >= opts.hardStopMB then
		return fail(
			string.format(
				"refused: %.1f MB and about %.1f MB more, the hard stop is %g MB",
				before.total,
				report.estimatedMB,
				opts.hardStopMB
			)
		)
	end
	local out = Instance.new("Folder")
	out.Name = OUT
	local made, message = pcall(construct, C, L.plans, out)
	if not made then
		out:Destroy()
		return fail(tostring(message))
	end
	local measured, newMB = V.megabytes(out)
	if not measured then
		out:Destroy()
		return fail("refused: the size of the new trees cannot be measured: " .. tostring(newMB))
	end
	report.newMB = newMB
	local total = before.total + newMB + report.undoMB
	if total >= opts.hardStopMB then
		out:Destroy()
		return fail(
			string.format(
				"refused: the map would measure %.1f MB, the hard stop is %g MB",
				total,
				opts.hardStopMB
			)
		)
	end
	local all = {}
	local waiting = Instance.new("Folder")
	waiting.Name = "Vorgemerkt"
	for _, list in { L.stored, L.storedPlants } do
		for _, inst in list do
			table.insert(all, inst)
			newValue("Ding", inst, waiting)
		end
	end
	for _, mover in L.movers do
		table.insert(all, mover.inst)
	end
	local sum = checksum(V, all)
	local record = V.writeRecord(L, {})
	if record == nil then
		out:Destroy()
		return fail(name .. ' got a record in the meantime: clear("' .. name .. '") first')
	end
	record:SetAttribute("Pruefsumme", sum)
	waiting.Parent = record
	writeOutside(L, record)
	local setBefore, countBefore = markerSet(V)
	local ok, problem = pcall(function()
		local home = L.village:FindFirstChild("Markers") or L.village
		for _, item in L.outside do
			if item.guard then
				item.inst:SetAttribute("GuardSite", item.guard)
			end
			item.inst.Parent = home
		end
		for inst in L.authored do
			inst:SetAttribute("Authored", true)
		end
		V.store(record, L.storedPlants, "plant")
		V.store(record, L.stored, "other")
		out.Parent = L.village
		for _, mover in L.movers do
			if mover.inst:IsA("Model") then
				mover.inst:PivotTo(mover.shift * mover.inst:GetPivot())
			else
				mover.inst.CFrame = mover.shift * mover.inst.CFrame
			end
		end
		-- The very same loot, guard, start and exit markers must be in the world: none stored away, none new.
		local setAfter, countAfter = markerSet(V)
		local same = countAfter == countBefore
		for tag, set in setBefore do
			for inst in set do
				same = same and setAfter[tag] ~= nil and setAfter[tag][inst] == true
			end
		end
		if not same then
			error("the loot containers or guard markers differ after the build", 0)
		end
		report.sizeAfter = measure(villages, V)
		if report.sizeAfter.ok and report.sizeAfter.total >= opts.hardStopMB then
			error(
				string.format(
					"the map measures %.1f MB, the hard stop is %g MB",
					report.sizeAfter.total,
					opts.hardStopMB
				),
				0
			)
		end
	end)
	if not ok then
		if out.Parent == nil then
			out:Destroy()
		end
		local ran, undone = pcall(restore, V, name)
		if not ran or not undone.ok then
			local why = if ran then undone.error else undone
			return fail("NOT rolled back (" .. tostring(why) .. "): " .. tostring(problem))
		end
		return fail("rolled back: " .. tostring(problem))
	end
	record:SetAttribute("State", "done")
	return report
end

-- ---------------------------------------------------------------------------------------------- public functions

-- work(villages, shared, city) with every error as a result.
local function guarded(name, work)
	local ok, result = pcall(function()
		if name ~= nil and PLACES[name] == nil then
			return fail("unknown village " .. tostring(name))
		end
		local villages = mounted("Villages", "vr_villages.luau")
		local problem = villages.shared.guardRun()
		return if problem
			then fail(problem)
			else work(villages, villages.shared, mounted("ElfCity", "vr_elfcity.luau").shared)
	end)
	return if ok then result else fail(tostring(result))
end

function M.plan(name, opts)
	return guarded(name, function(_, V, C)
		local checked = readOpts(opts)
		if name then
			local _, report = prepare(V, C, name, checked)
			return report
		end
		local out = { ok = true, villages = {} }
		for _, id in ORDER do
			local _, report = prepare(V, C, id, checked)
			out.villages[id] = report
			if not report.ok then
				out.ok = false
				out.error = (if out.error then out.error .. "; " else "") .. report.error
			end
		end
		return out
	end)
end

function M.build(name, opts)
	return guarded(name or "", function(villages, V, C)
		local checked = readOpts(opts)
		return V.withLock(function()
			return buildLocked(villages, V, C, name, checked)
		end)
	end)
end

function M.clear(name)
	return guarded(name or "", function(_, V)
		return V.withLock(function()
			return restore(V, name)
		end)
	end)
end

function M.size()
	return guarded(nil, measure)
end

return M
