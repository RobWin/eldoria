--[[
	Eldoria - turns an elven village of "Vier Reiche" into a village in a tall, dense forest: giant trees with houses,
	winding paths, forest floor, undergrowth, lanterns, campfires, falling leaves (Studio tool, NOT shipped, not mapped in any
	project file).

	  local S = require(game.ServerStorage._VR_Tools.Showcase)
	  S.plan("village_silberwurzel")    counts only, writes nothing
	  S.build("village_silberwurzel")   refused while a record of this tool exists for the village
	  S.clear("village_silberwurzel")   puts everything back -> verified, also after an interrupted build

	MOUNT   in ServerStorage._VR_Tools:  Showcase = this file, Villages = vr_villages.luau, ElfCity = vr_elfcity.luau.
	        In ServerStorage: VR_KitLib (KitPlace.prepare()).
	OPTS    { triangles = 1200000, homeTriangles = 320000, trees = 900, plants = 2500, hardStopMB = 103,
	          keep = { ["kit name"] = true }, swap = { ["kit name"] = true } }   keep and swap overrule the choice of houses.
	RESULT  { ok = true, ... } or { ok = false, error = text }. Edit mode only, deterministic.

	HOUSES  Elves live in giant trees: every house of <village>.Buildings goes to the stash, groups of giant trees from the
	elf city (stairs from the ground, bridges between the trees) take their place. Walls, gates, towers, keeps, wells, markets
	and unknown kits stay and are listed with the reason. Trees of vr_elfvillage (Elfenbaeume) stay and get paths.
	MARKERS No marker is made, copied or stored away. Loot of a removed house goes into a new house, otherwise to free
	ground close by. Guards that stood up in a removed house come to the ground. The same marker instances have to be in the
	world afterwards, otherwise everything is rolled back.
	TRIANGLES  "Equivalent": homes and lanterns count in full, forest trees and plants with the detail level of their distance
	from the village centre (full, LOD1, LOD2 of assets/specs). fullTriangles is the sum without any detail levels.
	RECORD  ServerStorage.VR_Showcase.<name>, complete before the first change: where every stored thing and moved marker
	was, and a copy of the terrain. clear() pastes that copy, so terrain edits made after build() in this area are lost.
	ORDER   After vr_elfvillage. clear() here before ElfVillage.clear(). Then ForestScatter.bake() again: its masks do not
	know the new trunks and paths.
	Lune test: tests/studio-tools/showcase.test.luau
]]

local M = {}

local ServerStorage = game:GetService("ServerStorage")
local NAME, OLD_HOMES = "VR_Showcase", "Elfenbaeume"
local MAT = Enum.Material

local PLACES = {
	village_silberwurzel = {
		x = -4708,
		z = -2898,
		radius = 450,
		homes = 180, -- giant trees stand within this radius
		seed = 4708,
		roads = { "28:-4582,-2738,-4500,-2625,-4375,-2375" }, -- vr_landscape.ROADS within the radius
	},
}

local TRIANGLES, HOME_TRIANGLES, MAX_TREES, MAX_PLANTS, HARD_STOP_MB = 1200000, 320000, 900, 2500, 103
local LOD_NEAR, LOD_FAR = 130, 260 -- studs from the centre
local TREE_SHARE = 0.68 -- of the triangles that homes and lanterns leave
local CELL, INDEX, STEP = 4, 32, 8 -- terrain voxel, cell of the indexes, step of the path search
local RING = 120 -- the closed forest begins here
local MAX_CROWN = 34 -- crown radius
local PATH_HALF = 4.6
local LAMP_GAP, MAX_LAMPS, LAMP_RANGE, FIRES = 40, 44, 24, 3
local BYTES = 55 -- per instance, as in vr_villages
local HOME_CLEAR, CROWN_FROM, CROWN_REACH, GROUP_GAP = 12, 60, 20, 4 -- as in vr_elfvillage
local MARKER_GAP = { LootContainer = 10, EnemyCamp = 22, RunStart = 30, SpawnZone = 30, ExtractionPoint = 30 }

local SOFT = { [MAT.Grass] = true, [MAT.LeafyGrass] = true, [MAT.Ground] = true, [MAT.Mud] = true }
local PAVED = {
	[MAT.Cobblestone] = true,
	[MAT.Pavement] = true,
	[MAT.Brick] = true,
	[MAT.Concrete] = true,
	[MAT.Limestone] = true,
}

-- id, weight. Triangles are the upper bound of the broadleaf uploads: vr_forestscatter.unify() may have swapped meshes.
local TREES = {
	{ "env-veg-silverleaf-tree-a-v2", 28 },
	{ "env-veg-silverleaf-tree-b", 20 },
	{ "env-veg-oak-a-v2", 16 },
	{ "env-veg-oak-b", 20 },
	{ "env-veg-birch-a-v2", 12 },
	{ "env-veg-birch-b", 4 },
}
local TREE_LODS = { 3800, 1300, 850 }

-- { triangles of the three detail levels, weight at path edges, weight at trunks, scale from, to, lie, solid }
local PLANTS = {
	["fern-a"] = { { 594, 297, 81 }, 12, 14, 1, 1.7, "stand" },
	["fern-b"] = { { 888, 444, 108 }, 5, 8, 0.8, 1.4, "stand" },
	["moss-patch"] = { { 80, 80, 80 }, 12, 26, 0.8, 1.5, "flat" },
	["root-patch"] = { { 557, 350, 152 }, 0, 12, 0.8, 1.4, "flat" },
	["silver-roots"] = { { 557, 350, 152 }, 0, 9, 0.8, 1.4, "flat" },
	["silver-grass-a"] = { { 260, 78, 54 }, 24, 16, 0.9, 1.6, "stand" },
	["grass-tuft-b"] = { { 444, 234, 60 }, 12, 6, 0.9, 1.6, "stand" },
	["spirit-lily"] = { { 372, 200, 100 }, 7, 2, 0.8, 1.2, "stand" },
	["moonbell"] = { { 1476, 474, 316 }, 2, 1, 0.8, 1.2, "stand" },
	["mushroom-cluster"] = { { 1248, 938, 204 }, 1, 3, 0.8, 1.3, "stand" },
	["env-veg-holly-a"] = { { 2312, 260, 120 }, 0.5, 1, 0.8, 1.2, "stand" },
	["env-veg-lumen-hazel"] = { { 1072, 356, 160 }, 3, 4, 0.8, 1.2, "stand" },
	["env-veg-sapling-silver"] = { { 741, 465, 383 }, 3, 5, 0.8, 1.5, "stand" },
	["env-greenvale-bush"] = { { 1104, 240, 80 }, 5, 5, 0.8, 1.3, "stand" },
	["env-greenvale-log"] = { { 216, 124, 60 }, 2, 4, 0.9, 1.5, "log", true },
	["env-greenvale-rock-a"] = { { 480, 120, 60 }, 4, 4, 0.7, 1.5, "stand", true },
	["env-greenvale-stump"] = { { 184, 112, 40 }, 2, 3, 0.9, 1.5, "stand", true },
}
local PLANT_ORDER = {}
for id in PLANTS do
	table.insert(PLANT_ORDER, id)
end
table.sort(PLANT_ORDER)

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end
-- One palette per area; noise with a long wave decides which.
local LEAVES = {
	green = { rgb(78, 112, 52), rgb(92, 128, 58), rgb(70, 104, 50), rgb(104, 136, 66) },
	gold = { rgb(186, 158, 70), rgb(172, 150, 66), rgb(158, 148, 64) },
	silver = { rgb(146, 166, 134), rgb(134, 156, 124), rgb(124, 148, 110) },
	autumn = { rgb(180, 124, 58), rgb(166, 112, 54), rgb(176, 142, 62) },
}

-- Never a house (parts of a kit name or whole roles), and what makes an unknown kit a house.
local FIXED = {}
for word in
	string.gmatch(
		"wall walls keep gate gatehouse tower castle crownkeep well market stall shrine statue landmark",
		"%a+"
	)
do
	FIXED[word] = true
end
local HOUSE = {}
for word in string.gmatch("house hut cottage inn hall barn home lodge church workshop smithy tent", "%a+") do
	HOUSE[word] = true
end
local PLACEHOLDERS = { "placeholder-elf-garden", "placeholder-elf-moon-pool", "placeholder-elf-statue" }
local GARISH = { "moon-willow", "starberry", "blossom" }
local LEAFY = { "leaves", "foliage", "strands", "climbers", "limb" }

local function fail(message)
	return { ok = false, error = message }
end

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
		triangles = TRIANGLES,
		homeTriangles = HOME_TRIANGLES,
		trees = MAX_TREES,
		plants = MAX_PLANTS,
		hardStopMB = HARD_STOP_MB,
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

-- ---------------------------------------------------------------------------------------------- small helpers

local function newRng(seed)
	local state = seed % 2147483647 + 1
	local rng = {}
	function rng.float()
		state = state * 48271 % 2147483647
		return state / 2147483647
	end
	function rng.range(low, high)
		return low + (high - low) * rng.float()
	end
	-- list of { value, weight }
	function rng.pick(list)
		local total = 0
		for _, row in list do
			total += row[2]
		end
		local at = rng.float() * total
		for _, row in list do
			at -= row[2]
			if at <= 0 then
				return row[1]
			end
		end
		return list[#list][1]
	end
	return rng
end

local function verticalHalf(part)
	local cf, size = part.CFrame, part.Size
	return (
		math.abs(cf.RightVector.Y) * size.X
		+ math.abs(cf.UpVector.Y) * size.Y
		+ math.abs(cf.LookVector.Y) * size.Z
	) / 2
end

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

-- Any tag at all, e.g. of a searchable or a door.
local function holdsTag(inst)
	if #inst:GetTags() > 0 then
		return true
	end
	for _, child in inst:GetDescendants() do
		if #child:GetTags() > 0 then
			return true
		end
	end
	return false
end

local function hasWord(name, words)
	for _, word in words do
		if string.find(name, word, 1, true) then
			return true
		end
	end
	return false
end

-- Discs { x, z, r } found by distance.
local function newIndex(V)
	local cells, widest = {}, 0
	local index = { count = 0 }
	function index.add(x, z, r, extra)
		local key = V.cellKey(math.floor(x / INDEX), math.floor(z / INDEX))
		cells[key] = cells[key] or {}
		table.insert(cells[key], { x = x, z = z, r = r, extra = extra })
		widest = math.max(widest, r)
		index.count += 1
	end
	-- Is anything closer than gap to the edge of a disc? With a gap function: gap(disc).
	function index.near(x, z, gap)
		local reach = gap + widest
		for ix = math.floor((x - reach) / INDEX), math.floor((x + reach) / INDEX) do
			for iz = math.floor((z - reach) / INDEX), math.floor((z + reach) / INDEX) do
				for _, disc in cells[V.cellKey(ix, iz)] or {} do
					if (disc.x - x) ^ 2 + (disc.z - z) ^ 2 < (disc.r + gap) ^ 2 then
						return disc
					end
				end
			end
		end
		return nil
	end
	return index
end

local function inReach(L, x, z, more)
	return (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 <= (L.site.radius + more) ^ 2
end

-- Height and material of the ground, once per 4 x 4 studs; false = wet or no ground.
local function groundAt(V, L, x, z)
	local ix, iz = math.floor(x / CELL), math.floor(z / CELL)
	local key = V.cellKey(ix, iz)
	local found = L.heights[key]
	if found == nil then
		local y, material = V.groundY((ix + 0.5) * CELL, (iz + 0.5) * CELL)
		found = if y then { y, material } else false
		L.heights[key] = found
	end
	return found
end

-- ---------------------------------------------------------------------------------------------- groups of giant trees

-- newTemplate, placeTemplate and construct as in vr_elfvillage.luau, which keeps them private.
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
		tree.ground = tree.inner + 9
		tree.over = math.max(tree.outer + 6, tree.house + C.ROOF_DEEP)
	end
	return { trees = trees, bridges = bridges }
end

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
		copy.id = "Schauplatzbaum_" .. number .. "_" .. index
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
		copy.id = "Schauplatzbruecke_" .. number .. "_" .. index
		copy.x, copy.z = x + bridge.x * c - bridge.z * s, z + bridge.x * s + bridge.z * c
		copy.direction = bridge.direction + turn
		plan.bridges[index] = copy
	end
	return plan
end

local function construct(C, plans, root)
	local sink = C.newSink(root)
	function sink.camp() end
	function sink.chest(site, at, _, tier)
		table.insert(
			sink.chests,
			{ site = site, at = at, tier = if string.sub(site, -7) == "_Wurzel" then 0 else tier }
		)
	end
	for _, plan in plans do
		for _, tree in plan.trees do
			C.buildTree(sink, plan, tree)
		end
		for _, bridge in plan.bridges do
			C.buildBridge(sink, plan, bridge)
		end
	end
	return sink
end

-- ---------------------------------------------------------------------------------------------- the village as it is

-- Is this building a house that goes? Otherwise also the reason.
local function choose(V, kit, role, opts)
	if opts.keep[kit] then
		return false, "opts.keep"
	elseif opts.swap[kit] then
		return true, nil
	elseif role and FIXED[role] then
		return false, "role " .. tostring(role)
	end
	local house = role ~= nil and HOUSE[role] == true
	for _, word in string.split(kit, "-") do
		if FIXED[word] then
			return false, "part of the name: " .. word
		end
		house = house or HOUSE[word] == true
	end
	if house or string.sub(kit, 1, 13) == "env-elf-tree-" or V.isHumanKit(kit) then
		return true, nil
	end
	return false, "not known as a house"
end

-- Turquoise, blue, pink or red leaves that are plain part colour.
local function garishColour(V, inst)
	local garish = false
	V.eachPart(inst, function(part)
		if part:IsA("MeshPart") and part:FindFirstChildOfClass("SurfaceAppearance") == nil then
			local c = part.Color
			local high, low = math.max(c.R, c.G, c.B), math.min(c.R, c.G, c.B)
			local range = high - low
			if high > 0.25 and range / high > 0.2 then
				local hue
				if high == c.R then
					hue = 60 * ((c.G - c.B) / range % 6)
				elseif high == c.G then
					hue = 60 * ((c.B - c.R) / range + 2)
				else
					hue = 60 * ((c.R - c.G) / range + 4)
				end
				if (hue >= 155 and hue < 345) or ((hue >= 345 or hue < 18) and range / high > 0.45) then
					garish = true
				end
			end
		end
	end)
	return garish
end

-- L.stash = everything that is stored away, never one thing inside another.
local function addStash(L, inst, reason)
	local at = inst
	while at ~= nil and at ~= workspace do
		if L.stashed[at] then
			return false
		end
		at = at.Parent
	end
	L.stashed[inst] = true
	table.insert(L.stash, inst)
	L.counts[reason] = (L.counts[reason] or 0) + 1
	return true
end

local function readHouses(V, L, opts)
	L.old, L.models = {}, {}
	for _, model in V.sortedChildren(L.village:FindFirstChild("Buildings")) do
		local kit, role = V.kitOf(model) or model.Name, model:GetAttribute("Role")
		if not hasWord(model.Name, PLACEHOLDERS) then
			local yes, why = choose(V, kit, role, opts)
			local x0, x1, z0, z1 = V.bounds(model)
			if yes and isMarker(V, model) then
				yes, why = false, "is a marker itself"
			elseif yes and x0 == nil then
				yes, why = false, "has no parts"
			end
			table.insert(L.models, { model = model.Name, kit = kit, stash = yes, why = why })
			if yes then
				local building = V.readBuilding(model)
				local low, high = heights(V, model)
				table.insert(L.old, {
					model = model,
					low = low,
					high = high,
					rect = if building
						then building.rect
						else V.newRect((x0 + x1) / 2, (z0 + z1) / 2, 0, x1 - x0, z1 - z0),
				})
				addStash(L, model, "houses")
			end
		end
		V.breathe()
	end
end

-- The removed house that this point lies in, or nil. Points on a deck high above it do not.
local function oldAt(V, L, at, reach)
	for _, old in L.old do
		if at.Y > old.low - 3 and at.Y < old.high + 3 and V.rectDistance(old.rect, at.X, at.Z) < reach then
			return old
		end
	end
	return nil
end

local function readSurroundings(V, L)
	local root = L.village.Parent
	-- Placeholders wherever they are in the village and around it, barrels of the village.
	for _, inst in root:GetDescendants() do
		local parent = inst.Parent
		-- Whole things only, not a barrel on a cart or a mesh inside a barrel.
		local whole = not parent:IsA("BasePart")
			and (not parent:IsA("Model") or parent.Parent == root or parent.Parent == L.village)
		if whole and (inst:IsA("Model") or inst:IsA("BasePart")) then
			local lower = string.lower(inst.Name)
			local placeholder = hasWord(lower, PLACEHOLDERS)
			if placeholder or string.find(lower, "barrel", 1, true) then
				local x0, x1, z0, z1 = V.bounds(inst)
				if x0 and inReach(L, (x0 + x1) / 2, (z0 + z1) / 2, 0) then
					local at = inst
					local inBuildings = false
					while at ~= root do
						inBuildings = inBuildings or at.Name == "Buildings" or at.Name == OLD_HOMES
						at = at.Parent
					end
					if holdsTag(inst) then
						L.counts.taggedKept = (L.counts.taggedKept or 0) + 1
					elseif placeholder or not inBuildings then
						addStash(L, inst, if placeholder then "placeholders" else "barrels")
					end
				end
			end
		end
		V.breathe()
	end
	-- Props and effects of the removed houses.
	for name, reach in { Props = 0.5, Fx = 6 } do
		for _, inst in V.sortedChildren(L.village:FindFirstChild(name)) do
			local x0, x1, z0, z1 = V.bounds(inst)
			if x0 and not holdsMarker(V, inst) then
				local low = heights(V, inst)
				if oldAt(V, L, Vector3.new((x0 + x1) / 2, low, (z0 + z1) / 2), reach) then
					addStash(L, inst, "props")
				end
			end
		end
	end
	-- Loose nature. L.plants = what may be stored when it is in the way, L.solidNature = what stays an obstacle.
	L.plants, L.solidNature = {}, {}
	V.eachPlant(L.name, function(inst, x, z, pad, whole)
		if not inReach(L, x, z, 60) then
			return
		elseif whole or holdsMarker(V, inst) then
			table.insert(L.solidNature, inst)
			return
		end
		local low, high = heights(V, inst)
		local tall = high - low > 12
		local name = string.lower(inst.Name)
		if inReach(L, x, z, 0) and (hasWord(name, GARISH) or (tall and garishColour(V, inst))) then
			addStash(L, inst, "garish")
		else
			table.insert(L.plants, { inst = inst, x = x, z = z, pad = pad, tall = tall })
		end
	end)
end

-- Everything built: L.index = cells of { rect, low, top }.
local function readThings(V, L)
	L.index, L.wide = {}, 0
	local function add(part)
		local p, hx, hz = part.CFrame.Position, V.horizontalHalf(part)
		local wide = math.max(hx, hz)
		if
			not inReach(L, p.X, p.Z, 60 + wide)
			or (part.Transparency >= 0.99 and not part.CanCollide)
			or (not part.CanCollide and hasWord(string.lower(part.Name), LEAFY))
		then
			return
		elseif wide >= 256 then
			L.wide += 1
			return
		end
		local half = verticalHalf(part)
		local thing = { rect = partRect(V, part), low = p.Y - half, top = p.Y + half }
		for ix = math.floor((p.X - hx) / INDEX), math.floor((p.X + hx) / INDEX) do
			for iz = math.floor((p.Z - hz) / INDEX), math.floor((p.Z + hz) / INDEX) do
				local key = V.cellKey(ix, iz)
				L.index[key] = L.index[key] or {}
				table.insert(L.index[key], thing)
			end
		end
	end
	local function walk(inst)
		if L.stashed[inst] then
			return
		elseif inst:IsA("BasePart") and not inst:IsA("Terrain") then
			add(inst)
		end
		V.breathe()
		for _, child in inst:GetChildren() do
			walk(child)
		end
	end
	local skip = {
		VierReiche_Natur = true,
		VierReiche_Kulisse = true,
		Ambiente_VierReiche = true,
		EldoriaForestFloor = true,
		EldoriaForestTrees = true,
		[NAME] = true,
	}
	for _, root in workspace:GetChildren() do
		if root.Name == V.ROOT then
			for _, child in root:GetChildren() do
				if child.Name ~= "Umgebung_" .. L.name and string.sub(child.Name, 1, 7) ~= "forest_" then
					walk(child)
				end
			end
		elseif not skip[root.Name] and not root:IsA("Terrain") and not root:IsA("Camera") then
			walk(root)
		end
	end
	for _, inst in L.solidNature do
		walk(inst)
	end
end

-- Something within r of the point that reaches into the heights from..to?
local function thingNear(V, L, x, z, r, from, to)
	for ix = math.floor((x - r) / INDEX), math.floor((x + r) / INDEX) do
		for iz = math.floor((z - r) / INDEX), math.floor((z + r) / INDEX) do
			for _, thing in L.index[V.cellKey(ix, iz)] or {} do
				if thing.top > from and thing.low < to and V.rectDistance(thing.rect, x, z) < r then
					return thing
				end
			end
		end
	end
	return nil
end

-- Same rule as guardOf() in src/server/RealmLayout.luau: the first ancestor that is the site of a camp.
local function inheritedGuard(inst, sites)
	local own = inst:GetAttribute("GuardSite")
	local ancestor = if type(own) == "string" and own ~= "" then nil else inst.Parent
	while ancestor ~= nil and ancestor ~= workspace do
		if sites[ancestor.Name] then
			return ancestor.Name
		end
		ancestor = ancestor.Parent
	end
	return nil
end

-- L.moves[inst] = { inst, home = true | nil, guard, authored, shift }, L.loot = containers that lose their house.
local function readMarkers(V, L)
	L.moves, L.loot, L.markers, L.grounded = {}, {}, {}, 0
	local function moveOf(inst)
		L.moves[inst] = L.moves[inst] or { inst = inst }
		return L.moves[inst]
	end
	local function insideStash(inst)
		local at = inst.Parent
		while at ~= nil and at ~= workspace do
			if L.stashed[at] then
				return true
			end
			at = at.Parent
		end
		return false
	end
	local function ground(inst, inside)
		local p = frameOf(inst).Position
		local y = V.groundY(p.X, p.Z)
		if y and p.Y > y + 4 and (inside or oldAt(V, L, p, 0.5)) then
			moveOf(inst).shift = Vector3.new(0, y + V.MARKER_HEIGHT - p.Y, 0)
			L.grounded += 1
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
			local inside = insideStash(inst)
			if inside and not isMarker(V, inst.Parent) then
				local move = moveOf(inst)
				move.home, move.guard = true, inheritedGuard(inst, sites)
			end
			local mine = inst:IsDescendantOf(L.village)
			local p = frameOf(inst).Position
			if tag == "LootContainer" and mine and (inside or oldAt(V, L, p, 0.5)) then
				table.insert(L.loot, inst)
			else
				local y = V.groundY(p.X, p.Z)
				if y == nil or p.Y < y + 20 or inside then -- higher ones stand on a deck
					table.insert(L.markers, { x = p.X, z = p.Z, gap = MARKER_GAP[tag] or 10 })
				end
				if tag ~= "LootContainer" and mine then
					ground(inst, inside)
				end
				for _, child in if tag == "EnemyCamp" then inst:GetChildren() else {} do
					if child.Name == "SpawnPoint" and child:IsA("BasePart") then
						local q = child.CFrame.Position
						table.insert(L.markers, { x = q.X, z = q.Z, gap = 8 })
						if mine and inst:IsA("BasePart") then -- a Model takes its children along
							ground(child, inside)
						end
					end
				end
			end
		end
	end
	table.sort(L.loot, function(a, b)
		local p, q = frameOf(a).Position, frameOf(b).Position
		if a.Name ~= b.Name then
			return a.Name < b.Name
		end
		return if p.X ~= q.X then p.X < q.X else p.Z < q.Z
	end)
end

-- ---------------------------------------------------------------------------------------------- places for the giants

local function homeFits(V, L, tree, x, z)
	local key = string.format("%s,%.1f,%.1f", tree.kind, x, z)
	local known = L.fits[key]
	if known ~= nil then
		return known or nil
	end
	V.breathe()
	L.fits[key] = false
	if L.roads.near(x, z, tree.ground) or (x - L.site.x) ^ 2 + (z - L.site.z) ^ 2 > L.site.homes ^ 2 then
		return nil
	end
	for _, marker in L.markers do
		if (marker.x - x) ^ 2 + (marker.z - z) ^ 2 < (tree.ground + math.min(marker.gap, 15)) ^ 2 then
			return nil
		end
	end
	local low, high = math.huge, -math.huge
	for ring = 0, 2 do
		for index = 1, 8 * math.max(ring, 0.125) do
			local a = index * 2 * math.pi / (8 * math.max(ring, 0.125))
			local out = ring / 2 * tree.ground
			local ground = groundAt(V, L, x + math.cos(a) * out, z + math.sin(a) * out)
			if not ground or PAVED[ground[2]] then
				return nil
			end
			low, high = math.min(low, ground[1]), math.max(high, ground[1])
		end
	end
	if
		high - low > V.MAX_SPREAD
		or thingNear(V, L, x, z, tree.ground, -math.huge, math.huge)
		or thingNear(V, L, x, z, tree.over, low + HOME_CLEAR, math.huge)
		or thingNear(V, L, x, z, tree.over + CROWN_REACH, high + CROWN_FROM, math.huge)
	then
		return nil
	end
	L.fits[key] = { low, high }
	return L.fits[key]
end

local function tryHome(V, C, L, template, x, z, turn)
	local c, s = C.polar(turn, 1)
	local low, high, score = math.huge, -math.huge, 0
	for _, tree in template.trees do
		local tx, tz = x + tree.x * c - tree.z * s, z + tree.x * s + tree.z * c
		local fit = homeFits(V, L, tree, tx, tz)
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
	if not foot or plan.centre.y - foot[1] > 2 then
		return nil
	end
	local discs = {}
	for _, tree in plan.trees do
		table.insert(discs, { x = tree.x, z = tree.z, r = tree.over, ground = tree.ground })
	end
	for _, bridge in plan.bridges do
		local dx, dz = C.polar(bridge.direction, 1)
		for t = 0, bridge.length, 10 do
			local bx, bz = bridge.x + dx * t, bridge.z + dz * t
			if thingNear(V, L, bx, bz, 9, low + HOME_CLEAR, math.huge) then
				return nil
			end
			table.insert(discs, { x = bx, z = bz, r = 9 })
		end
	end
	for _, disc in discs do
		for _, other in L.discs do
			if (disc.x - other.x) ^ 2 + (disc.z - other.z) ^ 2 < (disc.r + other.r + GROUP_GAP) ^ 2 then
				return nil
			end
		end
	end
	return { plan = plan, discs = discs, score = score, foot = { fx, fz } }
end

local function findHomes(V, C, L, opts)
	L.plans, L.discs, L.feet, L.fits, L.homeTriangles, L.homes = {}, {}, {}, {}, 0, 0
	if #L.old == 0 then
		return
	end
	local steps = math.floor(L.site.homes / 20)
	for count = 3, 0, -1 do
		local template = newTemplate(C, count)
		local dry = construct(C, { placeTemplate(C, template, 0, 0, 0, 0, 1) }, nil)
		while L.homes < #L.old and L.homeTriangles + dry.triangles <= opts.homeTriangles do
			local best = nil
			for ix = -steps, steps do
				for iz = -steps, steps do
					for turn = 0, if count > 0 then 330 else 90, 30 do
						local found = tryHome(V, C, L, template, L.site.x + ix * 20, L.site.z + iz * 20, turn)
						if found and (best == nil or found.score < best.score - 0.001) then
							best = found
						end
					end
				end
			end
			if best == nil then
				break
			end
			L.homeTriangles += dry.triangles
			L.homes += #dry.houses
			table.insert(L.plans, best.plan)
			for index, tree in best.plan.trees do
				local foot = if index == 1 then best.foot else { tree.x, tree.z }
				table.insert(
					L.feet,
					{ foot[1], foot[2], if index == 1 then 24 else tree.ground + 16, index == 1 }
				)
			end
			table.move(best.discs, 1, #best.discs, #L.discs + 1, L.discs)
		end
	end
end

-- Existing nature below the giants and on the paths goes to the stash, the trunks that stay are kept in L.trunks.
local function clearNature(V, L)
	L.trunks = newIndex(V)
	for _, plant in L.plants do
		local hit = false
		for _, disc in L.discs do
			local away = math.sqrt((disc.x - plant.x) ^ 2 + (disc.z - plant.z) ^ 2) - math.min(plant.pad, 16)
			hit = hit or (disc.ground ~= nil and away < disc.ground) or (plant.tall and away < disc.r)
		end
		if hit or L.path.near(plant.x, plant.z, if plant.tall then 2 else 0) then
			addStash(L, plant.inst, "plantsInTheWay")
		elseif plant.tall then
			L.trunks.add(plant.x, plant.z, 0, true)
		end
		V.breathe()
	end
end

-- Dry, open ground near a point: nothing built up to 10 studs high, no giant tree.
local function openGround(V, L, x, z, r)
	local ground = groundAt(V, L, x, z)
	if not ground or thingNear(V, L, x, z, r, ground[1] + 0.6, ground[1] + 10) then
		return nil
	end
	for _, disc in L.discs do
		if disc.ground and (disc.x - x) ^ 2 + (disc.z - z) ^ 2 < (disc.ground + r) ^ 2 then
			return nil
		end
	end
	return ground
end

-- visit(x, z) in rings around a point until it returns something.
local function spiral(x, z, reach, step, visit)
	for out = 0, reach, step do
		local count = math.max(1, math.floor(2 * math.pi * out / step))
		for index = 0, count - 1 do
			local a = index * 2 * math.pi / count
			local found = visit(x + math.cos(a) * out, z + math.sin(a) * out)
			if found then
				return found
			end
		end
	end
	return nil
end

-- Returns the reason when a container finds no place.
local function moveLoot(V, L, chests)
	L.lootReport = {}
	local moved, taken = {}, {}
	local before = V.ruleReport(L.village, {})
	for _, inst in L.loot do
		local from = frameOf(inst).Position
		local below = if inst:IsA("Model") then from.Y - heights(V, inst) else V.MARKER_HEIGHT
		local free = {}
		for _, chest in chests do
			if not taken[chest] then
				table.insert(free, chest)
			end
		end
		local function rank(chest)
			return (if chest.tier == 0 then 10000 else 0) + (chest.at - from).Magnitude -- decks before root rooms
		end
		table.sort(free, function(a, b)
			return rank(a) < rank(b)
		end)
		local spot, to = nil, nil
		for _, chest in free do
			moved[inst] = { chest.at.X, chest.at.Z }
			local after = V.ruleReport(L.village, moved)
			V.breathe()
			if
				after.startsTooClose <= before.startsTooClose
				and after.sitesTooClose <= before.sitesTooClose
			then
				spot = chest
				break
			end
			moved[inst] = nil
		end
		if spot then
			taken[spot] = true
			to = spot.at + Vector3.new(0, below, 0)
		else
			to = spiral(from.X, from.Z, 90, 5, function(x, z)
				for _, row in L.lootReport do
					if (row.x - x) ^ 2 + (row.z - z) ^ 2 < 25 then
						return nil
					end
				end
				return if openGround(V, L, x, z, 4) then Vector3.new(x, V.groundY(x, z) + below, z) else nil
			end)
			if to == nil then
				return "no place for the loot " .. inst.Name
			end
			moved[inst] = { to.X, to.Z }
			table.insert(L.markers, { x = to.X, z = to.Z, gap = MARKER_GAP.LootContainer })
		end
		local move = L.moves[inst] or { inst = inst }
		move.shift, move.authored = to - from, spot ~= nil
		L.moves[inst] = move
		table.insert(
			L.lootReport,
			{ name = inst.Name, house = if spot then spot.site else nil, x = to.X, z = to.Z }
		)
	end
	return nil
end

-- ---------------------------------------------------------------------------------------------- paths

-- The trunks of vr_elfvillage: { x, z } of the foot of the stair, or of the trunk.
local function oldHomes(L)
	local out = {}
	local folder = L.village:FindFirstChild(OLD_HOMES)
	for _, model in if folder then folder:GetChildren() else {} do
		local trunk, ramp = nil, nil
		for _, part in model:GetChildren() do
			if part.Name == "Stamm" and part:IsA("BasePart") then
				trunk = part.CFrame.Position
			elseif part.Name == "Rampe" and part:IsA("BasePart") then
				local p = part.CFrame.Position
				ramp = if ramp == nil or p.Y < ramp.Y then p else ramp
			end
		end
		local at = ramp or trunk
		if at then
			table.insert(out, { at.X, at.Z })
		end
	end
	return out
end

-- Shortest ways from the middle over an 8 stud grid. Noise in the costs makes them wind; one search for all targets
-- makes them share their first part like real paths.
local function findPaths(V, L)
	local site = L.site
	local n = math.floor((site.radius - 10) / STEP)
	local nodes, open = {}, {}
	local function node(ix, iz)
		local key = V.cellKey(ix, iz)
		if nodes[key] == nil then
			local x, z = site.x + ix * STEP, site.z + iz * STEP
			local ground = if ix * ix + iz * iz <= n * n then openGround(V, L, x, z, 5) else nil
			nodes[key] = if ground
				then {
					ix = ix,
					iz = iz,
					x = x,
					z = z,
					y = ground[1],
					rough = 1 + 2.4 * math.abs(math.noise(x / 46, z / 46, 7.3)),
					cost = math.huge,
				}
				else false
		end
		return nodes[key] or nil
	end
	local function push(item, cost)
		local i = #open + 1
		while i > 1 and open[i // 2][2] > cost do
			open[i] = open[i // 2]
			i //= 2
		end
		open[i] = { item, cost }
	end
	local function pop()
		local top, last = open[1], table.remove(open)
		local i, count = 1, #open
		while count > 0 do
			local child = 2 * i
			if child > count then
				break
			elseif child < count and open[child + 1][2] < open[child][2] then
				child += 1
			end
			if open[child][2] >= last[2] then
				break
			end
			open[i] = open[child]
			i = child
		end
		if count > 0 then
			open[i] = last
		end
		return top
	end
	L.paths, L.unreached = {}, 0
	local hub = spiral(0, 0, 12, 1, function(ix, iz)
		return node(math.round(ix), math.round(iz))
	end)
	if hub == nil then
		return "no free ground in the middle of the village"
	end
	L.hub = hub
	hub.cost = 0
	push(hub, 0)
	local reached = {}
	while #open > 0 do
		local entry = pop()
		local from = entry[1]
		if entry[2] <= from.cost then
			table.insert(reached, from)
			for dx = -1, 1 do
				for dz = -1, 1 do
					local to = if dx ~= 0 or dz ~= 0 then node(from.ix + dx, from.iz + dz) else nil
					if to and math.abs(to.y - from.y) <= 6 then
						local length = STEP * math.sqrt(dx * dx + dz * dz)
						local cost = from.cost
							+ length * (from.rough + to.rough) / 2
							+ math.abs(to.y - from.y) * 4
						if cost < to.cost - 1e-6 then
							to.cost, to.from = cost, from
							push(to, cost)
						end
					end
				end
			end
		end
		V.breathe()
	end
	local function nearest(x, z, reach, slack)
		local best, score = nil, math.huge
		for _, at in reached do
			local away = math.sqrt((at.x - x) ^ 2 + (at.z - z) ^ 2)
			-- slack: how much a shorter way counts against the distance to the target
			if away <= reach and away + at.cost * slack < score then
				best, score = at, away + at.cost * slack
			end
		end
		return best
	end
	local function lay(goal, last)
		local points = if last then { { last[1], last[2] } } else {}
		local at = goal
		while at do
			table.insert(points, 1, { at.x, at.z })
			at = at.from
		end
		for _ = 1, 2 do
			local smooth = table.clone(points)
			for i = 2, #points - 1 do
				smooth[i] = {
					(points[i - 1][1] + 2 * points[i][1] + points[i + 1][1]) / 4,
					(points[i - 1][2] + 2 * points[i][2] + points[i + 1][2]) / 4,
				}
			end
			points = smooth
		end
		if #points > 1 then
			table.insert(L.paths, points)
		end
	end
	for _, foot in L.feet do
		local goal = nearest(foot[1], foot[2], foot[3], if foot[4] then 0 else 0.05)
		if goal then
			lay(goal, if foot[4] then foot else nil)
		else
			L.unreached += 1
		end
	end
	for _, at in oldHomes(L) do
		local goal = nearest(at[1], at[2], 44, 0.05)
		if goal then
			lay(goal, nil)
		else
			L.unreached += 1
		end
	end
	-- Out into the forest: towards the road (north-east) and two more directions.
	L.exits = 0
	for index = 0, 2 do
		local a = math.rad(-52 + index * 120)
		local goal = nearest(
			site.x + math.cos(a) * site.radius * 0.93,
			site.z + math.sin(a) * site.radius * 0.93,
			150,
			0
		)
		if goal then
			lay(goal, nil)
			L.exits += 1
		end
	end
	-- Samples every 2 studs, each place once.
	L.path, L.samples = newIndex(V), {}
	for _, points in L.paths do
		for i = 1, #points - 1 do
			local a, b = points[i], points[i + 1]
			local dx, dz = b[1] - a[1], b[2] - a[2]
			local length = math.sqrt(dx * dx + dz * dz)
			for t = 0, length, 2 do
				local x, z = a[1] + dx * t / length, a[2] + dz * t / length
				if L.path.near(x, z, 1.5 - PATH_HALF) == nil then
					L.path.add(x, z, PATH_HALF)
					table.insert(L.samples, { x = x, z = z, dx = dx / length, dz = dz / length })
				end
			end
		end
		V.breathe()
	end
	return nil
end

-- ---------------------------------------------------------------------------------------------- terrain

-- Runs { ix0, ix1, iz, low, high (voxels), from, to } and the box of all changed columns.
local function planPaint(V, L)
	local site = L.site
	local reach = site.radius
	L.runs, L.painted, L.pathColumns = {}, 0, 0
	L.box = nil
	for iz = math.floor((site.z - reach) / CELL), math.floor((site.z + reach) / CELL) do
		local run = nil
		for ix = math.floor((site.x - reach) / CELL), math.floor((site.x + reach) / CELL) do
			local x, z = (ix + 0.5) * CELL, (iz + 0.5) * CELL
			local away = math.sqrt((x - site.x) ^ 2 + (z - site.z) ^ 2)
			local want, ground = nil, if away <= reach then groundAt(V, L, x, z) else nil
			if ground and SOFT[ground[2]] then
				local grain = math.noise(x / 9, z / 9, 3.7)
				if L.path.near(x, z, 0.4 * grain) then
					want = MAT.Ground
					L.pathColumns += 1
				elseif L.roads.near(x, z, 2) == nil and away < reach * (0.93 + 0.12 * grain) then
					local wide = math.noise(x / 38, z / 38, 1.9)
					if wide > 0.46 and grain > -0.1 then
						want = MAT.Mud
					elseif wide < -0.44 and grain > 0 then
						want = MAT.Ground
					elseif wide + 0.7 * grain > 0.12 then
						want = MAT.Grass
					else
						want = MAT.LeafyGrass
					end
				end
			end
			if want and want ~= ground[2] then
				local low, high = math.floor((ground[1] - 6) / CELL), math.ceil((ground[1] + 3) / CELL)
				if
					run == nil
					or run[2] ~= ix - 1
					or run[4] ~= low
					or run[5] ~= high
					or run[6] ~= ground[2]
					or run[7] ~= want
				then
					run = { ix, ix, iz, low, high, ground[2], want }
					table.insert(L.runs, run)
				end
				run[2] = ix
				L.painted += 1
				local box = L.box or { ix, ix, low, high, iz, iz }
				L.box = {
					math.min(box[1], ix),
					math.max(box[2], ix),
					math.min(box[3], low),
					math.max(box[4], high),
					math.min(box[5], iz),
					math.max(box[6], iz),
				}
			end
			V.breathe()
		end
	end
end

local function hashVoxels(V, corner, size)
	local low = corner * CELL
	local materials, amounts = workspace.Terrain:ReadVoxels(Region3.new(low, low + size * CELL), CELL)
	local hash = 7
	for ix = 1, size.X do
		for iy = 1, size.Y do
			local row, share = materials[ix][iy], amounts[ix][iy]
			for iz = 1, size.Z do
				hash = (hash * 31 + row[iz].Value * 257 + math.floor(share[iz] * 255 + 0.5)) % 2147483647
			end
		end
		V.breathe()
	end
	return string.format("%d", hash) -- as text: exact in every attribute store
end

local function recordTerrain(V, L, folder)
	local box = L.box
	if box == nil then
		return
	end
	for ix = box[1], box[2], 64 do
		for iz = box[5], box[6], 64 do
			local corner = Vector3.new(ix, box[3], iz)
			local size =
				Vector3.new(math.min(64, box[2] - ix + 1), box[4] - box[3], math.min(64, box[6] - iz + 1))
			local last = corner + size - Vector3.one -- the region includes its last cell
			local saved = workspace.Terrain:CopyRegion(
				Region3int16.new(
					Vector3int16.new(corner.X, corner.Y, corner.Z),
					Vector3int16.new(last.X, last.Y, last.Z)
				)
			)
			local got = saved.SizeInCells
			if got.X ~= size.X or got.Y ~= size.Y or got.Z ~= size.Z then
				error("a copied piece of terrain has the wrong size", 0)
			end
			saved.Name = "Stueck"
			saved:SetAttribute("Corner", corner)
			saved:SetAttribute("Size", size)
			saved:SetAttribute("Hash", hashVoxels(V, corner, size))
			saved.Parent = folder
			V.breathe()
		end
	end
end

local function paint(V, L)
	for _, run in L.runs do
		workspace.Terrain:ReplaceMaterial(
			Region3.new(
				Vector3.new(run[1], run[4], run[3]) * CELL,
				Vector3.new(run[2] + 1, run[5], run[3] + 1) * CELL
			),
			CELL,
			run[6],
			run[7]
		)
		V.breathe()
	end
end

-- ---------------------------------------------------------------------------------------------- vegetation

-- One instance of every wanted model of the place: L.found[id] = { parts = { { part, size, offset, rotation } }, r, height }.
local function readTemplates(V, L)
	local wanted = {}
	for _, row in TREES do
		wanted[row[1]] = row[1]
	end
	for id in PLANTS do
		wanted[id] = id
		if string.sub(id, 1, 4) ~= "env-" then
			wanted["env-veg-" .. id] = id
		end
	end
	wanted.fernA, wanted.fernB = "fern-a", "fern-b"
	L.found = {}
	local function take(inst, id)
		local parts, trunk = {}, nil
		V.eachPart(inst, function(part)
			if part.Name == "TrunkCollider" then
				trunk = part
			elseif part:IsA("MeshPart") then
				table.insert(parts, part)
			end
		end)
		if #parts == 0 or #parts > 6 then
			return
		end
		local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
		local low, high = math.huge, -math.huge
		for _, part in parts do
			local p, hx, hz, hy = part.CFrame.Position, 0, 0, verticalHalf(part)
			hx, hz = V.horizontalHalf(part)
			x0, x1 = math.min(x0, p.X - hx), math.max(x1, p.X + hx)
			z0, z1 = math.min(z0, p.Z - hz), math.max(z1, p.Z + hz)
			low, high = math.min(low, p.Y - hy), math.max(high, p.Y + hy)
		end
		if high - low < 0.02 then
			return
		end
		local foot = Vector3.new((x0 + x1) / 2, low, (z0 + z1) / 2)
		local trunkRadius = nil
		if trunk then
			foot = Vector3.new(trunk.CFrame.Position.X, low, trunk.CFrame.Position.Z)
			trunkRadius = math.min(trunk.Size.X, trunk.Size.Y, trunk.Size.Z) / 2
		end
		local out = {
			parts = {},
			height = high - low,
			r = math.max(x1 - foot.X, foot.X - x0, z1 - foot.Z, foot.Z - z0),
			trunk = trunkRadius,
		}
		for _, part in parts do
			table.insert(out.parts, {
				part = part,
				size = part.Size,
				offset = part.CFrame.Position - foot,
				rotation = part.CFrame - part.CFrame.Position,
			})
		end
		L.found[id] = out
	end
	local roots = {}
	for _, name in { "VierReiche_Natur", "Ambiente_VierReiche", V.ROOT } do
		table.insert(roots, workspace:FindFirstChild(name))
	end
	local baked = game:GetService("ReplicatedStorage"):FindFirstChild("EldoriaForestScatter")
	if baked then
		table.insert(roots, baked)
	end
	for _, root in roots do
		for _, inst in root:GetDescendants() do
			local id = wanted[inst.Name] or wanted[V.kitOf(inst) or ""]
			if id and L.found[id] == nil and (inst:IsA("Model") or inst:IsA("BasePart")) then
				take(inst, id)
			end
			V.breathe()
		end
	end
	L.missing = {}
	for id in wanted do
		if wanted[id] == id and L.found[id] == nil then
			table.insert(L.missing, id)
		end
	end
	table.sort(L.missing)
end

local function lodOf(L, x, z)
	local away = math.sqrt((x - L.site.x) ^ 2 + (z - L.site.z) ^ 2)
	return if away <= LOD_NEAR then 1 elseif away <= LOD_FAR then 2 else 3
end

-- Lowest and highest ground around a point, or nil.
local function footprint(V, x, z, r)
	local y = V.groundY(x, z)
	if y == nil then
		return nil
	end
	local low, high = y, y
	for index = 0, 3 do
		local a = index * math.pi / 2 + 0.4
		local other = V.groundY(x + math.cos(a) * r, z + math.sin(a) * r)
		if other == nil then
			return nil
		end
		low, high = math.min(low, other), math.max(high, other)
	end
	return low, high
end

local function planLights(V, L)
	L.lamps, L.fires = {}, {}
	L.keep = newIndex(V) -- lanterns and fires, nothing grows there
	table.sort(L.samples, function(a, b) -- lanterns begin in the middle
		local p = (a.x - L.site.x) ^ 2 + (a.z - L.site.z) ^ 2
		local q = (b.x - L.site.x) ^ 2 + (b.z - L.site.z) ^ 2
		if p ~= q then
			return p < q
		end
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	local lit = newIndex(V)
	for _, at in L.samples do
		if #L.lamps < MAX_LAMPS and lit.near(at.x, at.z, LAMP_GAP) == nil then
			for _, hand in if #L.lamps % 2 == 0 then { 1, -1 } else { -1, 1 } do
				local ox, oz = -at.dz * hand, at.dx * hand
				local x, z = at.x + ox * (PATH_HALF + 1.8), at.z + oz * (PATH_HALF + 1.8)
				local ground = openGround(V, L, x, z, 2.5)
				local blocked = false
				for _, marker in L.markers do
					blocked = blocked or (marker.x - x) ^ 2 + (marker.z - z) ^ 2 < 36
				end
				if
					ground
					and not blocked
					and L.path.near(x, z, 1) == nil
					and L.trunks.near(x, z, 5) == nil
				then
					local y = V.groundY(x, z)
					if y then
						table.insert(L.lamps, { x = x, y = y, z = z, ox = ox, oz = oz })
						lit.add(at.x, at.z, 0)
						L.keep.add(x, z, 3)
						break
					end
				end
			end
		end
		V.breathe()
	end
	local function fireAt(x, z)
		if
			#L.fires >= FIRES
			or not inReach(L, x, z, -20)
			or L.path.near(x, z, 6)
			or L.trunks.near(x, z, 12)
			or not openGround(V, L, x, z, 8)
			or L.keep.near(x, z, 6)
		then
			return nil
		end
		for _, marker in L.markers do
			if (marker.x - x) ^ 2 + (marker.z - z) ^ 2 < 7 ^ 2 then
				return nil
			end
		end
		for _, disc in L.discs do -- not below a deck or a bridge
			if (disc.x - x) ^ 2 + (disc.z - z) ^ 2 < (disc.r + 6) ^ 2 then
				return nil
			end
		end
		if thingNear(V, L, x, z, 10, -math.huge, math.huge) then
			return nil
		end
		for _, fire in L.fires do
			if (fire.x - x) ^ 2 + (fire.z - z) ^ 2 < 90 ^ 2 then
				return nil
			end
		end
		local low, high = footprint(V, x, z, 6)
		if low == nil or high - low > 1.5 then
			return nil
		end
		table.insert(L.fires, { x = x, y = V.groundY(x, z), z = z })
		L.keep.add(x, z, 13)
		return true
	end
	for _, camp in V.pointsOf("EnemyCamp") do
		if inReach(L, camp.x, camp.z, 0) then
			spiral(camp.x, camp.z, 22, 5, fireAt)
		end
	end
	for index, at in L.samples do
		if #L.fires >= 2 then
			break
		elseif index % 12 == 0 and (at.x - L.site.x) ^ 2 + (at.z - L.site.z) ^ 2 > 50 ^ 2 then
			if not fireAt(at.x - at.dz * 18, at.z + at.dx * 18) then
				fireAt(at.x + at.dz * 18, at.z - at.dx * 18)
			end
		end
	end
end

local function clearFires(V, L)
	for _, plant in L.plants do
		for _, fire in L.fires do
			if (fire.x - plant.x) ^ 2 + (fire.z - plant.z) ^ 2 < 81 then
				addStash(L, plant.inst, "plantsInTheWay")
				break
			end
		end
		V.breathe()
	end
end

local function leafColour(x, z, roll)
	local area, edge = math.noise(x / 210, z / 210, 5.1), math.noise(x / 170, z / 170, 9.4)
	local palette = if area > 0.24
		then (if edge > 0.22 then LEAVES.autumn else LEAVES.gold)
		elseif area < -0.3 then LEAVES.silver
		else LEAVES.green
	return palette[math.floor(roll * #palette) + 1] or palette[1]
end

local function planTrees(V, L, opts, budget)
	L.trees, L.triangles, L.fullTriangles = {}, 0, 0
	local kinds = {}
	for _, row in TREES do
		if L.found[row[1]] then
			table.insert(kinds, row)
		end
	end
	if #kinds == 0 then
		return "none of the forest trees stands in this place, nothing to clone"
	end
	local site, rng = L.site, newRng(L.site.seed)
	local spots, gap = {}, 26
	for iz = -math.ceil(site.radius / gap / 0.866), math.ceil(site.radius / gap / 0.866) do
		for ix = -math.ceil(site.radius / gap) - 1, math.ceil(site.radius / gap) + 1 do
			local x = site.x + (ix + iz % 2 / 2) * gap + rng.range(-6, 6)
			local z = site.z + iz * gap * 0.866 + rng.range(-6, 6)
			local spot = {
				x = x,
				z = z,
				kind = rng.pick(kinds),
				height = rng.range(80, 130),
				yaw = rng.range(0, 360),
				roll = rng.float(),
				order = rng.float(),
			}
			local away = math.sqrt((x - site.x) ^ 2 + (z - site.z) ^ 2)
			if away <= site.radius and (away >= RING or spot.order < 0.6) then
				-- The closed ring first, then the village, then outwards; a budget that runs out thins the edge evenly.
				spot.order += if away < RING then 1 elseif away <= LOD_FAR then 0 else 2
				table.insert(spots, spot)
			end
		end
	end
	table.sort(spots, function(a, b)
		return a.order < b.order
	end)
	for _, spot in spots do
		if #L.trees >= opts.trees then
			break
		end
		V.breathe()
		local x, z, model = spot.x, spot.z, L.found[spot.kind]
		local tall = spot.height / model.height
		local wide = math.max(math.min(tall, MAX_CROWN / model.r), tall * 0.55)
		local crown = model.r * wide
		local trunk = math.clamp((model.trunk or model.height * 0.02) * wide, 1, 4)
		local lod = lodOf(L, x, z)
		local ground = groundAt(V, L, x, z)
		local free = ground
			and not PAVED[ground[2]]
			and L.triangles + TREE_LODS[lod] <= budget
			and L.path.near(x, z, trunk + 2.5) == nil
			and L.roads.near(x, z, trunk + 4) == nil
			and L.keep.near(x, z, trunk + 1) == nil
			and L.trunks.near(x, z, 15) == nil
			and thingNear(V, L, x, z, trunk + 5, -math.huge, math.huge) == nil
			and thingNear(V, L, x, z, crown * 0.6, ground[1] + 20, math.huge) == nil
		if free then
			for _, marker in L.markers do
				free = free and (marker.x - x) ^ 2 + (marker.z - z) ^ 2 >= (marker.gap + trunk) ^ 2
			end
			for _, disc in L.discs do
				free = free and (disc.x - x) ^ 2 + (disc.z - z) ^ 2 >= (disc.r + crown * 0.6) ^ 2
			end
		end
		if free then
			local low, high = footprint(V, x, z, trunk * 1.6)
			if low and high - low <= 5 then
				table.insert(L.trees, {
					id = spot.kind,
					x = x,
					y = low - 0.012 * spot.height,
					z = z,
					yaw = spot.yaw,
					wide = wide,
					tall = tall,
					trunk = trunk,
					height = spot.height,
					colour = leafColour(x, z, spot.roll),
					shadow = lod < 3,
				})
				L.trunks.add(x, z, 0)
				L.triangles += TREE_LODS[lod]
				L.fullTriangles += TREE_LODS[1]
			end
		end
	end
	return nil
end

local function planPlants(V, L, opts, budget)
	L.plantItems, L.plantKinds = {}, {}
	local rng = newRng(L.site.seed + 77)
	local atPath, atTrunk = {}, {}
	for _, id in PLANT_ORDER do
		if L.found[id] then
			table.insert(atPath, { id, PLANTS[id][2] })
			table.insert(atTrunk, { id, PLANTS[id][3] })
		end
	end
	if #atPath == 0 then
		return
	end
	local taken, used = newIndex(V), 0
	local function put(id, x, z)
		local spec, model = PLANTS[id], L.found[id]
		local scale = rng.range(spec[4], spec[5])
		local yaw = rng.range(0, 360)
		local r, height = model.r * scale, model.height * scale
		local flat = spec[6] == "flat"
		local cost = spec[1][lodOf(L, x, z)]
		if
			#L.plantItems >= opts.plants
			or used + cost > budget
			or not inReach(L, x, z, 0)
			or L.path.near(x, z, if flat then r * 0.3 else r * 0.6)
			or L.roads.near(x, z, r * 0.6)
			or L.keep.near(x, z, 0)
			or taken.near(x, z, if flat then r * 0.2 else r * 0.45)
		then
			return
		end
		local ground = groundAt(V, L, x, z)
		if
			not ground
			or not SOFT[ground[2]]
			or thingNear(V, L, x, z, math.min(r, 5) + 0.5, ground[1] - 1, ground[1] + math.max(height, 3))
		then
			return
		end
		for _, marker in L.markers do
			if (marker.x - x) ^ 2 + (marker.z - z) ^ 2 < (4 + r) ^ 2 then
				return
			end
		end
		for _, disc in L.discs do
			if disc.ground and (disc.x - x) ^ 2 + (disc.z - z) ^ 2 < (disc.ground + r * 0.5) ^ 2 then
				return
			end
		end
		local low, high = footprint(V, x, z, r * 0.7)
		local slack = if flat then 0.7 elseif spec[6] == "log" then 1.1 else math.min(0.35 * height, 1.5)
		if low == nil or high - low > slack then
			return
		end
		-- Flat patches lie in the middle of a gentle slope, everything else goes down to the lowest edge.
		local y = if flat then (low + high) / 2 - 0.15 * height else low - 0.06 * height
		table.insert(
			L.plantItems,
			{ id = id, x = x, y = y, z = z, yaw = yaw, scale = scale, solid = spec[7] }
		)
		L.plantKinds[id] = (L.plantKinds[id] or 0) + 1
		taken.add(x, z, if flat then r * 0.2 else r * 0.45)
		used += cost
		L.triangles += cost
		L.fullTriangles += spec[1][1]
	end
	-- Path edges, from the middle outwards. Not more than half of everything.
	for index, at in L.samples do
		if index % 2 == 0 and #L.plantItems < opts.plants / 2 and used < budget / 2 then
			for hand = -1, 1, 2 do
				local out = PATH_HALF + rng.range(1.5, 9)
				local x, z = at.x - at.dz * out * hand, at.z + at.dx * out * hand
				put(rng.pick(atPath), x, z)
			end
		end
		V.breathe()
	end
	-- Around the trunks, one round after the other, so that a budget that runs out leaves no bare trees in between.
	local trunks = table.clone(L.trees)
	table.sort(trunks, function(a, b)
		local p = (a.x - L.site.x) ^ 2 + (a.z - L.site.z) ^ 2
		local q = (b.x - L.site.x) ^ 2 + (b.z - L.site.z) ^ 2
		return if p ~= q then p < q else a.x < b.x
	end)
	for round = 1, 8 do
		for _, tree in trunks do
			local a, out = rng.range(0, 2 * math.pi), tree.trunk + rng.range(1, if round == 1 then 3 else 12)
			local id = rng.pick(atTrunk)
			if round == 1 then
				local first = if rng.float() < 0.5 then "root-patch" else "silver-roots"
				id = if L.found[first] then first else id
			end
			put(id, tree.x + math.cos(a) * out, tree.z + math.sin(a) * out)
			V.breathe()
		end
	end
end

-- The template at a point, upright, scaled wide x tall. Returns the clones.
local function grow(model, x, y, z, yaw, wide, tall, parent)
	local stand = CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(yaw), 0)
	local out = {}
	for _, entry in model.parts do
		local clone = entry.part:Clone()
		for _, child in clone:GetChildren() do
			if not child:IsA("SurfaceAppearance") and not child:IsA("Decal") then -- Texture is a Decal
				child:Destroy()
			end
		end
		for _, tag in clone:GetTags() do
			clone:RemoveTag(tag)
		end
		for key in clone:GetAttributes() do
			clone:SetAttribute(key, nil)
		end
		local turn = entry.rotation
		local function by(axis)
			local up = math.abs(axis.Y)
			return if up > 0.99 then tall elseif up < 0.15 then wide else math.sqrt(wide * tall)
		end
		clone.Size = entry.size * Vector3.new(by(turn.RightVector), by(turn.UpVector), by(turn.LookVector))
		clone.CFrame = stand * CFrame.new(entry.offset * Vector3.new(wide, tall, wide)) * turn
		clone.Anchored = true
		clone.CanCollide, clone.CanTouch, clone.CanQuery = false, false, false
		clone.Transparency = 0
		clone.Parent = parent
		table.insert(out, clone)
	end
	return out
end

-- ---------------------------------------------------------------------------------------------- effects

local SPARKLE, SMOKE =
	"rbxasset://textures/particles/sparkles_main.dds", "rbxasset://textures/particles/smoke_main.dds"

local function newPart(name, size, frame, parent)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = false, false, false, false
	part.Size = size
	part.CFrame = frame
	part.Parent = parent
	return part
end

local function numbers(list)
	local out = {}
	for index, point in list do
		out[index] = NumberSequenceKeypoint.new(point[1], point[2])
	end
	return NumberSequence.new(out)
end

local function particles(kind, at, size, parent)
	local box = newPart(kind, size, CFrame.new(at), parent)
	box.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = kind
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	if kind == "Laub" then
		emitter.Texture = SMOKE -- small flat specks, as in vr_ambience
		emitter.Color = ColorSequence.new(rgb(214, 178, 84))
		emitter.LightEmission, emitter.LightInfluence = 0.1, 0.9
		emitter.Rate = 3
		emitter.Lifetime = NumberRange.new(12, 16)
		emitter.Speed = NumberRange.new(2.5, 4)
		emitter.SpreadAngle = Vector2.new(25, 25)
		emitter.EmissionDirection = Enum.NormalId.Bottom
		emitter.Size = numbers({ { 0, 0.5 }, { 1, 0.5 } })
		emitter.Squash = NumberSequence.new(-1.2)
		emitter.Transparency = numbers({ { 0, 1 }, { 0.08, 0 }, { 0.9, 0 }, { 1, 1 } })
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-90, 90)
	else
		emitter.Texture = SPARKLE
		emitter.Color = ColorSequence.new(rgb(236, 240, 140))
		emitter.LightEmission, emitter.LightInfluence = 1, 0
		emitter.Rate = 3
		emitter.Lifetime = NumberRange.new(5, 8)
		emitter.Speed = NumberRange.new(0.4, 1.2)
		emitter.SpreadAngle = Vector2.new(180, 180)
		emitter.Size = numbers({ { 0, 0 }, { 0.2, 0.3 }, { 0.5, 0.12 }, { 0.75, 0.32 }, { 1, 0 } })
		emitter.Transparency = numbers({ { 0, 1 }, { 0.2, 0.1 }, { 0.5, 0.7 }, { 0.75, 0.1 }, { 1, 1 } })
	end
	emitter.Parent = box
end

local function planEffects(V, L)
	L.effects = {}
	local function add(kind, x, z, above, size)
		local ground = groundAt(V, L, x, z)
		if ground then
			table.insert(L.effects, { kind = kind, at = Vector3.new(x, ground[1] + above, z), size = size })
		end
	end
	add("Laub", L.hub.x, L.hub.z, 42, Vector3.new(130, 2, 130))
	for index = 0, 6 do
		local a = index * 2 * math.pi / 7
		local dx, dz = math.cos(a), math.sin(a)
		add("Laub", L.hub.x + dx * 160, L.hub.z + dz * 160, 42, Vector3.new(130, 2, 130))
		add("Gluehwuermchen", L.hub.x + dx * 95, L.hub.z + dz * 95, 5, Vector3.new(80, 7, 80))
	end
end

local function buildFire(C, L, fire, folder)
	local model = Instance.new("Model")
	model.Name = "Lagerfeuer"
	model.Parent = folder
	local base = CFrame.new(fire.x, fire.y, fire.z)
	for index = 0, 3 do
		local log = newPart(
			"Scheit",
			Vector3.new(4.2, 0.6, 0.6),
			base
				* CFrame.new(0, 0.7, 0)
				* CFrame.Angles(0, index * math.pi / 4, 0)
				* CFrame.Angles(0, 0, math.rad(16)),
			model
		)
		log.Shape = Enum.PartType.Cylinder
		log.Material = MAT.Wood
		log.Color = rgb(74, 52, 36)
	end
	local rock, seat = L.found["env-greenvale-rock-a"], L.found["env-greenvale-log"]
	for index = 0, 7 do
		local x, z = C.polar(index * 45, 2.9)
		if rock then
			local by = 0.85 / math.max(rock.r, 0.1)
			grow(rock, fire.x + x, fire.y - 0.2, fire.z + z, index * 77, by, by, model)
		else
			local stone = newPart("Stein", Vector3.new(1.3, 1, 1.1), base * CFrame.new(x, 0.3, z), model)
			stone.Material = MAT.Slate
			stone.Color = rgb(112, 112, 106)
		end
	end
	for index = 0, if seat then 1 else -1 do
		local x, z = C.polar(40 + index * 130, 7.5)
		local by = 4 / seat.r
		for _, part in grow(seat, fire.x + x, fire.y - 0.2, fire.z + z, 50 - index * 130, by, by, model) do
			part.CanCollide = true
		end
	end
	local heart = newPart("Feuer", Vector3.new(1.6, 1, 1.6), base * CFrame.new(0, 1, 0), model)
	heart.Transparency = 1
	local flame = Instance.new("Fire")
	flame.Size, flame.Heat = 5, 7
	flame.Color, flame.SecondaryColor = rgb(255, 156, 62), rgb(190, 72, 30)
	flame.Parent = heart
	local smoke = Instance.new("Smoke")
	smoke.Size, smoke.Opacity, smoke.RiseVelocity = 1.5, 0.1, 5
	smoke.Color = rgb(150, 146, 140)
	smoke.Parent = heart
	local light = Instance.new("PointLight")
	light.Range, light.Brightness, light.Shadows = 28, 1.6, false
	light.Color = rgb(255, 168, 88)
	light.Parent = heart
end

-- ---------------------------------------------------------------------------------------------- plan

local function newFolder(name, parent)
	local out = Instance.new("Folder")
	out.Name = name
	out.Parent = parent
	return out
end

-- Lanterns of the elf kit; the head hangs 3.1 studs from the post over the path (as in vr_elfcity).
local function putLamps(C, L, root)
	local sink = C.newSink(root)
	for index, lamp in L.lamps do
		sink.group("Laterne_" .. index)
		local post, out = Vector3.new(lamp.x, lamp.y - 0.1, lamp.z), Vector3.new(lamp.ox, 0, lamp.oz)
		sink.put("lantern-post", CFrame.lookAt(post, post + out))
		sink.light(post - out * 3.1 + Vector3.new(0, 6.1, 0), LAMP_RANGE, 1.2)
	end
	return sink
end

local function recordOf(name)
	local store = ServerStorage:FindFirstChild(NAME)
	return if store then store:FindFirstChild(name) else nil
end

local function outOf(name)
	local root = workspace:FindFirstChild(NAME)
	return if root then root:FindFirstChild(name) else nil
end

local function prepare(V, C, name, opts)
	local root = workspace:FindFirstChild(V.ROOT)
	local village = if root then root:FindFirstChild(name) else nil
	if village == nil then
		return nil, fail("workspace." .. V.ROOT .. "." .. name .. " is missing")
	elseif recordOf(name) or outOf(name) then
		return nil, fail(name .. ' is built or half built: clear("' .. name .. '") first')
	end
	local L: any = {
		name = name,
		village = village,
		site = PLACES[name],
		heights = {},
		stash = {},
		stashed = {},
		counts = {},
	}
	L.roads = newIndex(V)
	for _, text in L.site.roads do
		local width, list = string.match(text, "^(%d+):(.*)$")
		local points = {}
		for _, number in string.split(list, ",") do
			table.insert(points, tonumber(number))
		end
		V.alongLine(points, 6, function(x, z)
			L.roads.add(x, z, tonumber(width) / 2)
		end)
	end
	readHouses(V, L, opts)
	local report: any = { ok = true, village = name, models = L.models, housesRemoved = #L.old }
	local function refuse(message)
		report.ok, report.error = false, message
		return nil, report
	end
	readSurroundings(V, L)
	readThings(V, L)
	readMarkers(V, L)
	findHomes(V, C, L, opts)
	local older = #oldHomes(L)
	report.homeTrees, report.homes, report.olderHomeTrees = 0, L.homes, older
	for _, plan in L.plans do
		report.homeTrees += #plan.trees
	end
	if #L.old > 0 and #L.plans == 0 then
		if older == 0 then
			return refuse("no group of giant trees fits (space or homeTriangles), so the houses stay")
		end
		report.note = "houses go without a new group: none fits, the older giant trees stay"
	end
	local dry = construct(C, L.plans, nil)
	local problem = moveLoot(V, L, dry.chests) or findPaths(V, L)
	if problem then
		return refuse(problem)
	end
	clearNature(V, L)
	planPaint(V, L)
	readTemplates(V, L)
	planLights(V, L)
	clearFires(V, L)
	local lamps = putLamps(C, L, nil)
	local fixed = L.homeTriangles + lamps.triangles
	if fixed >= opts.triangles then
		return refuse("homes and lanterns alone need " .. fixed .. " triangles, more than the budget")
	end
	problem = planTrees(V, L, opts, (opts.triangles - fixed) * TREE_SHARE)
	if problem then
		return refuse(problem)
	end
	planPlants(V, L, opts, opts.triangles - fixed - L.triangles)
	planEffects(V, L)
	report.stash, report.stashed = L.counts, #L.stash
	report.loot, report.guardsGrounded = L.lootReport, L.grounded
	report.paths, report.exits, report.unreached = #L.paths, L.exits, L.unreached
	report.paintedColumns, report.pathColumns, report.paintCalls = L.painted, L.pathColumns, #L.runs
	report.trees, report.plants, report.plantKinds = #L.trees, #L.plantItems, L.plantKinds
	report.lamps, report.campfires, report.emitters = #L.lamps, #L.fires, #L.effects
	report.lights = #L.lamps + #L.fires + dry.lights
	report.homeTriangles = L.homeTriangles
	report.triangles, report.triangleBudget = fixed + L.triangles, opts.triangles
	report.fullTriangles = fixed + L.fullTriangles
	report.missingModels, report.wideParts = L.missing, L.wide
	local perTree = 1
	for _, tree in L.trees do
		perTree = math.max(perTree, #L.found[tree.id].parts)
	end
	report.newInstances = dry.parts
		+ 2 * dry.meshes
		+ dry.lights
		+ lamps.parts
		+ 2 * lamps.meshes
		+ 2 * #L.lamps
		+ (2 * perTree + 1) * #L.trees
		+ 2 * #L.plantItems
		+ 2 * #L.effects
		+ 40 * #L.fires
	report.estimatedMB = (report.newInstances + 2 * #L.stash) * BYTES / 1000000
	return L, report
end

-- ---------------------------------------------------------------------------------------------- record and restore

local function newRef(name, value, parent)
	local out = Instance.new("ObjectValue")
	out.Name = name
	out.Value = value
	out.Parent = parent
	return out
end

-- Everything clear() needs, before the first change. State = "copying" until it is complete.
local function writeRecord(V, L)
	local store = ServerStorage:FindFirstChild(NAME) or newFolder(NAME, ServerStorage)
	local record = Instance.new("Folder")
	record.Name = L.name
	record:SetAttribute("State", "copying")
	record.Parent = store
	recordTerrain(V, L, newFolder("Gelaende", record))
	-- Each stored thing goes below its own entry: Value = its parent.
	local stash = newFolder("Lager", record)
	L.boxes = {}
	for index, inst in L.stash do
		local box = newRef("Heim", inst.Parent, nil)
		newRef("Ding", inst, box)
		box.Parent = stash
		L.boxes[index] = box
		V.breathe()
	end
	local moves = newFolder("Marker", record)
	for inst, move in L.moves do
		local entry = newRef("Ziel", inst, nil)
		newRef("Eltern", inst.Parent, entry)
		entry:SetAttribute("Name", inst.Name)
		entry:SetAttribute("Guard", move.guard ~= nil)
		if move.authored and inst:GetAttribute("Authored") ~= true then
			entry:SetAttribute("Boden", true)
			entry:SetAttribute("BodenAlt", inst:GetAttribute("Authored"))
		end
		if inst:IsA("Model") then
			entry:SetAttribute("Pivot", inst:GetPivot())
		end
		V.eachPart(inst, function(part)
			newRef("Teil", part, entry):SetAttribute("Frame", part.CFrame)
		end)
		entry.Parent = moves
	end
	record:SetAttribute("State", "ready")
	return record
end

local function dropEmpty(inst)
	if inst and #inst:GetChildren() == 0 then
		inst:Destroy()
	end
end

local function restore(V, name)
	local record, out = recordOf(name), outOf(name)
	if record == nil then
		if out then
			return fail(
				name .. " has new things in workspace." .. NAME .. " but no record: nothing was changed"
			)
		end
		return { ok = true, verified = true, removed = 0, returned = 0, markers = 0, terrainPieces = 0 }
	elseif out and holdsMarker(V, out) then
		return fail("a marker was put into workspace." .. NAME .. "." .. name .. ": move it out first")
	end
	local result: any =
		{ ok = true, verified = false, removed = 0, returned = 0, markers = 0, terrainPieces = 0 }
	local problems = {}
	local changed = record:GetAttribute("State") ~= "copying"
	if out then
		result.removed = #out:GetDescendants()
		out:Destroy()
		dropEmpty(workspace:FindFirstChild(NAME))
	end
	for _, box in if changed then record.Lager:GetChildren() else {} do
		local ref = box:FindFirstChild("Ding")
		local inst, home = ref and ref.Value, box.Value
		if inst == nil or home == nil or not home:IsDescendantOf(game) then
			table.insert(problems, "a stored thing or its old parent is gone")
		else
			if inst.Parent ~= home then
				inst.Parent = home
				result.returned += 1
			end
			if inst.Parent ~= home then
				table.insert(problems, inst.Name .. " did not go back")
			end
		end
		V.breathe()
	end
	for _, entry in if changed then record.Marker:GetChildren() else {} do
		local inst, parent = entry.Value, entry.Eltern.Value
		if inst == nil or parent == nil or not parent:IsDescendantOf(game) then
			table.insert(
				problems,
				"the marker " .. tostring(entry:GetAttribute("Name")) .. " or its parent is gone"
			)
		else
			inst.Parent = parent
			if entry:GetAttribute("Guard") then
				inst:SetAttribute("GuardSite", nil) -- it had none of its own
			end
			if entry:GetAttribute("Boden") then
				inst:SetAttribute("Authored", entry:GetAttribute("BodenAlt"))
			end
			if entry:GetAttribute("Pivot") then
				inst:PivotTo(entry:GetAttribute("Pivot"))
			end
			for _, ref in entry:GetChildren() do
				if ref.Name == "Teil" and ref.Value then
					ref.Value.CFrame = ref:GetAttribute("Frame")
				elseif ref.Name == "Teil" then
					table.insert(problems, "a part of the marker " .. inst.Name .. " is gone")
				end
			end
			result.markers += 1
		end
	end
	for _, saved in if changed then record.Gelaende:GetChildren() else {} do
		local corner, size = saved:GetAttribute("Corner"), saved:GetAttribute("Size")
		workspace.Terrain:PasteRegion(saved, Vector3int16.new(corner.X, corner.Y, corner.Z), true)
		result.terrainPieces += 1
		if hashVoxels(V, corner, size) ~= saved:GetAttribute("Hash") then
			table.insert(problems, "the terrain differs from the copy")
		end
		V.breathe()
	end
	if #problems > 0 then -- the record stays, nothing of it is lost
		result.ok = false
		result.error = string.format("%s: %d problems, first: %s", name, #problems, problems[1])
		return result
	end
	local store = record.Parent
	record:Destroy()
	dropEmpty(store)
	result.verified = true
	return result
end

-- ---------------------------------------------------------------------------------------------- build

-- MB of the map as in vr_villages, plus the stashes of vr_elfvillage and of this tool and what this tool built.
local function measure(villages, V)
	local out = villages.size()
	if not out.ok then
		return out
	end
	for _, inst in
		{
			ServerStorage:FindFirstChild("VR_ElfVillage") or false,
			ServerStorage:FindFirstChild(NAME) or false,
			workspace:FindFirstChild(NAME) or false,
		}
	do
		if inst then
			local ok, size = V.megabytes(inst)
			if not ok then
				return fail("size of " .. inst:GetFullName() .. " could not be measured: " .. tostring(size))
			end
			out.total += size
		end
	end
	return out
end

local function markerSet(V)
	local set, counts = {}, {}
	for _, tag in V.MARKER_TAGS do
		counts[tag] = 0
		for _, point in V.pointsOf(tag) do
			set[point.inst] = (set[point.inst] or "") .. tag .. " "
			counts[tag] += 1
		end
	end
	return set, counts
end

local function construction(V, C, L, out)
	construct(C, L.plans, newFolder("Baumhaeuser", out))
	putLamps(C, L, newFolder("Laternen", out))
	local fires, effects = newFolder("Feuer", out), newFolder("Stimmung", out)
	for _, fire in L.fires do
		buildFire(C, L, fire, fires)
	end
	for _, effect in L.effects do
		particles(effect.kind, effect.at, effect.size, effects)
	end
	local forest, floor = newFolder("Wald", out), newFolder("Boden", out)
	for _, tree in L.trees do
		for _, part in grow(L.found[tree.id], tree.x, tree.y, tree.z, tree.yaw, tree.wide, tree.tall, forest) do
			part.Name = "Krone"
			part.CastShadow = tree.shadow
			part.Color = tree.colour
			local look = part:FindFirstChildOfClass("SurfaceAppearance")
			if look then -- a texture hides the part colour: tint it a little
				pcall(function()
					(look :: any).Color = Color3.new(1, 1, 1):Lerp(tree.colour, 0.35)
				end)
			end
		end
		local tall = tree.height * 0.4
		local trunk = newPart(
			"Stamm",
			Vector3.new(tall, 2 * tree.trunk, 2 * tree.trunk),
			CFrame.new(tree.x, tree.y + tall / 2, tree.z) * CFrame.Angles(0, 0, math.pi / 2),
			forest
		)
		trunk.Shape = Enum.PartType.Cylinder
		trunk.Transparency = 1
		trunk.CanCollide, trunk.CanQuery = true, true
		V.breathe()
	end
	for _, item in L.plantItems do
		for _, part in grow(L.found[item.id], item.x, item.y, item.z, item.yaw, item.scale, item.scale, floor) do
			part.Name = item.id
			part.CastShadow = false
			part.CanCollide = item.solid == true
		end
		V.breathe()
	end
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
		return fail("refused: the size cannot be measured: " .. before.error)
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
	local setBefore, countBefore = markerSet(V)
	local ok, problem = pcall(function()
		local record = writeRecord(V, L)
		record:SetAttribute("State", "building")
		-- Markers leave the houses before the houses go.
		local home = L.village:FindFirstChild("Markers") or L.village
		for inst, move in L.moves do
			if move.guard then
				inst:SetAttribute("GuardSite", move.guard)
			end
			if move.home then
				inst.Parent = home
			end
			if move.authored then
				inst:SetAttribute("Authored", true)
			end
			if move.shift and inst:IsA("Model") then
				inst:PivotTo(CFrame.new(move.shift) * inst:GetPivot())
			elseif move.shift then
				inst.CFrame = inst.CFrame + move.shift
			end
		end
		local out = newFolder(name, workspace:FindFirstChild(NAME) or newFolder(NAME, workspace))
		-- The new things first: their templates may stand among what is stored away.
		construction(V, C, L, out)
		for index, inst in L.stash do
			inst.Parent = L.boxes[index]
			V.breathe()
		end
		paint(V, L)
		local setAfter, countAfter = markerSet(V)
		for tag, count in countBefore do
			if countAfter[tag] ~= count then
				error("the number of " .. tag .. " markers changed", 0)
			end
		end
		for inst, text in setBefore do
			if setAfter[inst] ~= text then
				error("a marker is missing after the build", 0)
			end
		end
		report.markersBefore, report.markersAfter = countBefore, countAfter
		report.sizeAfter = measure(villages, V)
		if not report.sizeAfter.ok then
			error("the size cannot be measured: " .. report.sizeAfter.error, 0)
		elseif report.sizeAfter.total >= opts.hardStopMB then
			error(
				string.format(
					"the map measures %.1f MB, the hard stop is %g MB",
					report.sizeAfter.total,
					opts.hardStopMB
				),
				0
			)
		end
		record:SetAttribute("State", "done")
	end)
	if not ok then
		local ran, undone = pcall(restore, V, name)
		if not ran or not undone.ok then
			return fail(
				"NOT rolled back ("
					.. tostring(if ran then undone.error else undone)
					.. "), call clear(): "
					.. tostring(problem)
			)
		end
		return fail("rolled back: " .. tostring(problem))
	end
	return report
end

-- ---------------------------------------------------------------------------------------------- public functions

local function guarded(name, work)
	local ok, result = pcall(function()
		if PLACES[name or ""] == nil then
			return fail("unknown village " .. tostring(name))
		end
		local villages = mounted("Villages", "vr_villages.luau")
		local problem = villages.shared.guardRun()
		return if problem then fail(problem) else work(villages, villages.shared)
	end)
	return if ok then result else fail(tostring(result))
end

local function city()
	return mounted("ElfCity", "vr_elfcity.luau").shared
end

function M.plan(name, opts)
	return guarded(name, function(_, V)
		local _, report = prepare(V, city(), name, readOpts(opts))
		return report
	end)
end

function M.build(name, opts)
	return guarded(name, function(villages, V)
		local checked, C = readOpts(opts), city()
		return V.withLock(function()
			return buildLocked(villages, V, C, name, checked)
		end)
	end)
end

function M.clear(name)
	return guarded(name, function(_, V)
		return V.withLock(function()
			return restore(V, name)
		end)
	end)
end

return M
