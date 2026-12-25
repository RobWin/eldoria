--[[
	Eldoria - templates, keep-out masks and enemy zones for the client-only forest of the combined place "Vier Reiche"
	(Studio tool, NOT shipped, not mapped in any project file). Edit mode only.

	A temporary Rojo project mounts it as ServerStorage._VR_Tools.ForestScatter; the code sync has to be done first,
	because tiles, species and the mask format come from ReplicatedStorage.Eldoria.ForestScatterRules.

	  local F = require(game.ServerStorage._VR_Tools.ForestScatter)
	  F.plan(what?)     writes nothing, loads nothing. what = nil (the two trial rectangles) | "all" (every tile with
	                    forest, all realms) | "humans" | "elves" | "dwarves" | "orcs" | { "human", "t_4_7", .. }
	                    -> { ok, tiles, realms = { [realm] = { cells, trees, plants, templates } }, rects = { [id] =
	                    { blocked, trunks, boden, wide, .. } }, zones, maskBytes, estimatedBytes, fits }
	  F.bake(what?)     -> the same, plus templates, bytes (serialized size of everything that was written). Replaces the
	                    earlier bake, so name everything that should stay: F.bake({ "human", "elf", "t_4_7" })
	  F.boden(id, hide) -> { ok, moved }   id = a rectangle, "human" | "elf" | "t_4_7"
	  F.clear()         -> { ok, removed }
	RESULT  { ok = true, .. } or { ok = false, error = text }. A failed bake leaves the earlier one in place.

	OUTPUT  ReplicatedStorage.EldoriaForestScatter: one MeshPart per floor species, "Baum_<n>" per tree species, one
	StringValue "Maske_<id>" per tile and "Zonen". That is all the map file has to carry; the plants exist on the clients
	only. bake() loads the floor uploads itself (AssetService, else InsertService), so it needs the Studio login of the
	asset owner; an upload that is not exactly one MeshPart is refused. Trees are copied from the saved trees in
	VierReiche_Natur.<realm> (median size, measured trunk, colours), so vr_landscape scatter/repair/grow come first.

	MASK  8 x 8 studs per field. Blocked: buildings and everything else that is built (all parts below workspace that are
	near the ground, but not the planted nature), doors, starts, extraction points, camps, loot, footpaths. Saved trunks
	are a second plane. Roads and places are in ForestScatterMap. BAKE AGAIN after buildings, doors, markers, footpaths,
	camps or saved trees changed. wide = parts that block more than a tenth of a tile; look at them when blocked is
	surprisingly high.

	ZONES  Enemies do not know client trunks. Around every camp marker (as vr_landscape finds them) no client tree stands
	within spawn radius + leash + 8.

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
local PATH_HALF = 2.5 + 2
local ABOVE, BELOW = 40, 6 -- parts higher above or deeper below the ground do not touch the forest floor
local MAX_BYTES = 600000 -- the map file is close to its 100 MB limit; the bake of all four realms measures ~500 KB
local TEMPLATE_BYTES = 1000 -- estimate per template, only for plan()
local SAMPLE = 16
local MAX_KINDS = 5 -- tree species per realm, the most frequent ones
local MAX_COLORS = 8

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
		wide = {},
	}
end

-- Blocks every field in the box whose middle passes test(x, z).
local function blockFields(rules, mask, x0, x1, z0, z1, test)
	local rect, grid, columns = mask.rect, rules.MASK_GRID, mask.columns
	local touched = 0
	for ix = math.max(0, (x0 - rect.x0) // grid), math.min(columns - 1, (x1 - rect.x0) // grid) do
		for iz = math.max(0, (z0 - rect.z0) // grid), math.min(mask.rows - 1, (z1 - rect.z0) // grid) do
			if test(rect.x0 + (ix + 0.5) * grid, rect.z0 + (iz + 0.5) * grid) then
				if mask.blocked[iz * columns + ix] == nil then
					mask.blocked[iz * columns + ix] = true
					mask.count += 1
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

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain }
	params.IgnoreWater = true
	local pad = rules.PART_PAD + fieldPad
	local function readPart(part)
		if part.Transparency >= 1 and not part.CanCollide then
			return -- markers and zones; the tags below decide about them
		end
		local at, size = part.CFrame.Position, part.Size
		local r, l = part.CFrame.RightVector, part.CFrame.LookVector
		local hx, hy, hz = halfExtents(part)
		local upright = math.abs(part.CFrame.UpVector.Y) > 0.99
		local checked = false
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
				local hit = workspace:Raycast(Vector3.new(at.X, 2000, at.Z), Vector3.new(0, -4000, 0), params)
				if hit and (at.Y - hy > hit.Position.Y + ABOVE or at.Y + hy < hit.Position.Y - BELOW) then
					return
				end
			end
			local touched = blockFields(
				rules,
				mask,
				at.X - hx - pad,
				at.X + hx + pad,
				at.Z - hz - pad,
				at.Z + hz + pad,
				function(x, z)
					if not upright then
						return true
					end
					-- The turned footprint, so a long diagonal wall does not block its whole bounding box.
					local dx, dz = x - at.X, z - at.Z
					return math.abs(dx * r.X + dz * r.Z) < size.X / 2 + pad
						and math.abs(dx * l.X + dz * l.Z) < size.Z / 2 + pad
				end
			)
			if touched > mask.columns * mask.rows / 10 then
				table.insert(mask.wide, part:GetFullName())
			end
		end
	end
	for _, root in workspace:GetChildren() do
		if not SKIP[root.Name] and not root:IsA("Terrain") and not root:IsA("Camera") then
			if root:IsA("BasePart") then
				readPart(root)
			end
			for _, part in root:GetDescendants() do
				if part:IsA("BasePart") then
					readPart(part)
				end
				breathe()
			end
		end
	end

	for tag, smallest in rules.MARKERS do
		for _, inst in game:GetService("CollectionService"):GetTagged(tag) do
			local isPlaced = inst:IsA("BasePart") or inst:IsA("Model")
			if isPlaced and inst:IsDescendantOf(workspace) then
				local at = inst:GetPivot().Position
				local radius = inst:GetAttribute("Radius")
				disc(at.X, at.Z, if type(radius) == "number" then math.max(radius, smallest) else smallest)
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
	local function add(inst, spawnRadius)
		local at, radius = inst:GetPivot().Position, inst:GetAttribute("Radius")
		local spawn = math.max(if type(radius) == "number" then radius else 0, spawnRadius)
		table.insert(zones, { x = at.X, z = at.Z, r = rules.enemyReach(spawn) })
	end
	for _, inst in placed("EnemyCamp") do
		local guard = inst:GetAttribute("GuardSite")
		if type(guard) == "string" and guard ~= "" then
			sites[guard] = true
			add(inst, rules.ENEMY.guard)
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
		return if a.x ~= b.x then a.x < b.x else a.z < b.z
	end)
	return zones
end

-- ---------------------------------------------------------------------------------------------- saved trees

local function colorText(color)
	return string.format("%.0f,%.0f,%.0f", color.R * 255, color.G * 255, color.B * 255)
end

-- The most frequent tree species of a realm: { name, part (a tree of median height), trunk, count, .. }.
local function savedTrees(realm)
	local root = regionFolder(realm)
	local byName, list = {}, {}
	for _, trunk in if root then root:GetDescendants() else {} do
		breathe()
		if trunk.Name ~= "TrunkCollider" or not trunk:IsA("BasePart") then
			continue
		end
		local meshes = {}
		for _, part in trunk.Parent:GetDescendants() do
			if part:IsA("MeshPart") then
				table.insert(meshes, part)
			end
		end
		if #meshes ~= 1 then
			continue
		end
		local name = trunk.Parent.Name .. " " .. tostring(meshes[1].MeshId)
		local kind = byName[name]
		if kind == nil then
			kind = { name = name, trees = {}, colors = {}, seen = {} }
			byName[name] = kind
			table.insert(list, kind)
		end
		local part = meshes[1]
		local _, hy = halfExtents(part)
		table.insert(kind.trees, { part = part, trunk = trunk, height = 2 * hy })
		-- Without a texture the part colour is the look (vr_landscape.repair).
		if part:FindFirstChildOfClass("SurfaceAppearance") == nil then
			local text = colorText(part.Color)
			if not kind.seen[text] and #kind.colors < MAX_COLORS then
				kind.seen[text] = true
				table.insert(kind.colors, text)
			end
		end
	end
	table.sort(list, function(a, b)
		return if #a.trees ~= #b.trees then #a.trees > #b.trees else a.name < b.name
	end)
	local out = {}
	for i = 1, math.min(#list, MAX_KINDS) do
		local kind = list[i]
		table.sort(kind.trees, function(a, b)
			return a.height < b.height
		end)
		table.sort(kind.colors)
		local count = #kind.trees
		local middle = kind.trees[(count + 1) // 2]
		local low, high = kind.trees[math.ceil(count * 0.1)], kind.trees[math.ceil(count * 0.9)]
		kind.part, kind.trunk, kind.count = middle.part, middle.trunk, count
		kind.scaleMin = math.clamp(low.height / middle.height, 0.5, 0.85)
		kind.scaleMax = math.clamp(high.height / middle.height, 1.15, 1.4)
		table.insert(out, kind)
	end
	return out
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
local function makeTemplate(name, spec)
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
	local part = cleanTemplate(found[1], name)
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
	part:SetAttribute("Crown", crown)
	part:SetAttribute("Height", 2 * half)
	part:SetAttribute("Weight", kind.count)
	part:SetAttribute("Trunk", kind.trunk.Size.Z) -- a cylinder with its X axis up
	part:SetAttribute("TrunkHeight", kind.trunk.Size.X)
	part:SetAttribute("ScaleMin", kind.scaleMin)
	part:SetAttribute("ScaleMax", kind.scaleMax)
	if #kind.colors > 0 then
		part:SetAttribute("Colors", table.concat(kind.colors, ";"))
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

	-- Only realms that have ground in the chosen rectangles.
	for _, rect in rects do
		for x = rect.x0 + 32, rect.x1, 64 do
			for z = rect.z0 + 32, rect.z1, 64 do
				local realm = rules.realmAt(x, z)
				out.realms[realm] = out.realms[realm] or { cells = 0, trees = 0, plants = 0, templates = 0 }
			end
		end
		breathe()
	end
	local names, kinds, trees = {}, {}, 0
	for realm in out.realms do
		table.insert(names, realm)
	end
	table.sort(names)
	for _, realm in names do
		kinds[realm] = {}
		for _, kind in savedTrees(realm) do
			trees += 1
			local part = treeTemplate(kind, realm, "Baum_" .. trees)
			part.Parent = folder
			out.templates += 1
			out.realms[realm].templates += 1
			table.insert(kinds[realm], rules.readTree(part))
		end
	end
	folder:SetAttribute("Trees", trees)

	-- The same plan the clients make, one cell in SAMPLE.
	local field = rules.field(decoded, { trees = kinds, zones = rules.decodeZones(zones.Value) })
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
	local species = 0
	for _ in rules.speciesOf(rects) do
		species += 1
	end
	out.maskBytes = maskBytes
	out.estimatedBytes = maskBytes + #zones.Value + #ids * 100 + (species + trees) * TEMPLATE_BYTES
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
		local part, reason = makeTemplate(name, spec)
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
