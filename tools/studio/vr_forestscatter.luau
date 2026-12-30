--[[
	Eldoria - templates, keep-out masks and enemy zones for the client-only forest of the combined place "Vier Reiche"
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only.

	A temporary Rojo project mounts it as ServerStorage._VR_Tools.ForestScatter; the code sync has to be done first,
	because tiles, species and the mask format come from ReplicatedStorage.Eldoria.ForestScatterRules.

	  local F = require(game.ServerStorage._VR_Tools.ForestScatter)
	  F.plan(what?)     writes nothing, loads nothing. what = nil (the two trial rectangles) | "all" (every tile with
	                    forest, all realms) | "humans" | "elves" | "dwarves" | "orcs" | { "human", "t_4_7", .. }
	                    -> { ok, tiles, realms = { [realm] = { cells, trees, giants, plants, templates } }, rects = { [id] =
	                    { blocked, trunks, high, boden, wide, .. } }, zones, sites, maskBytes, estimatedBytes, fits }
	  F.bake(what?)     -> the same, plus templates, bytes (serialized size of everything that was written). Replaces the
	                    earlier bake, so name everything that should stay: F.bake({ "human", "elf", "t_4_7" })
	  F.boden(id, hide) -> { ok, moved }   id = a rectangle, "human" | "elf" | "t_4_7"
	  F.clear()         -> { ok, removed }
	  F.unify(realm?, dry?)  one tree family per forest area and one narrow green for the SAVED trees (nil = all realms)
	                    -> { ok, realms = { [realm] = { trees, swapped, recoloured, unknown } } }   dry = true only counts
	  F.restore(realm?) -> { ok, restored }   takes all of that back
	ORDER  vr_landscape scatter / repair / grow, elf city and tree houses, F.unify(), then F.bake("all").
	RESULT  { ok = true, .. } or { ok = false, error = text }. A failed bake leaves the earlier one in place.

	OUTPUT  ReplicatedStorage.EldoriaForestScatter: one MeshPart per floor species, "Baum_<n>" per tree species, one
	StringValue "Maske_<id>" per tile, "Zonen" and "Haine". That is all the map file has to carry; the plants exist on the clients
	only. bake() loads the floor uploads itself (AssetService, else InsertService), so it needs the Studio login of the
	asset owner; an upload that is not exactly one MeshPart is refused. Trees are copied from the saved trees in
	VierReiche_Natur.<realm> (median size, measured trunk), so vr_landscape scatter/repair/grow come first. At most
	MAX_KINDS species per realm and family; a realm without trees of a family it needs borrows them from another realm
	(human conifers from the dwarves). Colours are not copied: crowns without a texture get ForestScatterRules.leafColor.
	Giants use the same templates. Toy species (env-toy-*) are scaled uniformly by scale and painted white or in their colour
	(ForestScatterRules.colorOf); vr_toytrees { floor = true } swaps the templates of an earlier bake without a new one.

	MASK  8 x 8 studs per field. Blocked: buildings and everything else that is built (all parts below workspace that are
	near the ground, but not the planted nature), doors, starts, extraction points, camps, loot, footpaths. Saved trunks
	are a second plane. A third one is only for trees: everything built in the elf city, the tree houses and the
	trees of the elf villages at any height (decks, bridges, stairs, houses, railings), but not leaves, vines and boughs. Markers on decks
	keep nothing free on the ground. Roads and places are in ForestScatterMap. BAKE AGAIN after buildings, doors, markers,
	footpaths, camps or saved trees changed. wide = parts that block more than a tenth of a tile; look at them when
	blocked is surprisingly high.

	ZONES  Enemies do not know client trunks. Every camp marker (as vr_landscape finds them) gets one zone around the
	marker: ForestScatterRules.enemyReach(areaOf(GuardRadius, LeashRange, farthest enemy place)) = area x 1.5 x 1.3 + 8.
	The runtime holds an enemy to that horizontal area (EnemyBrain), not to a LeashRange in 3D; a deck guard counts too.

	SITES  "Haine": the elf city (its extent) and the Site_* attributes of the tree houses. The wood is closed in and around
	them, up to the trunks and decks.

	UNIFY  Changes mesh, size, position, colour and texture of a saved tree in place; no tree is moved to a storage. What
	was changed is kept at the MeshPart as VorMesh, VorSize, VorCFrame, VorFarbe; ServerStorage.EldoriaForestScatter_Muster
	holds one sample per mesh for the way back. Trunk colliders stay. Trees that carry a record are skipped, so after a
	change of the family rules: restore() first. It adds roughly 100 bytes per changed tree to the map file.
	Toy trees (vr_toytrees, Spielzeug = true) are left alone by both and are no source for a swap.

	SIZES  refused above MAX_BYTES. trees and plants are counted from one cell in SAMPLE and scaled up; slopes, rock and
	roads painted wider than planned take some of them away on the client.

	OLD GROUND COVER  vr_landscape.decorate() may have left workspace.VierReiche_Natur.<realm>_Boden. plan() counts its
	pieces inside each rectangle (boden). boden(id, true) moves only those to ServerStorage.EldoriaForestScatter_Boden,
	boden(id, false) puts them back. Nothing is deleted, so the map file does not shrink by that.
	Lune test: tests/studio-tools/forestscatter.test.luau
]]

local M = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local NATURE = "VierReiche_Natur"
local SKIP = {
	[NATURE] = true,
	["Ambiente_VierReiche"] = true,
	["EldoriaForestFloor"] = true,
	["EldoriaForestTrees"] = true,
}
local HIDDEN = "EldoriaForestScatter_Boden"
local SAMPLES = "EldoriaForestScatter_Muster"
local TREE_HOUSES, ELF_CITY, VISUALS =
	"VierReiche_Baumhaeuser", "VierReiche_Elfenstadt", "VierReiche_KitVisuals"
local VILLAGE_TREES = "Elfenbaeume" -- vr_elfvillage: workspace.VierReiche.<village>.Elfenbaeume
local TREE_HOUSE_RADIUS = 180
local DONORS = { "humans", "elves", "dwarves", "orcs" } -- who lends tree species, in this order
local PATH_HALF = 2.5 + 2
local ABOVE, BELOW = 40, 6 -- parts higher above or deeper below the ground do not touch the forest floor
local MAX_BYTES = 600000 -- the map file is close to its 100 MB limit; the bake of all four realms measures ~500 KB
local TEMPLATE_BYTES = 1000 -- estimate per template, only for plan()
local SAMPLE = 16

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

local function loadRules()
	if game:GetService("RunService"):IsRunning() then
		return nil, "run this in Edit mode, not during a playtest"
	end
	if workspace:FindFirstChild("VierReiche") == nil then
		return nil, "workspace.VierReiche is missing: buildings and places could not be avoided"
	end
	local shared = ReplicatedStorage:FindFirstChild("Eldoria")
	local module = if shared then shared:FindFirstChild("ForestScatterRules") else nil
	if module == nil then
		return nil, "ReplicatedStorage.Eldoria.ForestScatterRules is missing: sync the code first"
	end
	return require(module), nil
end

local function regionFolder(name)
	local nature = workspace:FindFirstChild(NATURE)
	return if nature then nature:FindFirstChild(name) else nil
end

-- ---------------------------------------------------------------------------------------------- selection

-- Rectangles for plan() and bake(). For a realm or "all": the tiles in which that realm has forest.
local function selectRects(rules, what)
	local wanted = what or rules.TRIAL
	local list, unknown = {}, {}
	if type(wanted) == "table" then
		for _, id in wanted do
			unknown[id] = true
		end
		for _, rect in rules.RECTS do
			if unknown[rect.id] then
				unknown[rect.id] = nil
				table.insert(list, rect)
			end
		end
		local name = next(unknown)
		if name ~= nil or #list == 0 then
			return nil, "unknown rectangle " .. tostring(name)
		end
		return list, nil
	end
	if wanted ~= "all" and rules.REALMS[wanted] == nil then
		return nil, 'use nil, "all", a realm or a list of rectangle ids'
	end
	local field = rules.field({})
	for _, rect in rules.RECTS do
		local hits = 0
		for x = rect.x0 + 32, rect.x1, 64 do
			for z = rect.z0 + 32, rect.z1, 64 do
				local realm = rules.realmAt(x, z)
				if (wanted == "all" or wanted == realm) and rules.isWood(field, realm, x, z) then
					hits += 1
				end
			end
			breathe()
		end
		if hits > 0 then
			table.insert(list, rect)
		end
	end
	return list, nil
end

-- ---------------------------------------------------------------------------------------------- mask

local function newMask(rules, rect)
	local grid = rules.MASK_GRID
	return {
		rect = rect,
		columns = (rect.x1 - rect.x0) / grid,
		rows = (rect.z1 - rect.z0) / grid,
		blocked = {},
		count = 0,
		trunks = {},
		trunkCount = 0,
		high = {},
		highCount = 0,
		wide = {},
	}
end

-- Blocks every field in the box whose middle passes test(x, z). plane = "blocked" (default) | "high"
local function blockFields(rules, mask, x0, x1, z0, z1, test, plane)
	local fields = mask[plane or "blocked"]
	local counter = if plane == "high" then "highCount" else "count"
	local rect, grid, columns = mask.rect, rules.MASK_GRID, mask.columns
	local touched = 0
	for ix = math.max(0, (x0 - rect.x0) // grid), math.min(columns - 1, (x1 - rect.x0) // grid) do
		for iz = math.max(0, (z0 - rect.z0) // grid), math.min(mask.rows - 1, (z1 - rect.z0) // grid) do
			if test(rect.x0 + (ix + 0.5) * grid, rect.z0 + (iz + 0.5) * grid) then
				if fields[iz * columns + ix] == nil then
					fields[iz * columns + ix] = true
					mask[counter] += 1
				end
				touched += 1
			end
		end
	end
	return touched
end

local function halfExtents(part)
	local cf, size = part.CFrame, part.Size
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	return (math.abs(r.X) * size.X + math.abs(u.X) * size.Y + math.abs(l.X) * size.Z) / 2,
		(math.abs(r.Y) * size.X + math.abs(u.Y) * size.Y + math.abs(l.Y) * size.Z) / 2,
		(math.abs(r.Z) * size.X + math.abs(u.Z) * size.Y + math.abs(l.Z) * size.Z) / 2
end

local terrainParams = nil
local function groundY(x, z)
	if terrainParams == nil then
		terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { workspace.Terrain }
		terrainParams.IgnoreWater = true
	end
	local hit = workspace:Raycast(Vector3.new(x, 2000, z), Vector3.new(0, -4000, 0), terrainParams)
	return if hit then hit.Position.Y else nil
end

local function isElfRoot(name)
	return name == TREE_HOUSES or string.sub(name, 1, 14) == "VierReiche_Elf"
end

-- Leaves, hanging plants and boughs of the elf trees: kit meshes by name, the simple crowns by material.
local LEAFY = { "leaves", "foliage", "strands", "climbers", "limb" }
local function isLeafy(part)
	local name = string.match(part.Name, "__([%w_]+)$") or part.Name
	for _, word in LEAFY do
		if string.find(name, word, 1, true) then
			return true
		end
	end
	local material = part.Material
	return not part.CanCollide and (material == Enum.Material.Grass or material == Enum.Material.LeafyGrass)
end

-- One pass over the place for all rectangles together.
local function readMasks(rules, rects)
	local masks = {}
	for _, rect in rects do
		table.insert(masks, newMask(rules, rect))
	end
	local fieldPad = rules.MASK_GRID * 0.71 -- half diagonal: a field counts as soon as its corner may be touched
	local function disc(x, z, radius)
		local r = radius + fieldPad
		for _, mask in masks do
			blockFields(rules, mask, x - r, x + r, z - r, z + r, function(px, pz)
				return (px - x) ^ 2 + (pz - z) ^ 2 < r * r
			end)
		end
	end

	local pad = rules.PART_PAD + fieldPad
	local function readPart(part, elven)
		if part.Transparency >= 1 and not part.CanCollide then
			return -- markers and zones; the tags below decide about them
		elseif elven and isLeafy(part) then
			return
		end
		local at, size = part.CFrame.Position, part.Size
		local r, l = part.CFrame.RightVector, part.CFrame.LookVector
		local hx, hy, hz = halfExtents(part)
		local upright = math.abs(part.CFrame.UpVector.Y) > 0.99
		local checked, nearGround = false, true
		for _, mask in masks do
			local rect = mask.rect
			if
				at.X + hx + pad < rect.x0
				or at.X - hx - pad > rect.x1
				or at.Z + hz + pad < rect.z0
				or at.Z - hz - pad > rect.z1
			then
				continue
			end
			if not checked then
				checked = true
				local y = groundY(at.X, at.Z)
				if y ~= nil then
					nearGround = at.Y - hy <= y + ABOVE
					if at.Y + hy < y - BELOW or not (nearGround or elven) then
						return
					end
				end
			end
			local function inside(x, z)
				if not upright then
					return true
				end
				-- The turned footprint, so a long diagonal wall does not block its whole bounding box.
				local dx, dz = x - at.X, z - at.Z
				return math.abs(dx * r.X + dz * r.Z) < size.X / 2 + pad
					and math.abs(dx * l.X + dz * l.Z) < size.Z / 2 + pad
			end
			local x0, x1, z0, z1 = at.X - hx - pad, at.X + hx + pad, at.Z - hz - pad, at.Z + hz + pad
			if elven then
				blockFields(rules, mask, x0, x1, z0, z1, inside, "high")
			end
			local touched = if nearGround then blockFields(rules, mask, x0, x1, z0, z1, inside) else 0
			if touched > mask.columns * mask.rows / 10 then
				table.insert(mask.wide, part:GetFullName())
			end
		end
	end
	for _, root in workspace:GetChildren() do
		if not SKIP[root.Name] and not root:IsA("Terrain") and not root:IsA("Camera") then
			local elven = isElfRoot(root.Name)
			-- What the elves built inside other folders: the kit meshes of the tree houses, the trees of the villages.
			local groups = {}
			if root.Name == VISUALS then
				table.insert(groups, root:FindFirstChild("Elfen"))
			elseif root.Name == "VierReiche" then
				for _, place in root:GetChildren() do
					table.insert(groups, place:FindFirstChild(VILLAGE_TREES))
				end
			end
			if root:IsA("BasePart") then
				readPart(root, elven)
			end
			for _, part in root:GetDescendants() do
				if part:IsA("BasePart") then
					local isElven = elven
					for _, group in groups do
						isElven = isElven or part:IsDescendantOf(group)
					end
					readPart(part, isElven)
				end
				breathe()
			end
		end
	end

	for tag in rules.MARKERS do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			local isPlaced = inst:IsA("BasePart") or inst:IsA("Model")
			if isPlaced and inst:IsDescendantOf(workspace) then
				local at = inst:GetPivot().Position
				if at.Y <= (groundY(at.X, at.Z) or at.Y) + rules.MARKER_ABOVE then
					local radius, guard = inst:GetAttribute("Radius"), inst:GetAttribute("GuardSite")
					disc(at.X, at.Z, rules.markerRadius(tag, radius, guard))
				end
			end
		end
	end

	for realm in rules.REALMS do
		local paths = regionFolder(realm .. "_Pfade")
		for _, value in if paths then paths:GetChildren() else {} do
			local numbers = {}
			for number in string.gmatch(value.Value, "[^,]+") do
				table.insert(numbers, tonumber(number))
			end
			for i = 1, #numbers - 3, 2 do
				local dx, dz = numbers[i + 2] - numbers[i], numbers[i + 3] - numbers[i + 1]
				local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dz * dz) / 4))
				for k = 0, steps do
					disc(numbers[i] + dx * k / steps, numbers[i + 1] + dz * k / steps, PATH_HALF)
				end
			end
			breathe()
		end
	end

	local nature = workspace:FindFirstChild(NATURE)
	for _, part in if nature then nature:GetDescendants() else {} do
		if part.Name == "TrunkCollider" and part:IsA("BasePart") then
			local at = part.CFrame.Position
			for _, mask in masks do
				local rect, grid = mask.rect, rules.MASK_GRID
				if at.X >= rect.x0 and at.X < rect.x1 and at.Z >= rect.z0 and at.Z < rect.z1 then
					local index = (at.Z - rect.z0) // grid * mask.columns + (at.X - rect.x0) // grid
					if not mask.trunks[index] then
						mask.trunks[index] = true
						mask.trunkCount += 1
					end
				end
			end
		end
		breathe()
	end

	for _, mask in masks do
		mask.text = rules.encodeMask(mask.rect, function(ix, iz)
			return mask.blocked[iz * mask.columns + ix] == true
		end, function(ix, iz)
			return mask.trunks[iz * mask.columns + ix] == true
		end, function(ix, iz)
			return mask.high[iz * mask.columns + ix] == true
		end)
		breathe()
	end
	return masks
end

-- ---------------------------------------------------------------------------------------------- enemy zones

local function placed(tag)
	local out = {}
	for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
		if inst:IsDescendantOf(workspace) and (inst:IsA("BasePart") or inst:IsA("Model")) then
			table.insert(out, inst)
		end
	end
	return out
end

-- The camps as vr_landscape.readCamps finds them: without a normal camp marker the game puts camps at the loot
-- containers that belong to no guarded site.
local function readZones(rules)
	local zones, sites, normal = {}, {}, 0
	-- One zone around the marker (the anchor of its enemies): the area RealmPlan gives the camp, as far as it fights.
	local function add(inst, farthest)
		local at = inst:GetPivot().Position
		local area = rules.areaOf(inst:GetAttribute("GuardRadius"), inst:GetAttribute("LeashRange"), farthest)
		table.insert(zones, { x = at.X, z = at.Z, r = rules.enemyReach(area) })
	end
	-- The runtime puts the guards exactly on the SpawnPoint parts below the marker (RealmLayout.spawnPoints); the area
	-- grows to the farthest of them. All parts count, although the plan keeps only the first MAX_SPAWNS.
	local function addGuard(inst)
		local at, farthest, points = inst:GetPivot().Position, 0, 0
		for _, point in inst:GetChildren() do
			if point.Name == "SpawnPoint" and point:IsA("BasePart") then
				points += 1
				local p = point.CFrame.Position
				farthest = math.max(farthest, math.sqrt((p.X - at.X) ^ 2 + (p.Z - at.Z) ^ 2))
			end
		end
		add(inst, if points == 0 then rules.ENEMY.guard else farthest)
	end
	for _, inst in placed("EnemyCamp") do
		local guard = inst:GetAttribute("GuardSite")
		if type(guard) == "string" and guard ~= "" then
			sites[guard] = true
			addGuard(inst)
		else
			normal += 1
			add(inst, rules.ENEMY.camp)
		end
	end
	for _, inst in if normal == 0 then placed("LootContainer") else {} do
		local guard = inst:GetAttribute("GuardSite")
		local guarded = type(guard) == "string" and guard ~= ""
		local ancestor = inst.Parent
		while ancestor ~= nil and not guarded do
			guarded = sites[ancestor.Name] == true
			ancestor = ancestor.Parent
		end
		if not guarded then
			add(inst, rules.ENEMY.camp)
		end
	end
	table.sort(zones, function(a, b)
		if a.r ~= b.r then
			return a.r > b.r
		end
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	-- A zone inside a larger one says nothing new.
	local out = {}
	for _, zone in zones do
		local covered = false
		for _, other in out do
			local room = other.r - zone.r
			covered = covered or (zone.x - other.x) ^ 2 + (zone.z - other.z) ^ 2 <= room * room
		end
		if not covered then
			table.insert(out, zone)
		end
	end
	return out
end

-- Elf city and tree houses: { x, z, r }. A root with Site_<id> = "x,y,z,yaw" has one site each, the city its extent.
local function readSites()
	local out = {}
	for _, root in workspace:GetChildren() do
		if not isElfRoot(root.Name) then
			continue
		end
		local found = false
		for name, value in if root.Name == ELF_CITY then {} else root:GetAttributes() do
			local n = if type(value) == "string" then string.split(value, ",") else {}
			local x, z = tonumber(n[1]), tonumber(n[3])
			if string.sub(name, 1, 5) == "Site_" and x and z then
				found = true
				table.insert(out, { x = x, z = z, r = TREE_HOUSE_RADIUS })
			end
		end
		if not found then
			local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
			for _, part in root:GetDescendants() do
				if part:IsA("BasePart") then
					local at, hx, _, hz = part.CFrame.Position, halfExtents(part)
					x0, x1 = math.min(x0, at.X - hx), math.max(x1, at.X + hx)
					z0, z1 = math.min(z0, at.Z - hz), math.max(z1, at.Z + hz)
				end
				breathe()
			end
			if x1 > x0 then
				table.insert(
					out,
					{ x = (x0 + x1) / 2, z = (z0 + z1) / 2, r = math.max(x1 - x0, z1 - z0) / 2 }
				)
			end
		end
	end
	table.sort(out, function(a, b)
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	return out
end

-- ---------------------------------------------------------------------------------------------- saved trees

local function meshKey(part)
	local id = tostring(part.MeshId)
	return string.match(id, "%d+") or id
end

-- Every saved tree of a realm that is one MeshPart with a trunk cylinder: visit(part, trunk, model name).
local function eachSaved(realm, visit)
	local root = regionFolder(realm)
	local found = {}
	for _, trunk in if root then root:GetDescendants() else {} do
		breathe()
		if trunk.Name == "TrunkCollider" and trunk:IsA("BasePart") then
			local meshes = {}
			for _, part in trunk.Parent:GetDescendants() do
				if part:IsA("MeshPart") then
					table.insert(meshes, part)
				end
			end
			if #meshes == 1 then
				table.insert(found, { meshes[1], trunk, trunk.Parent.Name })
			end
		end
	end
	-- Only now, because a visit may take children away from a tree.
	for _, entry in found do
		visit(entry[1], entry[2], entry[3])
		breathe()
	end
end

local function familyOfTree(rules, part, name)
	return part:GetAttribute("Familie") or rules.familyOf(name)
end

-- The most frequent tree species of a realm per family: { [family] = { { name, part (a tree of median height), trunk,
-- count, paint, .. } } }. Saplings are no templates.
local function savedTrees(rules, realm)
	local byMesh, families = {}, {}
	eachSaved(realm, function(part, trunk, name)
		local family = familyOfTree(rules, part, name)
		local grown = part:GetAttribute("VorMesh") ~= nil or string.find(name, "sapling", 1, true) == nil
		if family == nil or not grown then
			return
		end
		local key = family .. " " .. meshKey(part)
		local kind = byMesh[key]
		if kind == nil then
			-- Without a texture the part colour is the look (vr_landscape.repair).
			local paint = part:FindFirstChildOfClass("SurfaceAppearance") == nil
			local toy = part:GetAttribute("Spielzeug") == true -- vr_toytrees: keeps its colours
			kind = { name = key, family = family, paint = paint, toy = toy, trees = {} }
			byMesh[key] = kind
			families[family] = families[family] or {}
			table.insert(families[family], kind)
		end
		local _, hy = halfExtents(part)
		table.insert(kind.trees, { part = part, trunk = trunk, height = 2 * hy })
	end)
	local out = {}
	for family, list in families do
		table.sort(list, function(a, b)
			-- Broadleaf uploads with a texture render white here, so the painted ones go first.
			if family == "broadleaf" and a.paint ~= b.paint then
				return a.paint
			end
			return if #a.trees ~= #b.trees then #a.trees > #b.trees else a.name < b.name
		end)
		out[family] = {}
		for i = 1, math.min(#list, rules.MAX_KINDS) do
			local kind = list[i]
			if family == "broadleaf" and list[1].paint and not kind.paint then
				break
			end
			table.sort(kind.trees, function(a, b)
				return a.height < b.height
			end)
			local count = #kind.trees
			local middle = kind.trees[(count + 1) // 2]
			local low, high = kind.trees[math.ceil(count * 0.1)], kind.trees[math.ceil(count * 0.9)]
			kind.part, kind.trunk, kind.count = middle.part, middle.trunk, count
			kind.scaleMin = math.clamp(low.height / middle.height, 0.5, 0.85)
			kind.scaleMax = math.clamp(high.height / middle.height, 1.15, 1.4)
			table.insert(out[family], kind)
		end
	end
	return out
end

-- lend(realm, family) -> the species of that family for the realm: its own ones, else those of another realm, else {}.
local function newLender(rules)
	local known = {}
	local function of(realm)
		known[realm] = known[realm] or savedTrees(rules, realm)
		return known[realm]
	end
	return function(realm, family)
		local list = of(realm)[family]
		for _, other in if list == nil then DONORS else {} do
			list = list or of(other)[family]
		end
		return list or {}
	end
end

-- ---------------------------------------------------------------------------------------------- one family per area

local function hash(x, z)
	local value = math.sin(x * 12.9898 + z * 78.233) * 43758.5453
	return value - math.floor(value)
end

local function setLook(part, sample)
	local old = part:FindFirstChildOfClass("SurfaceAppearance")
	if old ~= nil then
		old:Destroy()
	end
	local look = sample:FindFirstChildOfClass("SurfaceAppearance")
	if look ~= nil then
		look:Clone().Parent = part
	end
end

local function realmList(rules, realm)
	if realm == nil then
		return DONORS
	end
	return if rules.REALMS[realm] ~= nil then { realm } else nil
end

function M.unify(realm, dry)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local realms = realmList(rules, realm)
	if realms == nil then
		return fail("unknown realm " .. tostring(realm))
	end
	local samples = ServerStorage:FindFirstChild(SAMPLES) or Instance.new("Folder")
	samples.Name = SAMPLES
	-- The folder is in place before the first tree changes, so an interrupted run can still be restored.
	-- A dry run writes nothing, not even into a folder that already exists.
	if not dry then
		samples.Parent = ServerStorage
	end
	local function sampleOf(part)
		local key = meshKey(part)
		local sample = samples:FindFirstChild(key)
		if sample == nil and dry then
			return part
		end
		if sample == nil then
			sample = part:Clone()
			for _, child in sample:GetChildren() do
				if not child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			for name in sample:GetAttributes() do
				sample:SetAttribute(name, nil)
			end
			sample.Name = key
			sample.Parent = samples
		end
		return sample
	end
	-- Everything that is needed as a source is copied before the first tree changes.
	local lend, sources = newLender(rules), {}
	for _, name in realms do
		sources[name] = {}
		for _, family in rules.REALMS[name].families do
			local list, sum = {}, 0
			for _, kind in lend(name, family) do
				if kind.toy then
					continue
				end
				sum += kind.count
				local _, half = halfExtents(kind.part)
				table.insert(
					list,
					{ sample = sampleOf(kind.part), upTo = sum, height = 2 * half, paint = kind.paint }
				)
			end
			sources[name][family] = { list = list, sum = sum }
		end
	end
	local out = { ok = true, dry = dry == true, realms = {} }
	for _, name in realms do
		local counts = { trees = 0, swapped = 0, recoloured = 0, unknown = 0 }
		out.realms[name] = counts
		eachSaved(name, function(part, trunk, modelName)
			counts.trees += 1
			if part:GetAttribute("Spielzeug") == true then
				return
			end
			if part:GetAttribute("VorMesh") ~= nil or part:GetAttribute("VorFarbe") ~= nil then
				return
			end
			local family = familyOfTree(rules, part, modelName)
			local x, z = trunk.CFrame.Position.X, trunk.CFrame.Position.Z
			local want = rules.familyAt(name, x, z)
			local source = sources[name][want]
			if family == nil or #source.list == 0 then
				counts.unknown += 1
				return
			end
			local painted = part:FindFirstChildOfClass("SurfaceAppearance") == nil
			local share = hash(x, z)
			local green = Color3.fromRGB(rules.leafColor(x, z, hash(z, x)))
			-- A textured broadleaf tree among painted ones is swapped too (frost birch, white uploads).
			local odd = want == "broadleaf" and not painted and source.list[1].paint
			if family == want and not odd then
				if painted and want == "broadleaf" then
					counts.recoloured += 1
					if not dry then
						part:SetAttribute("VorFarbe", part.Color)
						part.Color = green
					end
				end
				return
			end
			counts.swapped += 1
			if dry then
				return
			end
			local pick = source.list[#source.list]
			for _, entry in source.list do
				if share * source.sum <= entry.upTo then
					pick = entry
					break
				end
			end
			local old = sampleOf(part)
			local _, half = halfExtents(part)
			local bottom = part.CFrame.Position.Y - half
			part:SetAttribute("VorMesh", old.Name)
			part:SetAttribute("VorSize", part.Size)
			part:SetAttribute("VorCFrame", part.CFrame)
			part:SetAttribute("VorFarbe", part.Color)
			part:SetAttribute("Familie", want)
			local height = math.clamp(2 * half, pick.height * 0.75, pick.height * 1.3)
			part:ApplyMesh(pick.sample)
			part.Size = pick.sample.Size * (height / pick.height)
			part.CFrame = CFrame.new(x, bottom + height / 2, z)
				* CFrame.Angles(0, hash(x + 1, z) * 2 * math.pi, 0)
				* pick.sample.CFrame.Rotation
			part.Color = if pick.paint then green else pick.sample.Color
			setLook(part, pick.sample)
		end)
	end
	return out
end

function M.restore(realm)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local realms = realmList(rules, realm)
	if realms == nil then
		return fail("unknown realm " .. tostring(realm))
	end
	local samples = ServerStorage:FindFirstChild(SAMPLES)
	local missing, restored, left = {}, 0, 0
	for _, name in realms do
		eachSaved(name, function(part)
			local key = part:GetAttribute("VorMesh")
			local toy = part:GetAttribute("Spielzeug") == true
			if not toy and key ~= nil and (samples == nil or samples:FindFirstChild(key) == nil) then
				missing[key] = true
			end
		end)
	end
	if next(missing) ~= nil then
		return fail("ServerStorage." .. SAMPLES .. " has no sample of mesh " .. tostring(next(missing)))
	end
	for _, name in realms do
		eachSaved(name, function(part)
			if part:GetAttribute("Spielzeug") == true then
				return
			end
			local key, color = part:GetAttribute("VorMesh"), part:GetAttribute("VorFarbe")
			if key ~= nil then
				local sample = samples:FindFirstChild(key)
				part:ApplyMesh(sample)
				setLook(part, sample)
				part.Size = part:GetAttribute("VorSize")
				part.CFrame = part:GetAttribute("VorCFrame")
			end
			if color ~= nil then
				part.Color = color
				restored += 1
			end
			for _, attribute in { "VorMesh", "VorSize", "VorCFrame", "VorFarbe", "Familie" } do
				part:SetAttribute(attribute, nil)
			end
		end)
	end
	for _, name in DONORS do
		eachSaved(name, function(part)
			left += if part:GetAttribute("VorMesh") ~= nil then 1 else 0
		end)
	end
	if left == 0 and samples ~= nil then
		samples:Destroy()
	end
	return { ok = true, restored = restored }
end

-- ---------------------------------------------------------------------------------------------- old ground cover

local function inRect(rect, at)
	return at.X >= rect.x0 and at.X <= rect.x1 and at.Z >= rect.z0 and at.Z <= rect.z1
end

local function bodenParts(root, rect)
	local list = {}
	for _, part in if root then root:GetDescendants() else {} do
		if part:IsA("BasePart") and inRect(rect, part.CFrame.Position) then
			table.insert(list, part)
		end
	end
	return list
end

local function countBoden(rules, rects)
	local counts = {}
	for _, rect in rects do
		counts[rect.id] = 0
	end
	for realm in rules.REALMS do
		local root = regionFolder(realm .. "_Boden")
		for _, part in if root then root:GetDescendants() else {} do
			if part:IsA("BasePart") then
				local at = part.CFrame.Position
				for _, rect in rects do
					if inRect(rect, at) then
						counts[rect.id] += 1
					end
				end
			end
			breathe()
		end
	end
	return counts
end

function M.boden(id, hide)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local rect = nil
	for _, entry in rules.RECTS do
		if entry.id == id then
			rect = entry
		end
	end
	if rect == nil or type(hide) ~= "boolean" then
		return fail('use boden("human" | "elf" | tile id, true | false)')
	end
	local store = ServerStorage:FindFirstChild(HIDDEN)
	if store == nil then
		store = Instance.new("Folder")
		store.Name = HIDDEN
		store.Parent = ServerStorage
	end
	local count = 0
	for realm in rules.REALMS do
		local name = realm .. "_Boden"
		local shownRoot = regionFolder(name)
		if shownRoot == nil then
			continue
		end
		local hiddenRoot = store:FindFirstChild(name)
		if hiddenRoot == nil then
			hiddenRoot = Instance.new("Folder")
			hiddenRoot.Name = name
			hiddenRoot.Parent = store
		end
		local from, to = if hide then shownRoot else hiddenRoot, if hide then hiddenRoot else shownRoot
		for _, part in bodenParts(from, rect) do
			part.Parent = to
			count += 1
		end
	end
	if #store:GetDescendants() <= #store:GetChildren() then
		store:Destroy()
	end
	return { ok = true, moved = count }
end

-- ---------------------------------------------------------------------------------------------- templates

local function loadAsset(id)
	local reason = "no loader"
	for _, way in { { "AssetService", "LoadAssetAsync" }, { "InsertService", "LoadAsset" } } do
		local ok, result = pcall(function()
			local service: any = game:GetService(way[1])
			return service[way[2]](service, id)
		end)
		if ok and result ~= nil then
			return result
		end
		reason = string.sub(tostring(result), 1, 120)
	end
	return nil, reason
end

-- A copy as one anchored MeshPart that stands with the middle of its bottom on the origin.
local function cleanTemplate(source, name)
	local part = source:Clone()
	for _, child in part:GetChildren() do
		if not child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	for key in part:GetAttributes() do
		part:SetAttribute(key, nil)
	end
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	pcall(function()
		part.RenderFidelity = Enum.RenderFidelity.Automatic
	end)
	local _, half = halfExtents(part)
	part.CFrame = part.CFrame.Rotation + Vector3.new(0, half, 0)
	return part
end

-- The template of an upload, or nil and a reason.
local function makeTemplate(rules, name)
	local spec = rules.SPECIES[name]
	local source, reason = loadAsset(spec.assetId)
	if source == nil then
		return nil, reason
	end
	local found = {}
	for _, part in source:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(found, part)
		end
	end
	if #found ~= 1 or not found[1]:IsA("MeshPart") then
		source:Destroy()
		return nil, string.format("the upload has %d parts, exactly one MeshPart is needed", #found)
	end
	if spec.scale ~= nil then
		found[1].Size *= spec.scale
	end
	local part = cleanTemplate(found[1], name)
	local r, g, b = rules.colorOf(name)
	if r ~= nil then
		part.Color = Color3.fromRGB(r, g, b)
		part:SetAttribute("Spielzeug", true) -- vr_toytrees { floor = true } has nothing to do here
	end
	source:Destroy()
	return part, nil
end

local function treeTemplate(kind, realm, name)
	local part = cleanTemplate(kind.part, name)
	-- The crown is measured across the axis that points up; the saved tree may be turned.
	local cf, size = part.CFrame, part.Size
	local x, y, z = math.abs(cf.RightVector.Y), math.abs(cf.UpVector.Y), math.abs(cf.LookVector.Y)
	local crown = if y >= x and y >= z
		then math.max(size.X, size.Z)
		elseif x >= z then math.max(size.Y, size.Z)
		else math.max(size.X, size.Y)
	local _, half = halfExtents(part)
	part:SetAttribute("Realm", realm)
	part:SetAttribute("Family", kind.family)
	part:SetAttribute("Crown", crown)
	part:SetAttribute("Height", 2 * half)
	part:SetAttribute("Weight", kind.count)
	part:SetAttribute("Trunk", kind.trunk.Size.Z) -- a cylinder with its X axis up
	part:SetAttribute("TrunkHeight", kind.trunk.Size.X)
	part:SetAttribute("ScaleMin", kind.scaleMin)
	part:SetAttribute("ScaleMax", kind.scaleMax)
	if kind.toy then
		part:SetAttribute("Spielzeug", true)
	elseif kind.paint and kind.family == "broadleaf" then
		part:SetAttribute("Paint", true) -- the client colours it with leafColor
	end
	return part
end

-- Everything of a bake except the floor templates, in a folder without a parent.
local function prepare(rules, what)
	local rects, problem = selectRects(rules, what)
	if rects == nil then
		return nil, problem
	end
	local folder = Instance.new("Folder")
	folder.Name = rules.FOLDER
	local out = { ok = true, tiles = #rects, rects = {}, realms = {}, templates = 0 }
	local decoded, ids, maskBytes = {}, {}, 0
	local boden = countBoden(rules, rects)
	for _, mask in readMasks(rules, rects) do
		local rect = mask.rect
		local value = Instance.new("StringValue")
		value.Name = "Maske_" .. rect.id
		value.Value = mask.text
		value:SetAttribute("Key", rules.maskKey(rect))
		value.Parent = folder
		maskBytes += #mask.text
		decoded[rect.id] = rules.decodeMask(rect, mask.text)
		table.insert(ids, rect.id)
		out.rects[rect.id] = {
			x0 = rect.x0,
			z0 = rect.z0,
			x1 = rect.x1,
			z1 = rect.z1,
			blocked = mask.count / (mask.columns * mask.rows),
			trunks = mask.trunkCount,
			high = mask.highCount,
			wide = mask.wide,
			boden = boden[rect.id],
		}
	end
	folder:SetAttribute("Tiles", table.concat(ids, ","))

	local zoneList = readZones(rules)
	local zones = Instance.new("StringValue")
	zones.Name = "Zonen"
	zones.Value = rules.encodeZones(zoneList)
	zones.Parent = folder
	out.zones = #zoneList
	local siteList = readSites()
	local sites = Instance.new("StringValue")
	sites.Name = "Haine"
	sites.Value = rules.encodeZones(siteList)
	sites.Parent = folder
	out.sites = #siteList

	-- Only realms that have ground in the chosen rectangles.
	for _, rect in rects do
		for x = rect.x0 + 32, rect.x1, 64 do
			for z = rect.z0 + 32, rect.z1, 64 do
				local realm = rules.realmAt(x, z)
				out.realms[realm] = out.realms[realm]
					or { cells = 0, trees = 0, giants = 0, plants = 0, templates = 0 }
			end
		end
		breathe()
	end
	local names, kinds, trees, lend = {}, {}, 0, newLender(rules)
	for realm in out.realms do
		table.insert(names, realm)
	end
	table.sort(names)
	for _, realm in names do
		kinds[realm] = {}
		for _, family in rules.REALMS[realm].families do
			for _, kind in lend(realm, family) do
				trees += 1
				local part = treeTemplate(kind, realm, "Baum_" .. trees)
				part.Parent = folder
				out.templates += 1
				out.realms[realm].templates += 1
				table.insert(kinds[realm], rules.readTree(part))
			end
		end
	end
	folder:SetAttribute("Trees", trees)

	-- The same plan the clients make, one cell in SAMPLE.
	local field = rules.field(decoded, {
		trees = kinds,
		zones = rules.decodeZones(zones.Value),
		sites = rules.decodeZones(sites.Value),
	})
	local size = rules.TREES.CELL
	local perCell = size / rules.CELL
	local half = rules.MAP_HALF / size
	for ix = -half, half - 1 do
		for iz = -half, half - 1 do
			local x, z = (ix + 0.5) * size, (iz + 0.5) * size
			if (ix * 5 + iz * 7) % SAMPLE == 0 and rules.rectAt(field, x, z) ~= nil then
				local realm = out.realms[rules.realmAt(x, z)]
				local here = #rules.trees(field, ix, iz)
				local plants = 0
				for i = 0, perCell - 1 do
					for k = 0, perCell - 1 do
						plants += #rules.plan(field, ix * perCell + i, iz * perCell + k)
					end
				end
				realm.trees += here * SAMPLE
				realm.plants += plants * SAMPLE
				if here + plants > 0 then
					realm.cells += SAMPLE
				end
			end
		end
		breathe()
	end
	local coarse = rules.GIANTS.CELL
	for ix = -rules.MAP_HALF // coarse, rules.MAP_HALF // coarse do
		for iz = -rules.MAP_HALF // coarse, rules.MAP_HALF // coarse do
			local realm = out.realms[rules.realmAt((ix + 0.5) * coarse, (iz + 0.5) * coarse)]
			if (ix * 5 + iz * 7) % SAMPLE == 0 and realm ~= nil then
				realm.giants += #rules.giants(field, ix, iz) * SAMPLE
			end
		end
		breathe()
	end
	local species = 0
	for _ in rules.speciesOf(rects) do
		species += 1
	end
	out.maskBytes = maskBytes
	out.estimatedBytes = maskBytes
		+ #zones.Value
		+ #sites.Value
		+ #ids * 100
		+ (species + trees) * TEMPLATE_BYTES
	out.fits = out.estimatedBytes <= MAX_BYTES
	return folder, nil, out, rects
end

function M.plan(what)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local folder, reason, out = prepare(rules, what)
	if folder == nil then
		return fail(reason)
	end
	folder:Destroy()
	return out
end

function M.bake(what)
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local folder, unknown, out, rects = prepare(rules, what)
	if folder == nil then
		return fail(unknown)
	end
	for name in rules.speciesOf(rects) do
		local spec = rules.SPECIES[name]
		local part, reason = makeTemplate(rules, name)
		if part == nil then
			folder:Destroy()
			return fail(string.format("%s (%s, %d): %s", name, spec.source, spec.assetId, tostring(reason)))
		end
		part.Parent = folder
		out.templates += 1
		breathe()
	end
	local ok, bytes = pcall(function()
		return buffer.len(game:GetService("SerializationService"):SerializeInstancesAsync({ folder }))
	end)
	if not ok or bytes > MAX_BYTES then
		folder:Destroy()
		return fail(
			if ok
				then string.format("refused: %d bytes, the limit is %d", bytes, MAX_BYTES)
				else "size could not be measured: " .. tostring(bytes)
		)
	end
	out.bytes = bytes
	local old = ReplicatedStorage:FindFirstChild(rules.FOLDER)
	if old ~= nil then
		old:Destroy()
	end
	folder.Parent = ReplicatedStorage
	return out
end

function M.clear()
	local rules, problem = loadRules()
	if rules == nil then
		return fail(problem)
	end
	local old = ReplicatedStorage:FindFirstChild(rules.FOLDER)
	if old ~= nil then
		old:Destroy()
	end
	return { ok = true, removed = old ~= nil }
end

return M
